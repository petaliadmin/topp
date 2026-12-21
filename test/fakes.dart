import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:topp/data/api_client.dart';
import 'package:topp/data/app_database.dart';
import 'package:topp/data/backend.dart';
import 'package:topp/data/push.dart';
import 'package:topp/domain/tracker.dart';

Future<AppDatabase> memoryDatabase() {
  sqfliteFfiInit();
  return AppDatabase.open(
    factory: databaseFactoryFfiNoIsolate,
    path: inMemoryDatabasePath,
  );
}

Fix fixAt(int minute, {double speed = 40}) => Fix(
  lat: 14.7 + minute / 1000,
  lng: -17,
  time: DateTime.utc(2026, 12, 20, 10).add(Duration(minutes: minute)),
  speedKmh: speed,
);

/// Faux serveur Topp : se comporte comme l'API NestJS, en mémoire.
class FakeApiServer {
  final Map<String, Map<String, dynamic>> trackers = {};
  final Map<String, Set<String>> positions = {};
  final List<Map<String, dynamic>> alerts = [];
  final Map<String, Map<String, dynamic>> shareLinks = {};
  final List<http.Request> requests = [];

  /// Domaine enregistré sur le compte (`/me`).
  String? domain;

  /// Troupeaux du compte, par identifiant.
  final Map<String, Map<String, dynamic>> herds = {};
  final List<String> copiedFrom = [];

  /// Déclarations de vol, inscription et alertes entre éleveurs.
  final List<Map<String, dynamic>> theftReports = [];
  Map<String, dynamic>? watch;
  final List<Map<String, dynamic>> communityAlerts = [];

  /// Carnet sanitaire par troupeau, et points d'eau.
  final Map<String, List<Map<String, dynamic>>> care = {};
  final List<Map<String, dynamic>> waterPoints = [];
  bool offline = false;

  /// Téléphones enregistrés pour les notifications (jeton → plateforme).
  final Map<String, String> devices = {};

  /// Statut imposé pour les envois de positions (500, 404…).
  int? positionsStatus;
  int _next = 1;

  String addRemote({
    required String name,
    String type = 'truck',
    String protocol = 'gt06',
    String role = 'owner',
    Map<String, dynamic>? lastPosition,
  }) {
    final id = '00000000-0000-4000-8000-${'${_next++}'.padLeft(12, '0')}';
    trackers[id] = {
      'id': id,
      'name': name,
      'type': type,
      'protocol': protocol,
      'identifier': 'appareil-$_next',
      'role': role,
      'lastPosition': lastPosition,
      'geofence': null,
      'returnBy': null,
      'zones': <Map<String, dynamic>>[],
      'nightWatch': null,
      'theftWatch': null,
      'herdId': null,
      'stolen': false,
      'stillMinutes': null,
    };
    return id;
  }

  List<Map<String, dynamic>> zonesOf(String trackerId) =>
      (trackers[trackerId]!['zones'] as List).cast<Map<String, dynamic>>();

  /// Alerte levée par le serveur, comme le ferait la base.
  int addAlert(
    String trackerId,
    String kind, {
    DateTime? at,
    String? zoneName,
    Map<String, dynamic> extra = const {},
  }) {
    final id = alerts.length + 1;
    alerts.insert(0, {
      ...extra,
      'zoneName': zoneName,
      'id': id,
      'trackerId': trackerId,
      'kind': kind,
      'occurredAt': (at ?? DateTime.now()).toUtc().toIso8601String(),
      'lat': 14.791,
      'lng': -16.926,
    });
    return id;
  }

