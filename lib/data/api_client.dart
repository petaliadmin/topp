import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../domain/app_domain.dart';
import '../domain/health.dart';
import '../domain/herd.dart';
import '../domain/protocol.dart';
import '../domain/theft.dart';
import '../domain/tracker.dart';
import '../domain/zone.dart';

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
  const RemoteTracker(this.tracker, this.last, {this.deviceSeenAt});

  final Tracker tracker;
  final Fix? last;

  /// Dernière connexion du boîtier à la passerelle, même sans position.
  final DateTime? deviceSeenAt;
}

class BatchResult {
  const BatchResult(this.accepted, this.duplicates, this.rejected);

  final int accepted;
  final int duplicates;
  final int rejected;
}

/// Alerte calculée par le serveur : sortie de zone, SOS, retour manqué.
class RemoteAlert {
  const RemoteAlert({
    required this.id,
    required this.trackerId,
    required this.kind,
    required this.time,
    this.lat,
    this.lng,
    this.zoneName,
    this.detail,
  });

  final int id;
  final String trackerId;
  final AlertKind kind;
  final DateTime time;
  final double? lat;
  final double? lng;
  final String? zoneName;
  final String? detail;
}

/// Lien de suivi en direct. [url] n'est connu qu'à la création : le
/// serveur ne garde que l'empreinte du jeton.
class ShareLink {
  const ShareLink({required this.id, required this.expiresAt, this.url});

  final String id;
  final DateTime expiresAt;
  final String? url;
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

  /// Domaine enregistré sur le compte, nul s'il n'a jamais été choisi.
  Future<AppDomain?> domain() async {
    final body = await _send('GET', '/me');
    return switch (body) {
      {'domain': final String value} => AppDomain.tryParse(value),
      _ => null,
    };
  }

  Future<void> setDomain(AppDomain domain) =>
      _send('PUT', '/me', body: {'domain': domain.name});

