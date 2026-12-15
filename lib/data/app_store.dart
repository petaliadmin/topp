import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../domain/geo.dart';
import '../domain/phrases.dart';
import '../domain/place.dart';
import '../domain/protocol.dart';
import '../domain/tracker.dart';
import 'app_database.dart';
import 'gps_recorder.dart';
import 'sync_service.dart';
import 'traccar_client.dart';
import 'voice.dart';

/// État de l'application, partagé par tous les écrans.
class AppStore extends ChangeNotifier {
  AppStore({required this.db, required this.places});

  final AppDatabase db;
  final PlaceIndex places;

  final _recorder = GpsRecorder();
  final _voice = Voice();
  final _secrets = const FlutterSecureStorage();
  late final _sync = SyncService(
    db: db,
    onFix: (tracker, fix) => record(tracker.id, fix, synced: true),
    onState: (state) {
      syncState = state;
      unawaited(_refreshPending());
    },
  );

  List<Tracker> trackers = const [];
  List<TrackerAlert> alerts = const [];
  final Map<String, Fix> lastFixes = {};
  final Set<String> _outside = {};

  SyncState syncState = SyncState.notConfigured;
  ServerConfig? server;
  int pending = 0;
  int unseenAlerts = 0;
  VoiceLanguage language = VoiceLanguage.wolof;
  int retentionDays = 30;
  String trustedContact = '';

  bool get isRecording => _recorder.isRecording;
  Tracker? get thisPhone => trackers.where((t) => t.isThisPhone).firstOrNull;
  Tracker? byId(String id) => trackers.where((t) => t.id == id).firstOrNull;

  Future<void> load() async {
    final settings = await db.settings();
    language = settings['language'] == 'french'
        ? VoiceLanguage.french
        : VoiceLanguage.wolof;
    retentionDays = int.tryParse(settings['retention'] ?? '') ?? 30;
    trustedContact = settings['contact'] ?? '';
    await _purge();

    trackers = await db.trackers();
    alerts = await db.alerts();
    for (final tracker in trackers) {
      final fix = await db.lastFix(tracker.id);
      if (fix == null) continue;
      lastFixes[tracker.id] = fix;
      final fence = tracker.fence;
      if (fence != null && isOutside(fence, fix)) _outside.add(tracker.id);
    }
    pending = await db.pendingCount();
    notifyListeners();
    await _loadServer(settings);
  }

  // ---------------------------------------------------------------- traceurs

  Future<Tracker> addTracker({
    required String name,
    required TrackerType type,
    required LinkProtocol protocol,
    required String identifier,
  }) async {
    final tracker = Tracker(
      id: _randomCode(12),
      name: name,
      type: type,
      protocol: protocol,
      identifier: identifier,
      isThisPhone: protocol == LinkProtocol.phone,
    );
    await db.insertTracker(tracker);
    trackers = [...trackers, tracker];
    notifyListeners();
    unawaited(_sync.syncNow());
    return tracker;
  }

  Future<void> removeTracker(Tracker tracker) async {
    if (tracker.isThisPhone) await _recorder.stop();
    await db.deleteTracker(tracker.id);
    trackers = trackers.where((t) => t.id != tracker.id).toList();
    alerts = alerts.where((a) => a.trackerId != tracker.id).toList();
    lastFixes.remove(tracker.id);
    _outside.remove(tracker.id);
    await _refreshPending();
  }

  Future<void> setFence(Tracker tracker, GeoFence? fence) async {
    await db.saveFence(tracker.id, fence);
    trackers = [
      for (final t in trackers) t.id == tracker.id ? t.withFence(fence) : t,
    ];
    final fix = lastFixes[tracker.id];
    // Déplacer une zone ne doit pas déclencher d'alerte immédiate.
    if (fence != null && fix != null && isOutside(fence, fix)) {
      _outside.add(tracker.id);
    } else {
      _outside.remove(tracker.id);
    }
    notifyListeners();
  }

  Future<List<Fix>> todayTrack(String trackerId) => db.history(
    trackerId,
    DateTime.now().subtract(const Duration(hours: 24)),
  );

  // --------------------------------------------------------------- positions

  Future<void> record(String trackerId, Fix fix, {bool synced = false}) async {
    if (!Fix.isValid(fix.lat, fix.lng) || byId(trackerId) == null) return;
    if (!await db.insertFix(trackerId, fix, synced: synced)) return;
    final known = lastFixes[trackerId];
    if (known == null || fix.time.isAfter(known.time)) {
      lastFixes[trackerId] = fix;
      await _checkFence(trackerId, fix);
    }
    if (!synced) pending++;
    notifyListeners();
  }