  late final http.Client client = MockClient((request) async {
    requests.add(request);
    if (offline) throw http.ClientException('pas de réseau');
    final path = request.url.path;
    final parts = path.split('/').where((p) => p.isNotEmpty).toList();
    if (path == '/trackers' && request.method == 'GET') {
      return _json(trackers.values.toList());
    }
    if (path == '/trackers' && request.method == 'POST') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final identifier = body['identifier'] as String?;
      if (identifier != null &&
          trackers.values.any((t) => t['identifier'] == identifier)) {
        return _json({'message': 'Cet appareil est déjà suivi.'}, 409);
      }
      final id = addRemote(
        name: body['name'] as String,
        type: body['type'] as String,
        protocol: body['protocol'] as String,
      );
      trackers[id]!['identifier'] = identifier ?? 'topp-serveur-$_next';
      return _json(trackers[id], 201);
    }
    if (path == '/alerts' && request.method == 'GET') return _json(alerts);
    if (path == '/herds' && request.method == 'GET') {
      return _json(herds.values.toList());
    }
    if (path == '/herds' && request.method == 'POST') {
      final id = 'herd-${herds.length + 1}';
      herds[id] = {
        ...jsonDecode(request.body) as Map<String, dynamic>,
        'id': id,
        'isOwner': true,
        'trackerIds': <String>[],
      };
      return _json(herds[id], 201);
    }
    if (parts case ['herds', final herdId, ...final rest]) {
      final herd = herds[herdId];
      if (herd == null) return _json({}, 404);
      switch ((rest, request.method)) {
        case ([], 'PUT'):
          herd.addAll(jsonDecode(request.body) as Map<String, dynamic>);
          return _json(herd);
        case ([], 'DELETE'):
          herds.remove(herdId);
          for (final t in trackers.values) {
            if (t['herdId'] == herdId) t['herdId'] = null;
          }
          return http.Response('', 204);
        case (['trackers'], 'PUT'):
          final ids = ((jsonDecode(request.body) as Map)['trackerIds'] as List)
              .cast<String>();
          for (final entry in trackers.entries) {
            if (ids.contains(entry.key)) {
              entry.value['herdId'] = herdId;
            } else if (entry.value['herdId'] == herdId) {
              entry.value['herdId'] = null;
            }
          }
          herd['trackerIds'] = ids;
          return _json(herd);
        case (['copy-settings'], 'POST'):
          final from =
              (jsonDecode(request.body) as Map)['fromTrackerId'] as String;
          copiedFrom.add(from);
          final others = (herd['trackerIds'] as List).where((id) => id != from);
          return _json({'updated': others.length}, 201);
      }
    }
    if (parts case ['herds', final herdId, 'care']) {
      final list = care.putIfAbsent(herdId, () => []);
      if (request.method == 'POST') {
        final entry = {
          ...jsonDecode(request.body) as Map<String, dynamic>,
          'id': 'soin-${list.length + 1}',
          'herdId': herdId,
        };
        list.insert(0, entry);
        // Comme le serveur : le prochain rappel remonte dans le troupeau.
        if (entry['nextDue'] case final String due) {
          herds[herdId]?['nextCare'] = {'label': entry['label'], 'dueOn': due};
        }
        return _json(entry, 201);
      }
      return _json(list);
    }
    if (parts case ['care', final careId] when request.method == 'DELETE') {
      for (final list in care.values) {
        list.removeWhere((e) => e['id'] == careId);
      }
      return http.Response('', 204);
    }
    if (path == '/water-points') {
      if (request.method == 'POST') {
        final point = {
          ...jsonDecode(request.body) as Map<String, dynamic>,
          'id': 'eau-${waterPoints.length + 1}',
          'status': 'ok',
          'statusAt': DateTime.now().toUtc().toIso8601String(),
          'distanceKm': 0.0,
          'isOwn': true,
        };
        waterPoints.add(point);
        return _json({'id': point['id']}, 201);
      }
      return _json(waterPoints);
    }
    if (parts case ['water-points', final pointId, 'status']) {
      final point = waterPoints.firstWhere((p) => p['id'] == pointId);
      point['status'] = (jsonDecode(request.body) as Map)['status'];
      return http.Response('', 204);
    }
    if (path == '/theft-reports' && request.method == 'GET') {
      return _json(theftReports);
    }
    if (parts case ['theft-reports', final reportId, final action]) {
      final report = theftReports.where((r) => r['id'] == reportId).firstOrNull;
      if (report == null) return _json({}, 404);
      if (action == 'found' && request.method == 'PUT') {
        report
          ..['status'] = 'found'
          ..['foundAt'] = DateTime.now().toUtc().toIso8601String();
        trackers[report['trackerId']]?['stolen'] = false;
        return _json(report);
      }
      if (action == 'document' && request.method == 'POST') {
        return _json({
          'url': 'https://api.test/d/dossier-$reportId',
          'expiresAt': DateTime.now().toUtc().toIso8601String(),
        }, 201);
      }
    }
    if (path == '/community/watch') {
      switch (request.method) {
        case 'PUT':
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          // Le serveur arrondit au kilomètre.
          watch = {
            'lat': ((body['lat'] as num) * 100).round() / 100,
            'lng': ((body['lng'] as num) * 100).round() / 100,
            'radiusKm': body['radiusKm'],
          };
          return _json(watch);
        case 'DELETE':
          watch = null;
          return http.Response('', 204);
        default:
          return watch == null ? http.Response('', 200) : _json(watch);
      }
    }
    if (path == '/community/alerts') {
      return _json(watch == null ? [] : communityAlerts);
    }
    if (parts case ['me', 'devices', ...final rest]) {
      if (request.method == 'PUT' && rest.isEmpty) {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        devices[body['token'] as String] = body['platform'] as String;
        return http.Response('', 204);
      }
      if (request.method == 'DELETE' && rest.length == 1) {
        devices.remove(Uri.decodeComponent(rest.single));
        return http.Response('', 204);
      }
    }
    if (path == '/me') {
      if (request.method == 'PUT') {
        domain = (jsonDecode(request.body) as Map<String, dynamic>)['domain']
            as String?;
      }
      return _json({'domain': domain, 'domainUpdatedAt': null});
    }
    if (parts case ['zones', final zoneId]) {
      for (final tracker in trackers.values) {
        final zones = (tracker['zones'] as List).cast<Map<String, dynamic>>();
        final index = zones.indexWhere((z) => z['id'] == zoneId);
        if (index < 0) continue;
        if (tracker['role'] != 'owner') return _json({}, 403);
        if (request.method == 'DELETE') {
          zones.removeAt(index);
          return http.Response('', 204);
        }
        zones[index] = {
          ...zones[index],
          ...jsonDecode(request.body) as Map<String, dynamic>,
        };
        return _json(zones[index]);
      }
      return _json({'message': 'Zone introuvable'}, 404);
    }
    if (parts case ['share-links', final linkId]
        when request.method == 'DELETE') {
      return shareLinks.remove(linkId) == null
          ? _json({'message': 'Lien introuvable'}, 404)
          : http.Response('', 204);
    }
    if (parts case ['trackers', final id, final action]
        when action != 'positions') {
      final tracker = trackers[id];
      if (tracker == null) return _json({}, 404);
      final owner = tracker['role'] == 'owner';
      final body = request.body.isEmpty
          ? const <String, dynamic>{}
          : jsonDecode(request.body) as Map<String, dynamic>;
      switch ((action, request.method)) {
        case ('sos', 'POST'):
          return _json({'id': addAlert(id, 'sos')}, 201);
        case (_, _) when !owner:
          return _json({'message': 'Action non autorisée.'}, 403);
        case ('geofence', 'PUT'):
          tracker['geofence'] = {...body, 'isOutside': false};
          return _json(tracker['geofence']);
        case ('geofence', 'DELETE'):
          tracker['geofence'] = null;
          return http.Response('', 204);
        case ('return', 'PUT'):
          tracker['returnBy'] = body['returnBy'];
          return http.Response('', 204);
        case ('health-watch', 'PUT'):
          tracker['stillMinutes'] = body['stillMinutes'];
          return http.Response('', 204);
        case ('theft-reports', 'POST'):
          if (theftReports.any((r) => r['trackerId'] == id && r['status'] == 'stolen')) {
            return _json({'message': 'Un vol est déjà déclaré pour ce traceur.'}, 409);
          }
          final now = DateTime.now().toUtc();
          final report = {
            'id': 'vol-${theftReports.length + 1}',
            'trackerId': id,
            'status': 'stolen',
            'since': body['since'] ??
                now.subtract(const Duration(hours: 6)).toIso8601String(),
            'reportedAt': now.toIso8601String(),
            'foundAt': null,
            'note': body['note'],
            'sharedWithCommunity': body['shareCommunity'],
          };
          theftReports.insert(0, report);
          tracker['stolen'] = true;
          return _json(report, 201);
        case ('theft-watch', 'PUT'):
          final empty = body.values.every((v) => v == null);
          tracker['theftWatch'] = empty ? null : body;
          return http.Response('', 204);
        case ('night-watch', 'PUT'):
          tracker['nightWatch'] = body;
          return http.Response('', 204);
        case ('night-watch', 'DELETE'):
          tracker['nightWatch'] = null;
          return http.Response('', 204);
        case ('zones', 'POST'):
          final zones = (tracker['zones'] as List).cast<Map<String, dynamic>>();
          final zone = {
            ...body,
            'id': 'zone-${zones.length + 1}',
            'trackerId': id,
            'shape': 'polygon',
            'isViolated': false,
            'isPrimary': false,
            'confirmations': 2,
          };
          zones.add(zone);
          return _json(zone, 201);
        case ('share-links', 'POST'):
          final linkId = 'lien-${shareLinks.length + 1}';
          final expires = DateTime.now().toUtc().add(
            Duration(minutes: body['durationMinutes'] as int),
          );
          shareLinks[linkId] = {
            'id': linkId,
            'trackerId': id,
            'expiresAt': expires.toIso8601String(),
          };
          return _json({
            ...shareLinks[linkId]!,
            'url': 'https://api.test/s/jeton$linkId',
          }, 201);
        case ('share-links', 'GET'):
          return _json(
            shareLinks.values.where((l) => l['trackerId'] == id).toList(),
          );
      }
    }
    if (parts.length == 2 && request.method == 'DELETE') {
      return trackers.remove(parts[1]) == null
          ? _json({'message': 'Traceur introuvable'}, 404)
          : http.Response('', 204);
    }
    if (parts.length == 3 && request.method == 'POST') {
      if (positionsStatus case final status?) return _json({}, status);
      if (!trackers.containsKey(parts[1])) return _json({}, 404);
      final batch = (jsonDecode(request.body) as Map)['positions'] as List;
      final seen = positions.putIfAbsent(parts[1], () => {});
      var accepted = 0;
      for (final p in batch) {
        if (seen.add((p as Map)['recordedAt'] as String)) accepted++;
      }
      return _json({
        'accepted': accepted,
        'duplicates': batch.length - accepted,
        'rejected': 0,
      });
    }
    return _json({'message': 'Route inconnue'}, 404);
  });

  ToppApi api() => ToppApi(
    Uri.parse('https://api.test'),
    ({bool refresh = false}) async => 'jeton',
    client: client,
  );

  static http.Response _json(Object? body, [int status = 200]) =>
      http.Response.bytes(
        utf8.encode(jsonEncode(body)),
        status,
        headers: {'content-type': 'application/json'},
      );
}