  Future<List<RemoteTracker>> listTrackers() async {
    final body = await _send('GET', '/trackers');
    return [
      for (final item in body as List<dynamic>)
        ?_parseTracker(item),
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
        if (protocol != LinkProtocol.phone) 'identifier': ?identifier,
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

  /// Place la zone d'alerte, ou la retire si [fence] est nul.
  Future<void> setGeofence(String trackerId, GeoFence? fence) async {
    if (fence == null) {
      await _send('DELETE', '/trackers/$trackerId/geofence');
      return;
    }
    await _send(
      'PUT',
      '/trackers/$trackerId/geofence',
      body: {
        'lat': fence.lat,
        'lng': fence.lng,
        'radiusM': (fence.radiusKm * 1000).round(),
      },
    );
  }

  Future<void> setReturn(String trackerId, DateTime? returnBy) => _send(
    'PUT',
    '/trackers/$trackerId/return',
    body: {'returnBy': returnBy?.toUtc().toIso8601String()},
  );

  Future<void> sos(String trackerId) =>
      _send('POST', '/trackers/$trackerId/sos', body: const {});

  Future<List<RemoteAlert>> alerts({int limit = 50}) async {
    final body = await _send('GET', '/alerts', query: {'limit': '$limit'});
    return [
      for (final item in body as List<dynamic>)
        ?_parseAlert(item),
    ];
  }

  Future<ShareLink> createShareLink(String trackerId, Duration duration) async {
    final body = await _send(
      'POST',
      '/trackers/$trackerId/share-links',
      body: {'durationMinutes': duration.inMinutes},
    );
    final link = _parseLink(body);
    if (link?.url == null) {
      throw const ApiException(500, 'Réponse du serveur illisible.');
    }
    return link!;
  }

  Future<List<ShareLink>> shareLinks(String trackerId) async {
    final body = await _send('GET', '/trackers/$trackerId/share-links');
    return [
      for (final item in body as List<dynamic>)
        ?_parseLink(item),
    ];
  }

  /// Un lien déjà arrêté ou expiré n'est pas une erreur.
  Future<void> revokeShareLink(String linkId) async {
    try {
      await _send('DELETE', '/share-links/$linkId');
    } on ApiException catch (e) {
      if (e.statusCode != 404) rethrow;
    }
  }

  /// Surveillance de nuit, ou arrêt si [watch] est nul.
  Future<void> setNightWatch(String trackerId, NightWatch? watch) async {
    if (watch == null) {
      await _send('DELETE', '/trackers/$trackerId/night-watch');
    } else {
      await _send(
        'PUT',
        '/trackers/$trackerId/night-watch',
        body: watch.toJson(),
      );
    }
  }

  // ----------------------------------------------------------------- santé

  Future<void> setHealthWatch(String trackerId, int? stillMinutes) => _send(
    'PUT',
    '/trackers/$trackerId/health-watch',
    body: {'stillMinutes': stillMinutes},
  );

  Future<List<CareEntry>> herdCare(String herdId) async {
    final body = await _send('GET', '/herds/$herdId/care');
    return [
      for (final item in body as List<dynamic>)
        ?CareEntry.fromJson(item),
    ];
  }

  Future<CareEntry> addCare(String herdId, CareDraft draft) async =>
      CareEntry.fromJson(
        await _send('POST', '/herds/$herdId/care', body: draft.toJson()),
      ) ??
      (throw const ApiException(500, 'Réponse du serveur illisible.'));

  Future<void> deleteCare(String careId) async {
    try {
      await _send('DELETE', '/care/$careId');
    } on ApiException catch (e) {
      if (e.statusCode != 404) rethrow;
    }
  }

  Future<List<WaterPoint>> waterPoints(
    double lat,
    double lng, {
    int radiusKm = 30,
  }) async {
    final body = await _send(
      'GET',
      '/water-points',
      query: {'lat': '$lat', 'lng': '$lng', 'radiusKm': '$radiusKm'},
    );
    return [
      for (final item in body as List<dynamic>)
        ?WaterPoint.fromJson(item),
    ];
  }

  Future<void> addWaterPoint({
    required WaterKind kind,
    required String name,
    required double lat,
    required double lng,
    required bool shared,
  }) => _send(
    'POST',
    '/water-points',
    body: {
      'kind': kind.name,
      'name': name.trim(),
      'lat': lat,
      'lng': lng,
      'shared': shared,
    },
  );

  Future<void> setWaterStatus(String pointId, WaterStatus status) => _send(
    'PUT',
    '/water-points/$pointId/status',
    body: {'status': status.name},
  );

  Future<void> deleteWaterPoint(String pointId) =>
      _send('DELETE', '/water-points/$pointId');

  // ------------------------------------------------------------------ vol

  Future<TheftReport> reportTheft(
    String trackerId, {
    required bool shareCommunity,
    DateTime? since,
    String? note,
  }) async => _report(
    await _send(
      'POST',
      '/trackers/$trackerId/theft-reports',
      body: {
        'shareCommunity': shareCommunity,
        if (since != null) 'since': since.toUtc().toIso8601String(),
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
    ),
  );

  Future<List<TheftReport>> theftReports() async {
    final body = await _send('GET', '/theft-reports');
    return [
      for (final item in body as List<dynamic>)
        ?TheftReport.fromJson(item),
    ];
  }

  Future<TheftReport> markFound(String reportId) async =>
      _report(await _send('PUT', '/theft-reports/$reportId/found'));

  /// Lien de 30 jours vers le dossier PDF pour la plainte.
  Future<String> theftDocumentUrl(String reportId) async {
    final body = await _send('POST', '/theft-reports/$reportId/document');
    return switch (body) {
      {'url': final String url} => url,
      _ => throw const ApiException(500, 'Réponse du serveur illisible.'),
    };
  }

  Future<CommunityWatch?> communityWatch() async =>
      CommunityWatch.fromJson(await _send('GET', '/community/watch'));

  Future<CommunityWatch> setCommunityWatch(CommunityWatch watch) async =>
      CommunityWatch.fromJson(
        await _send('PUT', '/community/watch', body: watch.toJson()),
      ) ??
      (throw const ApiException(500, 'Réponse du serveur illisible.'));

  Future<void> stopCommunityWatch() => _send('DELETE', '/community/watch');

  /// Ce téléphone recevra les alertes, même application fermée.
  Future<void> registerDevice(String token, String platform) => _send(
    'PUT',
    '/me/devices',
    body: {'token': token, 'platform': platform},
  );

  Future<void> unregisterDevice(String token) =>
      _send('DELETE', '/me/devices/${Uri.encodeComponent(token)}');

  Future<List<CommunityAlert>> communityAlerts() async {
    final body = await _send('GET', '/community/alerts');
    return [
      for (final item in body as List<dynamic>)
        ?CommunityAlert.fromJson(item),
    ];
  }

  static TheftReport _report(Object? body) =>
      TheftReport.fromJson(body) ??
      (throw const ApiException(500, 'Réponse du serveur illisible.'));

  // ------------------------------------------------------------ troupeaux

  Future<List<Herd>> herds() async {
    final body = await _send('GET', '/herds');
    return [
      for (final item in body as List<dynamic>)
        ?Herd.fromJson(item),
    ];
  }

  Future<Herd> createHerd(HerdDraft draft) async =>
      _herd(await _send('POST', '/herds', body: draft.toJson()));

  Future<Herd> updateHerd(String herdId, HerdDraft draft) async =>
      _herd(await _send('PUT', '/herds/$herdId', body: draft.toJson()));

  Future<void> deleteHerd(String herdId) async {
    try {
      await _send('DELETE', '/herds/$herdId');
    } on ApiException catch (e) {
      if (e.statusCode != 404) rethrow;
    }
  }

  Future<Herd> setHerdCollars(String herdId, List<String> trackerIds) async =>
      _herd(
        await _send(
          'PUT',
          '/herds/$herdId/trackers',
          body: {'trackerIds': trackerIds},
        ),
      );

  /// Nombre de colliers mis à jour.
  Future<int> copyHerdSettings(String herdId, String fromTrackerId) async {
    final body = await _send(
      'POST',
      '/herds/$herdId/copy-settings',
      body: {'fromTrackerId': fromTrackerId},
    );
    return switch (body) {
      {'updated': final num n} => n.toInt(),
      _ => 0,
    };
  }

  static Herd _herd(Object? body) =>
      Herd.fromJson(body) ??
      (throw const ApiException(500, 'Réponse du serveur illisible.'));

  Future<void> setTheftWatch(String trackerId, TheftWatch watch) => _send(
    'PUT',
    '/trackers/$trackerId/theft-watch',
    body: watch.toJson(),
  );

  Future<Zone> createZone(String trackerId, ZoneDraft draft) async =>
      _zone(
        await _send('POST', '/trackers/$trackerId/zones', body: draft.toJson()),
      );

  Future<Zone> updateZone(String zoneId, ZoneDraft draft) async =>
      _zone(await _send('PUT', '/zones/$zoneId', body: draft.toJson()));

  /// Une zone déjà supprimée n'est pas une erreur.
  Future<void> deleteZone(String zoneId) async {
    try {
      await _send('DELETE', '/zones/$zoneId');
    } on ApiException catch (e) {
      if (e.statusCode != 404) rethrow;
    }
  }

  static Zone _zone(Object? body) =>
      Zone.fromJson(body) ??
      (throw const ApiException(500, 'Réponse du serveur illisible.'));

  Future<List<Fix>> history(String trackerId, DateTime since) async {
    final body = await _send(
      'GET',
      '/trackers/$trackerId/positions',
      query: {'since': since.toUtc().toIso8601String()},
    );
    return [
      for (final item in body as List<dynamic>)
        ?_parseFix(item),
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
      404 => 'Introuvable : il a peut-être été supprimé.',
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
      final map = item as Map<String, dynamic>;
      return RemoteTracker(
        Tracker(
          id: id,
          name: name,
          type: trackerType,
          protocol: linkProtocol,
          identifier: identifier,
          isOwner: role == 'owner',
          fence: _parseFence(map['geofence']),
          nightWatch: NightWatch.fromJson(map['nightWatch']),
          theftWatch: TheftWatch.fromJson(map['theftWatch']),
          herdId: map['herdId'] as String?,
          stolen: map['stolen'] == true,
          stillMinutes: (map['stillMinutes'] as num?)?.toInt(),
          zones: [
            for (final zone in (map['zones'] as List<dynamic>?) ?? const [])
              ?Zone.fromJson(zone),
          ],
          returnBy: switch (map['returnBy']) {
            final String value => DateTime.tryParse(value)?.toUtc(),
            _ => null,
          },
        ),
        _parseFix(map['lastPosition']),
        deviceSeenAt: switch (map['deviceSeenAt']) {
          final String value => DateTime.tryParse(value)?.toUtc(),
          _ => null,
        },
      );
    }
    return null;
  }

  static GeoFence? _parseFence(Object? item) {
    if (item case {
      'lat': final num lat,
      'lng': final num lng,
      'radiusM': final num radius,
    } when radius > 0) {
      return GeoFence(
        lat: lat.toDouble(),
        lng: lng.toDouble(),
        radiusKm: radius / 1000,
      );
    }
    return null;
  }

  static const _alertKinds = {
    'left_zone': AlertKind.leftZone,
    'entered_zone': AlertKind.enteredZone,
    'night_movement': AlertKind.nightMovement,
    'speeding': AlertKind.speeding,
    'silent': AlertKind.silent,
    'low_battery': AlertKind.lowBattery,
    'isolated': AlertKind.isolated,
    'immobile': AlertKind.immobile,
    'arrived': AlertKind.arrived,
    'sos': AlertKind.sos,
    'not_returned': AlertKind.notReturned,
  };

  static RemoteAlert? _parseAlert(Object? item) {
    if (item case {
      'id': final num id,
      'trackerId': final String trackerId,
      'kind': final String kind,
      'occurredAt': final String occurredAt,
    }) {
      final alertKind = _alertKinds[kind];
      final time = DateTime.tryParse(occurredAt);
      if (alertKind == null || time == null) return null;
      final map = item as Map<String, dynamic>;
      final lat = (map['lat'] as num?)?.toDouble();
      final lng = (map['lng'] as num?)?.toDouble();
      final placed = lat != null && lng != null && Fix.isValid(lat, lng);
      return RemoteAlert(
        id: id.toInt(),
        trackerId: trackerId,
        kind: alertKind,
        time: time.toUtc(),
        lat: placed ? lat : null,
        lng: placed ? lng : null,
        zoneName: map['zoneName'] as String?,
        detail: _alertDetail(map),
      );
    }
    return null;
  }

  /// « 1,8 km » : virgule décimale, comme on l'écrit au Sénégal.
  static String _km(num meters) =>
      '${(meters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';

  /// La précision la plus parlante de l'alerte, en clair.
  static String? _alertDetail(Map<String, dynamic> map) {
    if (map['speedKmh'] case final num speed) return '${speed.round()} km/h';
    if (map['battery'] case final num battery) return 'batterie ${battery.round()} %';
    if (map['nearestM'] case final num nearest) {
      return nearest < 1000
          ? 'à ${nearest.round()} m des autres'
          : 'à ${_km(nearest)} des autres';
    }
    if (map['stillMinutes'] case final num minutes) {
      final m = minutes.round();
      return m < 60
          ? 'immobile depuis $m min'
          : 'immobile depuis ${m ~/ 60} h${m % 60 == 0 ? '' : ' ${(m % 60).toString().padLeft(2, '0')}'}';
    }
    if (map['movedM'] case final num moved) {
      return moved < 1000
          ? '${moved.round()} m parcourus'
          : '${_km(moved)} parcourus';
    }
    return null;
  }

  static ShareLink? _parseLink(Object? item) {
    if (item case {'id': final String id, 'expiresAt': final String expires}) {
      final expiresAt = DateTime.tryParse(expires);
      if (expiresAt == null) return null;
      return ShareLink(
        id: id,
        expiresAt: expiresAt.toUtc(),
        url: (item as Map<String, dynamic>)['url'] as String?,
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