  Future<void> _checkFence(String trackerId, Fix fix) async {
    final tracker = byId(trackerId);
    final fence = tracker?.fence;
    if (tracker == null || fence == null) return;
    if (!isOutside(fence, fix)) {
      _outside.remove(trackerId);
    } else if (_outside.add(trackerId)) {
      await _raise(tracker, AlertKind.leftZone, fix);
    }
  }

  Future<void> _raise(Tracker tracker, AlertKind kind, Fix? fix) async {
    final alert = TrackerAlert(
      trackerId: tracker.id,
      kind: kind,
      time: DateTime.now().toUtc(),
      place: fix == null ? 'lieu inconnu' : places.describe(fix.lat, fix.lng),
    );
    await db.insertAlert(alert);
    alerts = [alert, ...alerts];
    unseenAlerts++;
    notifyListeners();
    unawaited(_voice.speak(alertPhrase(tracker, kind), language));
  }

  Future<void> raiseSos(Tracker tracker) =>
      _raise(tracker, AlertKind.sos, lastFixes[tracker.id]);

  void markAlertsSeen() {
    if (unseenAlerts == 0) return;
    unseenAlerts = 0;
    notifyListeners();
  }

  Future<void> speak(Phrase phrase) => _voice.speak(phrase, language);

  // ----------------------------------------------------- GPS de ce téléphone

  Future<GpsProblem?> startRecording() async {
    final phone = thisPhone;
    if (phone == null) return null;
    final problem = await _recorder.start(
      onFix: (fix) => unawaited(record(phone.id, fix)),
      onStopped: notifyListeners,
    );
    notifyListeners();
    return problem;
  }

  Future<void> stopRecording() async {
    await _recorder.stop();
    notifyListeners();
    unawaited(_sync.syncNow());
  }

  // ---------------------------------------------------------------- réglages

  Future<void> setLanguage(VoiceLanguage value) async {
    language = value;
    notifyListeners();
    await db.saveSetting('language', value.name);
  }

  Future<void> setRetention(int days) async {
    retentionDays = days;
    notifyListeners();
    await db.saveSetting('retention', '$days');
    await _purge();
    await _refreshPending();
  }

  Future<void> setTrustedContact(String phone) async {
    trustedContact = phone;
    notifyListeners();
    await db.saveSetting('contact', phone);
  }

  Future<void> saveServer(ServerConfig config) async {
    await db.saveSetting('api_url', '${config.apiUrl}');
    await db.saveSetting('ingest_url', '${config.ingestUrl}');
    // Le jeton est chiffré par Android, jamais écrit dans la base.
    await _secrets.write(key: 'server_token', value: config.token);
    server = config;
    _sync.configure(TraccarClient(config));
    notifyListeners();
  }

  Future<void> disconnectServer() async {
    await _secrets.delete(key: 'server_token');
    server = null;
    _sync.configure(null);
    notifyListeners();
  }

  Future<void> syncNow() => _sync.syncNow();

  Future<void> _loadServer(Map<String, String> settings) async {
    final api = ServerConfig.parseUrl(settings['api_url'] ?? '');
    final ingest = ServerConfig.parseUrl(settings['ingest_url'] ?? '');
    if (api == null || ingest == null) return;
    String? token;
    try {
      token = await _secrets.read(key: 'server_token');
    } on Exception catch (e) {
      debugPrint('Coffre sécurisé illisible : $e');
    }
    if (token == null) return;
    server = ServerConfig(apiUrl: api, ingestUrl: ingest, token: token);
    _sync.configure(TraccarClient(server!));
    notifyListeners();
  }

  Future<void> _refreshPending() async {
    pending = await db.pendingCount();
    notifyListeners();
  }

  Future<void> _purge() => db.purgeBefore(
    DateTime.now().subtract(Duration(days: retentionDays)),
  );

  /// Code difficile à deviner : il identifie l'appareil auprès du serveur.
  static String newPhoneIdentifier() => 'topp-${_randomCode(16)}';

  static String _randomCode(int length) {
    const alphabet = 'abcdefghjkmnpqrstuvwxyz23456789';
    final random = Random.secure();
    return [
      for (var i = 0; i < length; i++)
        alphabet[random.nextInt(alphabet.length)],
    ].join();
  }

  @override
  void dispose() {
    _sync.dispose();
    unawaited(_recorder.stop());
    super.dispose();
  }
}
