import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../domain/protocol.dart';
import '../domain/tracker.dart';

class ApiException implements Exception {
  const ApiException(this.statusCode, this.message);

  /// Nul quand le serveur n'a pas pu être joint.
  final int? statusCode;

  /// Message en français, montrable tel quel.
  final String message;

  bool get isOffline => statusCode == null;
  bool get isUnauthorized => statusCode == 401;

  /// Le traceur n'existe plus, ou ne nous appartient plus.
  bool get isGone => statusCode == 404 || statusCode == 403;

  @override
  String toString() => 'ApiException($statusCode, $message)';
}

class RemoteTracker {
  const RemoteTracker(this.tracker, this.last);

  final Tracker tracker;
  final Fix? last;
}

class BatchResult {
  const BatchResult(this.accepted, this.duplicates, this.rejected);

  final int accepted;
  final int duplicates;
  final int rejected;
}

/// Jeton de session Supabase. `refresh` en demande un neuf.
typedef TokenProvider = Future<String?> Function({bool refresh});

/// Client de l'API Topp (NestJS).
class ToppApi {
  ToppApi(this.baseUrl, this._token, {http.Client? client})
    : _client = client ?? http.Client();

  final Uri baseUrl;
  final TokenProvider _token;
  final http.Client _client;

  static const _timeout = Duration(seconds: 20);
  static const offlineMessage = 'Pas de connexion internet. Réessayez plus tard.';

  Future<List<RemoteTracker>> listTrackers() async {
    final body = await _send('GET', '/trackers');
    return [
      for (final item in body as List<dynamic>)
        if (_parseTracker(item) case final tracker?) tracker,
    ];
  }

  Future<RemoteTracker> createTracker({
    required String name,
    required TrackerType type,
    required LinkProtocol protocol,
    String? identifier,
    bool consent = false,
  }) async {
    final body = await _send(
      'POST',
      '/trackers',
      body: {
        'name': name,
        'type': type.name,
        'protocol': protocol.name,
        if (protocol != LinkProtocol.phone) 'identifier': identifier,
        if (type == TrackerType.person) 'consent': consent,
      },
    );
    final tracker = _parseTracker(body);
    if (tracker == null) {
      throw const ApiException(500, 'Réponse du serveur illisible.');
    }
    return tracker;
  }

  /// Un traceur déjà supprimé ailleurs n'est pas une erreur.
  Future<void> deleteTracker(String id) async {
    try {
      await _send('DELETE', '/trackers/$id');
    } on ApiException catch (e) {
      if (e.statusCode != 404) rethrow;
    }
  }

  Future<BatchResult> sendPositions(String trackerId, List<Fix> fixes) async {
    final body = await _send(
      'POST',
      '/trackers/$trackerId/positions',
      body: {
        'positions': [
          for (final f in fixes)
            {
              'recordedAt': f.time.toUtc().toIso8601String(),
              'lat': f.lat,
              'lng': f.lng,
              'speedKmh': f.speedKmh.clamp(0, 400),
              'heading': f.heading % 360,
              if (f.accuracyM case final a? when a <= 100000) 'accuracyM': a,
              if (f.battery case final b? when b >= 0 && b <= 100) 'battery': b,
            },
        ],
      },
    );
    final map = body as Map<String, dynamic>;
    int read(String key) => (map[key] as num?)?.toInt() ?? 0;
    return BatchResult(read('accepted'), read('duplicates'), read('rejected'));
  }

  Future<List<Fix>> history(String trackerId, DateTime since) async {
    final body = await _send(
      'GET',
      '/trackers/$trackerId/positions',
      query: {'since': since.toUtc().toIso8601String()},
    );
    return [
      for (final item in body as List<dynamic>)
        if (_parseFix(item) case final fix?) fix,
    ];
  }

  void close() => _client.close();

