import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/tracker.dart';

class ServerConfig {
  const ServerConfig({
    required this.apiUrl,
    required this.ingestUrl,
    required this.token,
  });

  /// Adresse de l'interface Traccar, par exemple `https://gps.exemple.sn`.
  final Uri apiUrl;

  /// Adresse qui reçoit les positions des téléphones (protocole OsmAnd).
  final Uri ingestUrl;
  final String token;

  String get host => apiUrl.host;

  /// HTTPS est obligatoire, sauf pour un serveur de test sur la machine.
  static Uri? parseUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null || uri.host.isEmpty) return null;
    const local = {'localhost', '127.0.0.1', '10.0.2.2'};
    final allowed =
        uri.scheme == 'https' ||
        (uri.scheme == 'http' && local.contains(uri.host));
    return allowed ? uri : null;
  }
}

class ServerException implements Exception {
  const ServerException(this.statusCode, {this.path = '', this.reason = ''});

  final int statusCode;

  /// Chemin demandé et début de la réponse : pour comprendre un refus,
  /// sans jamais le jeton.
  final String path;
  final String reason;

  bool get isAuthError => statusCode == 401 || statusCode == 403;

  @override
  String toString() => 'ServerException($statusCode $path $reason)';
}

/// Échanges avec un serveur Traccar, qui reçoit tous les types de boîtiers.
class TraccarClient {
  TraccarClient(this.config, {http.Client? client})
    : _client = client ?? http.Client();

  final ServerConfig config;
  final http.Client _client;

  static const _timeout = Duration(seconds: 20);
  static const _kmhToKnots = 1 / 1.852;

  Map<String, String> get _headers => {
    'Authorization': 'Bearer ${config.token}',
    'Accept': 'application/json',
  };

  /// Envoie une position. Le corps du message évite d'exposer la position
  /// dans les journaux d'adresses des serveurs intermédiaires.
  Future<void> sendFix(String identifier, Fix fix) async {
    final response = await _client
        .post(
          config.ingestUrl,
          body: {
            'id': identifier,
            'lat': '${fix.lat}',
            'lon': '${fix.lng}',
            'timestamp': '${fix.time.millisecondsSinceEpoch ~/ 1000}',
            'speed': (fix.speedKmh * _kmhToKnots).toStringAsFixed(2),
            'bearing': fix.heading.toStringAsFixed(0),
            if (fix.accuracyM != null)
              'accuracy': fix.accuracyM!.toStringAsFixed(0),
            if (fix.battery != null) 'batt': '${fix.battery}',
          },
        )
        .timeout(_timeout);
    _check(response);
  }

  /// Dernière position de chaque appareil, indexée par identifiant.
  Future<Map<String, Fix?>> latestFixes() async {
    final devices = await _getList('api/devices');
    final positions = await _getList('api/positions');
    final fixes = <int, Fix>{};
    for (final p in positions) {
      final fix = _parsePosition(p);
      if (p['deviceId'] case final int id when fix != null) fixes[id] = fix;
    }
    return {
      for (final d in devices)
        if (d case {'id': final int id, 'uniqueId': final String uniqueId})
          uniqueId: fixes[id],
    };
  }

  Future<void> registerDevice(Tracker tracker) async {
    final response = await _client
        .post(
          config.apiUrl.resolve('/api/devices'),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode({
            'name': tracker.name,
            'uniqueId': tracker.identifier,
          }),
        )
        .timeout(_timeout);
    _check(response);
  }

  void close() => _client.close();

  Future<List<Map<String, dynamic>>> _getList(String path) async {
    final response = await _client
        .get(config.apiUrl.resolve('/$path'), headers: _headers)
        .timeout(_timeout);
    _check(response);
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    return body is List
        ? body.whereType<Map<String, dynamic>>().toList()
        : const [];
  }

  static void _check(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = response.body;
      throw ServerException(
        response.statusCode,
        path: response.request?.url.path ?? '',
        reason: body.length > 160 ? body.substring(0, 160) : body,
      );
    }
  }

  static Fix? _parsePosition(Map<String, dynamic> p) {
    final lat = p['latitude'], lng = p['longitude'];
    final time = DateTime.tryParse('${p['fixTime']}');
    if (lat is! num || lng is! num || time == null) return null;
    if (!Fix.isValid(lat.toDouble(), lng.toDouble())) return null;
    final speed = p['speed'], course = p['course'];
    final attributes = p['attributes'];
    final battery = attributes is Map ? attributes['batteryLevel'] : null;
    return Fix(
      lat: lat.toDouble(),
      lng: lng.toDouble(),
      time: time,
      speedKmh: speed is num ? speed / _kmhToKnots : 0,
      heading: course is num ? course.toDouble() : 0,
      battery: battery is num ? battery.round() : null,
    );
  }
}