class FakeAuth implements AuthGateway {
  final _changes = StreamController<bool>.broadcast();
  bool signedIn = false;
  final List<String> codesSentTo = [];

  @override
  bool get isSignedIn => signedIn;

  @override
  String? get phone => signedIn ? '+221770000001' : null;

  @override
  Stream<bool> get signedInChanges => _changes.stream;

  @override
  Future<String?> accessToken({bool refresh = false}) async =>
      signedIn ? 'jeton' : null;

  @override
  Future<void> sendCode(String phone) async => codesSentTo.add(phone);

  @override
  Future<void> verifyCode(String phone, String code) async {
    if (code != '123456') throw const AuthFailure('Code incorrect ou expiré.');
    signedIn = true;
    _changes.add(true);
  }

  @override
  Future<void> signOut() async {
    signedIn = false;
    _changes.add(false);
  }
}

class FakeLiveFeed implements LiveFeed {
  void Function()? listener;

  @override
  void start(void Function() onChange) => listener = onChange;

  @override
  void stop() => listener = null;
}

Backend fakeBackend(
  FakeApiServer server,
  FakeAuth auth, {
  FakePushChannel? push,
  String? gpsServerHost,
}) => Backend(
  auth: auth,
  api: server.api(),
  live: FakeLiveFeed(),
  push: push,
  gpsServerHost: gpsServerHost,
);

/// Notifications simulées : jeton fixe (ou refus), messages à la demande.
class FakePushChannel implements PushChannel {
  FakePushChannel({this.granted = true});

  bool granted;
  String currentToken = 'jeton-firebase-du-telephone-1';
  final _refreshes = StreamController<String>.broadcast();
  final _messages = StreamController<void>.broadcast();

  @override
  String get platform => 'android';

  @override
  Future<String?> token() async => granted ? currentToken : null;

  @override
  Stream<String> get tokenRefreshes => _refreshes.stream;

  @override
  Stream<void> get foregroundMessages => _messages.stream;

  void refresh(String token) {
    currentToken = token;
    _refreshes.add(token);
  }

  void message() => _messages.add(null);
}