  Future<Object?> _send(
    String method,
    String path, {
    Map<String, Object?>? body,
    Map<String, String>? query,
  }) async {
    var response = await _attempt(method, path, body, query, refresh: false);
    // Jeton expiré pendant que le téléphone était hors ligne : un seul essai
    // avec un jeton neuf.
    if (response.statusCode == 401) {
      response = await _attempt(method, path, body, query, refresh: true);
    }
    final text = utf8.decode(response.bodyBytes);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return text.isEmpty ? null : jsonDecode(text);
    }
    throw ApiException(response.statusCode, _errorMessage(response.statusCode, text));
  }

  Future<http.Response> _attempt(
    String method,
    String path,
    Map<String, Object?>? body,
    Map<String, String>? query, {
    required bool refresh,
  }) async {
    final token = await _token(refresh: refresh);
    if (token == null) {
      throw const ApiException(401, 'Session expirée : reconnectez-vous.');
    }
    final request = http.Request(
      method,
      baseUrl.replace(
        path: '${baseUrl.path.replaceFirst(RegExp(r'/$'), '')}$path',
        queryParameters: query,
      ),
    );
    request.headers.addAll({
      'Authorization': 'Bearer $token',
      'Accept': 'application/json',
    });
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    try {
      return await http.Response.fromStream(
        await _client.send(request).timeout(_timeout),
      ).timeout(_timeout);
    } on SocketException {
      throw const ApiException(null, offlineMessage);
    } on TimeoutException {
      throw const ApiException(null, offlineMessage);
    } on http.ClientException {
      throw const ApiException(null, offlineMessage);
    }
  }

  /// Le serveur écrit ses messages en français ; on les reprend tels quels.
  static String _errorMessage(int status, String body) {
    try {
      final message = (jsonDecode(body) as Map<String, dynamic>)['message'];
      if (message is String && message.isNotEmpty) return message;
      if (message is List && message.isNotEmpty) {
        return 'Données refusées : ${message.first}';
      }
    } on Object {
      // Corps vide ou illisible : message générique ci-dessous.
    }
    return switch (status) {
      401 => 'Session expirée : reconnectez-vous.',
      403 => 'Action non autorisée.',
      404 => 'Traceur introuvable.',
      429 => 'Trop de demandes : patientez une minute.',
      _ => 'Le serveur ne répond pas correctement. Réessayez plus tard.',
    };
  }

  static RemoteTracker? _parseTracker(Object? item) {
    if (item case {
      'id': final String id,
      'name': final String name,
      'type': final String type,
      'protocol': final String protocol,
      'identifier': final String identifier,
      'role': final String role,
    }) {
      final trackerType = TrackerType.values.asNameMap()[type];
      final linkProtocol = LinkProtocol.values.asNameMap()[protocol];
      // Un type ajouté plus tard au serveur ne doit pas casser l'application.
      if (trackerType == null || linkProtocol == null) return null;
      return RemoteTracker(
        Tracker(
          id: id,
          name: name,
          type: trackerType,
          protocol: linkProtocol,
          identifier: identifier,
          isOwner: role == 'owner',
        ),
        _parseFix((item as Map<String, dynamic>)['lastPosition']),
      );
    }
    return null;
  }

  static Fix? _parseFix(Object? item) {
    if (item case {
      'recordedAt': final String recordedAt,
      'lat': final num lat,
      'lng': final num lng,
    }) {
      final time = DateTime.tryParse(recordedAt);
      if (time == null || !Fix.isValid(lat.toDouble(), lng.toDouble())) {
        return null;
      }
      final map = item as Map<String, dynamic>;
      return Fix(
        lat: lat.toDouble(),
        lng: lng.toDouble(),
        time: time,
        speedKmh: (map['speedKmh'] as num?)?.toDouble() ?? 0,
        heading: (map['heading'] as num?)?.toDouble() ?? 0,
        battery: (map['battery'] as num?)?.toInt(),
      );
    }
    return null;
  }
}
