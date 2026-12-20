import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../domain/geo.dart';
import '../domain/phrases.dart';
import '../domain/place.dart';
import '../domain/protocol.dart';
import '../domain/tracker.dart';
import 'api_client.dart';
import 'app_database.dart';
import 'backend.dart';
import 'gps_recorder.dart';
import 'sync_service.dart';
import 'voice.dart';

/// État de l'application, partagé par tous les écrans.
///
/// Sans [backend], Topp fonctionne en mode local : tout reste sur le
/// téléphone. Avec, il faut un compte, et les traceurs sont partagés avec
/// le serveur.
class AppStore extends ChangeNotifier {
  AppStore({required this.db, required this.places, this.backend});

  final AppDatabase db;
  final PlaceIndex places;
  final Backend? backend;

  final _recorder = GpsRecorder();
  final _voice = Voice();
  SyncService? _sync;
  StreamSubscription<bool>? _authSubscription;
  Timer? _pokeTimer;

  List<Tracker> trackers = const [];
  List<TrackerAlert> alerts = const [];
  final Map<String, Fix> lastFixes = {};
  final Set<String> _outside = {};

  SyncState syncState = SyncState.localOnly;
  int pending = 0;
  int unseenAlerts = 0;
  VoiceLanguage language = VoiceLanguage.wolof;
  int retentionDays = 30;
  String trustedContact = '';

  bool get isLocalOnly => backend == null;
  bool get needsSignIn => backend != null && !backend!.auth.isSignedIn;
  String? get accountPhone => backend?.auth.phone;
  String? get gpsServerHost => backend?.gpsServerHost;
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
    await _reloadTrackers();
    alerts = await db.alerts();
    notifyListeners();

    final backend = this.backend;
    if (backend == null) return;
    _authSubscription = backend.auth.signedInChanges.listen(
      (signedIn) => unawaited(_onAuthChanged(signedIn: signedIn)),
    );
    if (backend.auth.isSignedIn) _startSync(backend);
  }

  Future<void> _reloadTrackers() async {
    trackers = await db.trackers();
    lastFixes.clear();
    _outside.clear();
    for (final tracker in trackers) {
      final fix = await db.lastFix(tracker.id);
      if (fix == null) continue;
      lastFixes[tracker.id] = fix;
      final fence = tracker.fence;
      if (fence != null && isOutside(fence, fix)) _outside.add(tracker.id);
    }
    pending = await db.pendingCount();
  }

  // ------------------------------------------------------------------ compte

  Future<void> sendCode(String phone) => backend!.auth.sendCode(phone);

  Future<void> verifyCode(String phone, String code) =>
      backend!.auth.verifyCode(phone, code);

  Future<void> _onAuthChanged({required bool signedIn}) async {
    final backend = this.backend!;
    if (signedIn && _sync == null) _startSync(backend);
    if (!signedIn && _sync != null) await _leaveAccount();
    notifyListeners();
  }

  void _startSync(Backend backend) {
    final sync = _sync = SyncService(
      db: db,
      api: backend.api,
      onRemote: _applyRemote,
      onGone: _forgetTracker,
      onState: (state) {
        syncState = state;
        notifyListeners();
      },
    );
    sync.start();
    // Une position change sur le serveur : on relit, au plus toutes les 2 s.
    backend.live.start(() {
      _pokeTimer ??= Timer(const Duration(seconds: 2), () {
        _pokeTimer = null;
        unawaited(_sync?.syncNow());
      });
    });
  }

  /// Déconnexion : tout ce qui appartient au compte quitte ce téléphone.
  Future<void> signOut() async {
    await backend?.auth.signOut();
    await _leaveAccount();
    notifyListeners();
  }

  Future<void> _leaveAccount() async {
    await _recorder.stop();
    _pokeTimer?.cancel();
    _pokeTimer = null;
    backend?.live.stop();
    _sync?.dispose();
    _sync = null;
    syncState = SyncState.signedOut;
    await db.clearAccountData();
    await _reloadTrackers();
    alerts = await db.alerts();
    unseenAlerts = 0;
  }

  Future<void> syncNow() async => _sync?.syncNow();

  /// Applique l'état du serveur : il fait foi pour la liste des traceurs.
  Future<void> _applyRemote(List<RemoteTracker> remote) async {
    // Un traceur adopté a des positions en attente : on relance tout de
    // suite un envoi plutôt que d'attendre le prochain tour.
    final adopted = await _adoptLocalTrackers();
    if (adopted.isNotEmpty) unawaited(_sync?.syncNow());
    final local = {for (final t in await db.trackers()) t.id: t};
    final thisPhoneId = (await db.settings())['this_phone'];
    for (final item in remote) {
      await db.upsertRemoteTracker(item.tracker);
      local.remove(item.tracker.id);
    }
    // Supprimés ailleurs ou partage retiré. Les traceurs encore locaux
    // attendent leur adoption ; ceux tout juste adoptés sont absents de la
    // liste, lue avant leur création.
    final goneTrackers = local.values.where(
      (t) => isServerId(t.id) && !adopted.contains(t.id),
    );
    for (final gone in goneTrackers) {
      if (gone.id == thisPhoneId) await _recorder.stop();
      await db.deleteTracker(gone.id);
    }
    await _reloadTrackers();
    for (final item in remote) {
      final last = item.last;
      if (last != null && item.tracker.id != thisPhoneId) {
        await record(item.tracker.id, last, synced: true);
      }
    }
    notifyListeners();
  }

  /// Les traceurs créés avant la connexion sont envoyés au serveur. Un
  /// échec laisse le traceur local, et on réessaiera à la prochaine
  /// synchronisation. Renvoie les nouveaux identifiants des traceurs adoptés.
  Future<Set<String>> _adoptLocalTrackers() async {
    final api = backend!.api;
    final adopted = <String>{};
    for (final t in await db.trackers()) {
      if (isServerId(t.id)) continue;
      try {
        final created = await api.createTracker(
          name: t.name,
          type: t.type,
          protocol: t.protocol,
          identifier: t.identifier,
          consent: t.type == TrackerType.person,
        );
        await db.replaceTrackerId(
          t.id,
          created.tracker.copyWith(
            isThisPhone: t.isThisPhone,
            fence: () => t.fence,
          ),
        );
        if (t.isThisPhone) {
          await db.saveSetting('this_phone', created.tracker.id);
        }
        adopted.add(created.tracker.id);
      } on ApiException catch (e) {
        if (e.isOffline || e.isUnauthorized) rethrow;
        debugPrint('Traceur ${t.id} non adopté : ${e.message}');
      }
    }
    return adopted;
  }

  Future<void> _forgetTracker(String trackerId) async {
    if (byId(trackerId)?.isThisPhone ?? false) await _recorder.stop();
    await db.deleteTracker(trackerId);
    await _reloadTrackers();
    notifyListeners();
  }

  // ---------------------------------------------------------------- traceurs

  /// Avec un compte, le serveur crée le traceur : il faut du réseau.
  /// Lève [ApiException] avec un message montrable tel quel.
  Future<Tracker> addTracker({
    required String name,
    required TrackerType type,
    required LinkProtocol protocol,
    String? identifier,
  }) async {
    final isPhone = protocol == LinkProtocol.phone;
    final Tracker tracker;
    final api = backend?.api;
    if (api == null) {
      tracker = Tracker(
        id: _randomCode(12),
        name: name,
        type: type,
        protocol: protocol,
        identifier: isPhone ? 'topp-${_randomCode(16)}' : identifier!,
        isThisPhone: isPhone,
      );
    } else {
      final created = await api.createTracker(
        name: name,
        type: type,
        protocol: protocol,
        identifier: identifier,
        consent: type == TrackerType.person,
      );
      tracker = created.tracker.copyWith(isThisPhone: isPhone);
    }
    await db.insertTracker(tracker);
    if (isPhone) await db.saveSetting('this_phone', tracker.id);
    trackers = [...trackers, tracker];
    notifyListeners();
    return tracker;
  }

  Future<void> removeTracker(Tracker tracker) async {
    if (backend != null && isServerId(tracker.id)) {
      await backend!.api.deleteTracker(tracker.id);
    }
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

  /// Trajet des dernières 24 heures. Pour un traceur suivi ailleurs, il est
  /// lu sur le serveur puis gardé pour être revu hors ligne.
  Future<List<Fix>> todayTrack(String trackerId) async {
    final since = DateTime.now().subtract(const Duration(hours: 24));
    final tracker = byId(trackerId);
    final api = backend?.api;
    if (api != null && tracker != null && !tracker.isThisPhone &&
        isServerId(trackerId)) {
      try {
        for (final fix in await api.history(trackerId, since)) {
          await db.insertFix(trackerId, fix, synced: true);
        }
      } on ApiException catch (e) {
        debugPrint('Trajet lu hors ligne : ${e.message}');
      }
    }
    return db.history(trackerId, since);
  }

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
    unawaited(syncNow());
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

  Future<void> _refreshPending() async {
    pending = await db.pendingCount();
    notifyListeners();
  }

  Future<void> _purge() => db.purgeBefore(
    DateTime.now().subtract(Duration(days: retentionDays)),
  );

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
    unawaited(_authSubscription?.cancel());
    _pokeTimer?.cancel();
    backend?.live.stop();
    _sync?.dispose();
    unawaited(_recorder.stop());
    super.dispose();
  }
}
