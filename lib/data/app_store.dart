import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../domain/app_domain.dart';
import '../domain/device_setup.dart';
import '../domain/geo.dart';
import '../domain/health.dart';
import '../domain/herd.dart';
import '../domain/phrases.dart';
import '../domain/place.dart';
import '../domain/protocol.dart';
import '../domain/theft.dart';
import '../domain/tracker.dart';
import '../domain/zone.dart';
import 'api_client.dart';
import 'app_database.dart';
import 'backend.dart';
import 'gps_recorder.dart';
import 'phone_system.dart';
import 'push.dart';
import 'sync_service.dart';
import 'voice.dart';

/// État de l'application, partagé par tous les écrans.
///
/// Sans [backend], Topp fonctionne en mode local : tout reste sur le
/// téléphone. Avec, il faut un compte, et les traceurs sont partagés avec
/// le serveur.
class AppStore extends ChangeNotifier {
  AppStore({
    required this.db,
    required PlaceIndex places,
    this.backend,
    GpsRecorder? recorder,
    this.system = const PhoneSystem(),
  }) : _basePlaces = places,
       _places = places,
       _recorder = recorder ?? GpsRecorder();

  final AppDatabase db;
  final Backend? backend;

  /// Villes et villages du pays, puis les repères de l'utilisateur.
  final PlaceIndex _basePlaces;
  PlaceIndex _places;
  List<Place> landmarks = const [];

  /// Villes et repères personnels : près de chez soi, « tout près du champ
  /// de Modou » parle plus que « à 3 km de Thiès ».
  PlaceIndex get places => _places;

  final GpsRecorder _recorder;

  /// Réglages Android qui peuvent couper le suivi de ce téléphone.
  final PhoneSystem system;

  /// La personne a démarré le suivi et ne l'a pas arrêté elle-même.
  bool trackingWanted = false;
  PhoneStatus? phoneStatus;
  Future<GpsProblem?>? _starting;

  final _voice = Voice();
  SyncService? _sync;
  StreamSubscription<bool>? _authSubscription;

  /// Notifications : jeton envoyé au compte et abonnements en cours.
  String? _pushToken;
  final List<StreamSubscription<Object?>> _pushSubscriptions = [];
  Timer? _pokeTimer;

  List<Tracker> trackers = const [];
  List<TrackerAlert> alerts = const [];
  final Map<String, Fix> lastFixes = {};

  /// Dernière connexion de chaque boîtier, lue au serveur (non gardée).
  final Map<String, DateTime> deviceSeen = {};

  /// Réglages SMS de chaque boîtier, gardés sur ce téléphone seulement :
  /// numéro de la puce, opérateur, fréquence et mot de passe.
  Map<String, DeviceProfile> deviceProfiles = const {};
  final Set<String> _outside = {};

  /// Faux jusqu'à la première lecture des alertes du serveur : les
  /// anciennes ne sont pas lues à voix haute à la connexion.
  bool _alertsPrimed = false;

  SyncState syncState = SyncState.localOnly;
  int pending = 0;
  int unseenAlerts = 0;
  VoiceLanguage language = VoiceLanguage.wolof;
  int retentionDays = 30;
  String trustedContact = '';

  /// Troupeaux du compte, gardés pour un usage hors ligne.
  List<Herd> herds = const [];

  /// Déclarations de vol des traceurs suivis.
  List<TheftReport> theftReports = const [];

  /// Inscription à l'alerte entre éleveurs, et vols signalés autour.
  CommunityWatch? communityWatch;
  List<CommunityAlert> communityAlerts = const [];
  bool _communityPrimed = false;

  /// Domaine choisi à l'entrée ; nul au tout premier lancement.
  AppDomain? domain;

  /// Vrai tant que le dernier choix fait sur ce téléphone n'a pas atteint
  /// le serveur : c'est alors lui qui fait foi.
  bool _domainDirty = false;

  /// Domaine utilisé pour l'interface, même avant le choix.
  AppDomain get activeDomain => domain ?? AppDomain.transport;

  bool get isLocalOnly => backend == null;
  bool get needsSignIn => backend != null && !backend!.auth.isSignedIn;
  String? get accountPhone => backend?.auth.phone;
  String? get gpsServerHost => backend?.gpsServerHost;
  bool get isRecording => _recorder.isRecording;

  /// Le suivi devrait tourner mais s'est arrêté (redémarrage, erreur GPS…).
  bool get trackingInterrupted =>
      trackingWanted && !isRecording && thisPhone != null;
  Tracker? get thisPhone => trackers.where((t) => t.isThisPhone).firstOrNull;
  Tracker? byId(String id) => trackers.where((t) => t.id == id).firstOrNull;

  Future<void> load() async {
    final settings = await db.settings();
    language = settings['language'] == 'french'
        ? VoiceLanguage.french
        : VoiceLanguage.wolof;
    retentionDays = int.tryParse(settings['retention'] ?? '') ?? 30;
    trustedContact = settings['contact'] ?? '';
    domain = AppDomain.tryParse(settings['domain']);
    herds = _decodeHerds(settings['herds']);
    theftReports = _decodeList(settings['theft_reports'], TheftReport.fromJson);
    communityAlerts = _decodeList(
      settings['community_alerts'],
      CommunityAlert.fromJson,
    );
    communityWatch = switch (settings['community_watch']) {
      final String source => _tryDecode(source, CommunityWatch.fromJson),
      _ => null,
    };
    _domainDirty = settings['domain_dirty'] == '1';
    _setLandmarks(_decodeLandmarks(settings['landmarks']));
    deviceProfiles = DeviceProfile.decodeAll(settings['device_profiles']);
    trackingWanted = settings['tracking_wanted'] == 'true';
    phoneStatus = await system.status();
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
      onAlerts: _applyAlerts,
      onState: (state) {
        syncState = state;
        notifyListeners();
      },
    );
    sync.start();
    unawaited(_reconcileDomain(backend.api));
    unawaited(_startPush(backend));
    // Une position change sur le serveur : on relit, au plus toutes les 2 s.
    backend.live.start(() {
      _pokeTimer ??= Timer(const Duration(seconds: 2), () {
        _pokeTimer = null;
        unawaited(_sync?.syncNow());
      });
    });
  }

  // ----------------------------------------------------------------- domaine

  /// Le choix fait sur ce téléphone est gardé tout de suite, puis envoyé au
  /// compte dès qu'il y a du réseau.
  Future<void> setDomain(AppDomain value) async {
    domain = value;
    _domainDirty = true;
    notifyListeners();
    await db.saveSetting('domain', value.name);
    await db.saveSetting('domain_dirty', '1');
    final backend = this.backend;
    if (backend != null && !needsSignIn) {
      await _reconcileDomain(backend.api);
    }
  }

  /// Un choix local non envoyé l'emporte ; sinon on reprend celui du
  /// compte (nouveau téléphone, réinstallation).
  Future<void> _reconcileDomain(ToppApi api) async {
    try {
      final local = domain;
      if (_domainDirty && local != null) {
        await api.setDomain(local);
        _domainDirty = false;
        await db.saveSetting('domain_dirty', '0');
        return;
      }
      final remote = await api.domain();
      if (remote == null) {
        if (local != null) await api.setDomain(local);
      } else if (remote != local) {
        domain = remote;
        await db.saveSetting('domain', remote.name);
        notifyListeners();
      }
    } on ApiException catch (e) {
      debugPrint('Domaine non synchronisé : ${e.message}');
    }
  }

  // ---------------------------------------------------------------- boîtiers

  Future<void> saveDeviceProfile(String trackerId, DeviceProfile profile) async {
    deviceProfiles = {...deviceProfiles, trackerId: profile};
    await db.saveSetting(
      'device_profiles',
      DeviceProfile.encodeAll(deviceProfiles),
    );
    notifyListeners();
  }

  /// Relit le serveur tout de suite (écran de réglage ouvert).
  Future<void> refreshNow() async => _sync?.syncNow();

  // ----------------------------------------------------------- notifications

  /// Enregistre ce téléphone pour recevoir les alertes application fermée.
  /// Sans réseau, la tentative suivante a lieu au prochain démarrage.
  Future<void> _startPush(Backend backend) async {
    final push = backend.push;
    if (push == null || _pushSubscriptions.isNotEmpty) return;
    _pushSubscriptions
      ..add(
        push.tokenRefreshes.listen(
          (token) => unawaited(_sendPushToken(backend.api, push, token)),
        ),
      )
      // Alerte reçue app ouverte : on relit tout de suite le serveur.
      ..add(push.foregroundMessages.listen((_) => unawaited(_sync?.syncNow())));
    final token = await push.token();
    if (token != null) await _sendPushToken(backend.api, push, token);
  }

  Future<void> _sendPushToken(
    ToppApi api,
    PushChannel push,
    String token,
  ) async {
    if (_sync == null) return; // Déconnecté entre-temps.
    try {
      await api.registerDevice(token, push.platform);
      _pushToken = token;
    } on ApiException catch (e) {
      debugPrint('Téléphone non enregistré pour les alertes : ${e.message}');
    }
  }

  /// Déconnexion : tout ce qui appartient au compte quitte ce téléphone.
  Future<void> signOut() async {
    // Avant de perdre la session : ce téléphone ne doit plus rien recevoir.
    final token = _pushToken;
    final api = backend?.api;
    if (token != null && api != null) {
      try {
        await api
            .unregisterDevice(token)
            .timeout(const Duration(seconds: 5));
      } on Object catch (e) {
        debugPrint('Désinscription des alertes impossible : $e');
      }
    }
    await backend?.auth.signOut();
    await _leaveAccount();
    notifyListeners();
  }

  Future<void> _leaveAccount() async {
    await _recorder.stop();
    await _setTrackingWanted(false);
    _pokeTimer?.cancel();
    _pokeTimer = null;
    backend?.live.stop();
    _sync?.dispose();
    _sync = null;
    // Copie d'abord : la déconnexion et l'écoute du compte peuvent arriver
    // ici en même temps.
    final subscriptions = List.of(_pushSubscriptions);
    _pushSubscriptions.clear();
    _pushToken = null;
    for (final subscription in subscriptions) {
      await subscription.cancel();
    }
    syncState = SyncState.signedOut;
    _alertsPrimed = false;
    await db.clearAccountData();
    deviceSeen.clear();
    // Les mots de passe des boîtiers du compte quittent aussi ce téléphone.
    deviceProfiles = const {};
    await db.saveSetting('device_profiles', '{}');
    herds = const [];
    await db.saveSetting('herds', '[]');
    theftReports = const [];
    communityAlerts = const [];
    communityWatch = null;
    _communityPrimed = false;
    for (final key in ['theft_reports', 'community_alerts']) {
      await db.saveSetting(key, '[]');
    }
    await db.saveSetting('community_watch', 'null');
    await _reloadTrackers();
    alerts = await db.alerts();
    unseenAlerts = 0;
  }

  Future<void> syncNow() async => _sync?.syncNow();

  /// Applique l'état du serveur : il fait foi pour la liste des traceurs.
  Future<void> _applyRemote(List<RemoteTracker> remote) async {
    await _refreshHerds();
    await _refreshTheft();
    // Un traceur adopté a des positions en attente : on relance tout de
    // suite un envoi plutôt que d'attendre le prochain tour.
    final adopted = await _adoptLocalTrackers();
    if (adopted.isNotEmpty) unawaited(_sync?.syncNow());
    final local = {for (final t in await db.trackers()) t.id: t};
    final thisPhoneId = (await db.settings())['this_phone'];
    for (final item in remote) {
      await db.upsertRemoteTracker(item.tracker);
      local.remove(item.tracker.id);
      final seen = item.deviceSeenAt;
      if (seen != null) deviceSeen[item.tracker.id] = seen;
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
        // La zone tracée hors compte suit le traceur sur le serveur.
        if (t.fence case final fence?) {
          try {
            await api.setGeofence(created.tracker.id, fence);
          } on ApiException catch (e) {
            debugPrint('Zone de ${t.name} non envoyée : ${e.message}');
          }
        }
      } on ApiException catch (e) {
        if (e.isOffline || e.isUnauthorized) rethrow;
        debugPrint('Traceur ${t.id} non adopté : ${e.message}');
      }
    }
    return adopted;
  }

  /// Range les alertes du serveur. Seules celles arrivées après la première
  /// lecture sont annoncées, et une seule à voix haute : un téléphone resté
  /// hors ligne ne doit pas réciter dix alertes d'affilée.
  Future<void> _applyAlerts(List<RemoteAlert> remote) async {
    final known = await db.serverAlertIds();
    final fresh = <TrackerAlert>[];
    for (final item in remote) {
      if (known.contains(item.id) || byId(item.trackerId) == null) continue;
      final (lat, lng) = (item.lat, item.lng);
      final alert = TrackerAlert(
        serverId: item.id,
        trackerId: item.trackerId,
        kind: item.kind,
        time: item.time,
        zoneName: item.zoneName,
        detail: item.detail,
        place: lat == null || lng == null
            ? 'lieu inconnu'
            : places.describe(lat, lng),
      );
      if (await db.insertAlert(alert)) fresh.add(alert);
    }
    final primed = _alertsPrimed;
    _alertsPrimed = true;
    if (fresh.isEmpty) return;
    alerts = await db.alerts();
    if (primed) {
      unseenAlerts += fresh.length;
      final newest = fresh.first;
      final tracker = byId(newest.trackerId);
      if (tracker != null) {
        unawaited(
          _voice.speak(
            alertPhrase(tracker, newest.kind, zone: newest.zoneName),
            language,
          ),
        );
      }
    }
    notifyListeners();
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
    if (tracker.isThisPhone) {
      await _recorder.stop();
      await _setTrackingWanted(false);
    }
    await db.deleteTracker(tracker.id);
    trackers = trackers.where((t) => t.id != tracker.id).toList();
    alerts = alerts.where((a) => a.trackerId != tracker.id).toList();
    lastFixes.remove(tracker.id);
    _outside.remove(tracker.id);
    await _refreshPending();
  }

  /// Avec un compte, la zone est gardée et surveillée par le serveur, même
  /// téléphone éteint. Lève [ApiException] avec un message montrable.
  Future<void> setFence(Tracker tracker, GeoFence? fence) async {
    final api = _apiFor(tracker);
    if (api != null) await api.setGeofence(tracker.id, fence);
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

  /// Heure de retour prévue, ou `null` pour l'annuler. Il faut un compte :
  /// c'est le serveur qui veille quand le téléphone est hors réseau.
  Future<void> setReturnBy(Tracker tracker, DateTime? returnBy) async {
    final api = _apiFor(tracker);
    if (api == null) {
      throw const ApiException(
        403,
        'Connectez-vous pour être prévenu d’un retour manqué.',
      );
    }
    await api.setReturn(tracker.id, returnBy?.toUtc());
    await db.saveReturnBy(tracker.id, returnBy?.toUtc());
    trackers = [
      for (final t in trackers)
        t.id == tracker.id ? t.copyWith(returnBy: () => returnBy?.toUtc()) : t,
    ];
    notifyListeners();
  }

  /// Le client d'API, si ce traceur est connu du serveur.
  ToppApi? _apiFor(Tracker tracker) =>
      isServerId(tracker.id) && !needsSignIn ? backend?.api : null;

  bool canShareLive(Tracker tracker) =>
      tracker.isOwner && _apiFor(tracker) != null;

  // -------------------------------------------------------------- zones

  /// Les zones dessinées vivent sur le serveur, qui les surveille même
  /// téléphone éteint : il faut un compte.
  bool hasZones(Tracker tracker) => _apiFor(tracker) != null;

  bool canEditZones(Tracker tracker) =>
      tracker.isOwner && _apiFor(tracker) != null;

  /// Lève [ApiException] avec un message montrable (forme refusée…).
  Future<Zone> saveZone(Tracker tracker, ZoneDraft draft, {Zone? replacing}) async {
    final api = _requireApi(tracker);
    final zone = replacing == null
        ? await api.createZone(tracker.id, draft)
        : await api.updateZone(replacing.id, draft);
    await _setZones(tracker.id, [
      for (final z in byId(tracker.id)?.zones ?? const <Zone>[])
        if (z.id != zone.id) z,
      zone,
    ]);
    return zone;
  }

  Future<void> deleteZone(Tracker tracker, Zone zone) async {
    await _requireApi(tracker).deleteZone(zone.id);
    await _setZones(tracker.id, [
      for (final z in byId(tracker.id)?.zones ?? const <Zone>[])
        if (z.id != zone.id) z,
    ]);
  }

  /// Surveillance de nuit, ou `null` pour l'arrêter. Lève [ApiException].
  Future<void> setNightWatch(Tracker tracker, NightWatch? watch) async {
    await _requireApi(tracker).setNightWatch(tracker.id, watch);
    await db.saveNightWatch(tracker.id, watch);
    trackers = [
      for (final t in trackers)
        t.id == tracker.id ? t.copyWith(nightWatch: () => watch) : t,
    ];
    notifyListeners();
  }

  /// Protection contre le vol ; tout à nul l'arrête. Lève [ApiException].
  Future<void> setTheftWatch(Tracker tracker, TheftWatch watch) async {
    await _requireApi(tracker).setTheftWatch(tracker.id, watch);
    final kept = watch.isEmpty ? null : watch;
    await db.saveTheftWatch(tracker.id, kept);
    trackers = [
      for (final t in trackers)
        t.id == tracker.id ? t.copyWith(theftWatch: () => kept) : t,
    ];
    notifyListeners();
  }

  // -------------------------------------------------------------- troupeaux

  Herd? herdById(String id) => herds.where((h) => h.id == id).firstOrNull;

  List<Tracker> collarsOf(Herd herd) => [
    for (final t in trackers)
      if (t.herdId == herd.id) t,
  ];

  /// Colliers que l'utilisateur peut ranger dans un troupeau : les siens.
  List<Tracker> get ownCollars => [
    for (final t in trackers)
      if (t.isOwner && isServerId(t.id)) t,
  ];

  ToppApi get _accountApi {
    final backend = this.backend;
    if (backend == null || needsSignIn) {
      throw const ApiException(403, 'Les troupeaux demandent d’être connecté.');
    }
    return backend.api;
  }

  bool get hasAccount => backend != null && !needsSignIn;

  Future<Herd> saveHerd(HerdDraft draft, {Herd? replacing}) async {
    final herd = replacing == null
        ? await _accountApi.createHerd(draft)
        : await _accountApi.updateHerd(replacing.id, draft);
    await _setHerds([
      for (final h in herds)
        if (h.id != herd.id) h,
      herd,
    ]);
    return herd;
  }

  Future<void> deleteHerd(Herd herd) async {
    await _accountApi.deleteHerd(herd.id);
    await _setHerds([
      for (final h in herds)
        if (h.id != herd.id) h,
    ]);
    await _setHerdOf({for (final id in herd.trackerIds) id: null});
  }

  Future<Herd> setHerdCollars(Herd herd, List<String> trackerIds) async {
    final updated = await _accountApi.setHerdCollars(herd.id, trackerIds);
    await _setHerds([
      for (final h in herds)
        if (h.id == herd.id)
          updated
        else
          Herd(
            id: h.id,
            name: h.name,
            species: h.species,
            headCount: h.headCount,
            isolationM: h.isolationM,
            isOwner: h.isOwner,
            trackerIds: [
              for (final id in h.trackerIds)
                if (!trackerIds.contains(id)) id,
            ],
            nextCareLabel: h.nextCareLabel,
            nextCareDue: h.nextCareDue,
          ),
    ]);
    await _setHerdOf({
      for (final id in herd.trackerIds) id: null,
      for (final id in trackerIds) id: herd.id,
    });
    unawaited(syncNow());
    return updated;
  }

  /// Applique à tout le troupeau les réglages d'un collier ; la
  /// synchronisation rapporte ensuite zones et réglages copiés.
  Future<int> copyHerdSettings(Herd herd, Tracker from) async {
    final updated = await _accountApi.copyHerdSettings(herd.id, from.id);
    await syncNow();
    return updated;
  }

  // ------------------------------------------------------------------ vol

  TheftReport? openReportFor(Tracker tracker) => theftReports
      .where((r) => r.trackerId == tracker.id && r.stolen)
      .firstOrNull;

  /// Déclare un vol ; lève [ApiException] (déjà déclaré, réseau…).
  Future<TheftReport> reportTheft(
    Tracker tracker, {
    required bool shareCommunity,
    DateTime? since,
    String? note,
  }) async {
    final report = await _requireApi(tracker).reportTheft(
      tracker.id,
      shareCommunity: shareCommunity,
      since: since,
      note: note,
    );
    await _setReports([report, ...theftReports.where((r) => r.id != report.id)]);
    _markStolen(tracker.id, stolen: true);
    return report;
  }

  Future<void> markFound(Tracker tracker, TheftReport report) async {
    final found = await _requireApi(tracker).markFound(report.id);
    await _setReports([
      for (final r in theftReports) r.id == found.id ? found : r,
    ]);
    _markStolen(tracker.id, stolen: false);
  }

  /// Lien de 30 jours vers le dossier PDF, à envoyer à la gendarmerie.
  Future<String> theftDocumentUrl(Tracker tracker, TheftReport report) =>
      _requireApi(tracker).theftDocumentUrl(report.id);

  /// S'inscrire, ou changer de rayon, autour d'un point (arrondi au km par
  /// le serveur).
  Future<void> setCommunityWatch(CommunityWatch watch) async {
    communityWatch = await _accountApi.setCommunityWatch(watch);
    await db.saveSetting('community_watch', jsonEncode(communityWatch!.toJson()));
    notifyListeners();
    unawaited(_refreshTheft());
  }

  Future<void> stopCommunityWatch() async {
    await _accountApi.stopCommunityWatch();
    communityWatch = null;
    communityAlerts = const [];
    await db.saveSetting('community_watch', 'null');
    await db.saveSetting('community_alerts', '[]');
    notifyListeners();
  }

  void _markStolen(String trackerId, {required bool stolen}) {
    trackers = [
      for (final t in trackers)
        t.id == trackerId ? t.copyWith(stolen: stolen) : t,
    ];
    notifyListeners();
  }

  Future<void> _refreshTheft() async {
    final backend = this.backend;
    if (backend == null || needsSignIn) return;
    try {
      await _setReports(await backend.api.theftReports());
      final watch = await backend.api.communityWatch();
      communityWatch = watch;
      await db.saveSetting(
        'community_watch',
        watch == null ? 'null' : jsonEncode(watch.toJson()),
      );
      final alerts = watch == null
          ? const <CommunityAlert>[]
          : await backend.api.communityAlerts();
      await _applyCommunityAlerts(alerts);
    } on ApiException catch (e) {
      debugPrint('Vols non relus : ${e.message}');
    }
  }

  /// Un vol signalé par un voisin est annoncé une fois, à voix haute.
  Future<void> _applyCommunityAlerts(List<CommunityAlert> alerts) async {
    final known = {for (final a in communityAlerts) a.id};
    final fresh = [
      for (final a in alerts)
        if (!known.contains(a.id) && a.stolen && !a.isOwn) a,
    ];
    final primed = _communityPrimed;
    _communityPrimed = true;
    communityAlerts = List.unmodifiable(alerts);
    await db.saveSetting(
      'community_alerts',
      jsonEncode([for (final a in alerts) a.toJson()]),
    );
    if (primed && fresh.isNotEmpty) {
      unseenAlerts += fresh.length;
      unawaited(
        _voice.speak(communityPhrase(fresh.first), language),
      );
    }
    notifyListeners();
  }

  Future<void> _setReports(List<TheftReport> reports) async {
    theftReports = List.unmodifiable(reports);
    await db.saveSetting(
      'theft_reports',
      jsonEncode([for (final r in reports) r.toJson()]),
    );
    notifyListeners();
  }

  static List<T> _decodeList<T>(String? source, T? Function(Object?) parse) {
    if (source == null) return const [];
    try {
      return [
        for (final item in jsonDecode(source) as List<dynamic>)
          if (parse(item) case final value?) value,
      ];
    } on Object {
      return const [];
    }
  }

  static T? _tryDecode<T>(String source, T? Function(Object?) parse) {
    try {
      return parse(jsonDecode(source));
    } on Object {
      return null;
    }
  }

  // ----------------------------------------------------------------- santé

  /// Alerte d'immobilité en journée, ou `null` pour l'arrêter.
  Future<void> setHealthWatch(Tracker tracker, int? stillMinutes) async {
    await _requireApi(tracker).setHealthWatch(tracker.id, stillMinutes);
    await db.saveStillMinutes(tracker.id, stillMinutes);
    trackers = [
      for (final t in trackers)
        t.id == tracker.id ? t.copyWith(stillMinutes: () => stillMinutes) : t,
    ];
    notifyListeners();
  }

  Future<List<CareEntry>> herdCare(Herd herd) => _accountApi.herdCare(herd.id);

  /// Note un soin ; le prochain rappel du troupeau est relu ensuite.
  Future<CareEntry> addCare(Herd herd, CareDraft draft) async {
    final entry = await _accountApi.addCare(herd.id, draft);
    await _refreshHerds();
    return entry;
  }

  Future<void> deleteCare(CareEntry entry) async {
    await _accountApi.deleteCare(entry.id);
    await _refreshHerds();
  }

  /// Rappels à traiter : en retard ou sous 14 jours.
  List<Herd> get herdsNeedingCare => [
    for (final h in herds)
      if (h.nextCareDue case final due?)
        if (careUrgency(due, DateTime.now()) != CareUrgency.later) h,
  ];

  Future<List<WaterPoint>> waterPoints(double lat, double lng, {int radiusKm = 30}) =>
      _accountApi.waterPoints(lat, lng, radiusKm: radiusKm);

  Future<void> addWaterPoint({
    required WaterKind kind,
    required String name,
    required double lat,
    required double lng,
    required bool shared,
  }) => _accountApi.addWaterPoint(
    kind: kind,
    name: name,
    lat: lat,
    lng: lng,
    shared: shared,
  );

  Future<void> setWaterStatus(WaterPoint point, WaterStatus status) =>
      _accountApi.setWaterStatus(point.id, status);

  Future<void> deleteWaterPoint(WaterPoint point) =>
      _accountApi.deleteWaterPoint(point.id);

  Future<void> _refreshHerds() async {
    final backend = this.backend;
    if (backend == null || needsSignIn) return;
    try {
      await _setHerds(await backend.api.herds());
    } on ApiException catch (e) {
      debugPrint('Troupeaux non relus : ${e.message}');
    }
  }

  Future<void> _setHerds(List<Herd> value) async {
    herds = List.unmodifiable(value);
    notifyListeners();
    await db.saveSetting(
      'herds',
      jsonEncode([for (final h in herds) h.toJson()]),
    );
  }

  Future<void> _setHerdOf(Map<String, String?> herdOf) async {
    trackers = [
      for (final t in trackers)
        if (herdOf.containsKey(t.id))
          t.copyWith(herdId: () => herdOf[t.id])
        else
          t,
    ];
    notifyListeners();
  }

  static List<Herd> _decodeHerds(String? source) {
    if (source == null) return const [];
    try {
      return [
        for (final item in jsonDecode(source) as List<dynamic>)
          ?Herd.fromJson(item),
      ];
    } on Object {
      return const [];
    }
  }

  Future<void> _setZones(String trackerId, List<Zone> zones) async {
    await db.saveZones(trackerId, zones);
    trackers = [
      for (final t in trackers)
        t.id == trackerId ? t.copyWith(zones: zones) : t,
    ];
    notifyListeners();
  }

  // ------------------------------------------------------- suivi en direct

  Future<ShareLink> createShareLink(Tracker tracker, Duration duration) =>
      _requireApi(tracker).createShareLink(tracker.id, duration);

  Future<List<ShareLink>> shareLinks(Tracker tracker) =>
      _requireApi(tracker).shareLinks(tracker.id);

  Future<void> revokeShareLink(Tracker tracker, ShareLink link) =>
      _requireApi(tracker).revokeShareLink(link.id);

  ToppApi _requireApi(Tracker tracker) =>
      _apiFor(tracker) ??
      (throw const ApiException(
        403,
        'Le suivi en direct demande d’être connecté.',
      ));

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

  /// En mode local seulement : avec un compte, le serveur surveille les
  /// zones et ses alertes arrivent par la synchronisation.
  Future<void> _checkFence(String trackerId, Fix fix) async {
    if (!isLocalOnly) return;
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

  /// Avec un compte, le SOS part au serveur et tous ceux qui suivent ce
  /// traceur le reçoivent. Sans réseau, il reste sur ce téléphone : le SMS
  /// au contact de confiance prend le relais. Vrai si le serveur l'a reçu.
  Future<bool> raiseSos(Tracker tracker) async {
    final api = _apiFor(tracker);
    if (api != null) {
      try {
        await api.sos(tracker.id);
        unawaited(syncNow());
        return true;
      } on ApiException catch (e) {
        debugPrint('SOS gardé sur le téléphone : ${e.message}');
      }
    }
    await _raise(tracker, AlertKind.sos, lastFixes[tracker.id]);
    return false;
  }

  void markAlertsSeen() {
    if (unseenAlerts == 0) return;
    unseenAlerts = 0;
    notifyListeners();
  }

  Future<void> speak(Phrase phrase) => _voice.speak(phrase, language);

  // ----------------------------------------------------- GPS de ce téléphone

  /// Démarre le suivi. Avec [askNotifications], demande d'abord l'accord
  /// de notifier : sans lui, la personne ne verrait pas qu'elle est suivie.
  Future<GpsProblem?> startRecording({bool askNotifications = true}) =>
      // Le retour d'une fenêtre d'autorisation relance aussi la reprise :
      // un seul démarrage à la fois.
      _starting ??= _start(
        askNotifications,
      ).whenComplete(() => _starting = null);

  Future<GpsProblem?> _start(bool askNotifications) async {
    final phone = thisPhone;
    if (phone == null || isRecording) return null;
    if (askNotifications && phoneStatus?.notificationsAllowed != true) {
      await system.requestNotifications();
    }
    final problem = await _recorder.start(
      onFix: (fix) => unawaited(record(phone.id, fix)),
      onStopped: () => unawaited(_onInterrupted()),
    );
    if (problem == null) {
      await _setTrackingWanted(true);
      await system.cancelTrackingStopped();
    }
    await refreshPhoneStatus();
    return problem;
  }

  /// Reprend le suivi si la personne ne l'avait pas arrêté. Renvoie vrai
  /// s'il vient de reprendre.
  Future<bool> resumeTrackingIfWanted() async {
    if (!trackingInterrupted) return false;
    final problem = await startRecording(askNotifications: false);
    return problem == null && isRecording;
  }

  Future<void> _onInterrupted() async {
    notifyListeners();
    if (!trackingWanted) return;
    await system.notifyTrackingStopped(
      'Topp ne suit plus ce téléphone',
      'Le suivi s’est arrêté. Touchez ici pour le reprendre.',
    );
  }

  Future<void> stopRecording() async {
    await _recorder.stop();
    await _setTrackingWanted(false);
    await system.cancelTrackingStopped();
    notifyListeners();
    unawaited(syncNow());
  }

  Future<void> _setTrackingWanted(bool wanted) async {
    if (trackingWanted == wanted) return;
    trackingWanted = wanted;
    await db.saveSetting('tracking_wanted', '$wanted');
    await system.setTrackingWanted(wanted);
  }

  Future<void> refreshPhoneStatus() async {
    phoneStatus = await system.status();
    notifyListeners();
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

  // ----------------------------------------------------------------- repères

  static const maxLandmarks = 50;

  /// Enregistre un lieu personnel (« champ de Modou », « quai de Soumbédioune »).
  Future<void> addLandmark(String name, double lat, double lng) async {
    final clean = name.trim();
    if (clean.isEmpty || !Fix.isValid(lat, lng)) return;
    final kept = landmarks.where((p) => p.name != clean).toList();
    if (kept.length >= maxLandmarks) kept.removeAt(0);
    _setLandmarks([...kept, Place(clean, lat, lng)]);
    notifyListeners();
    await _saveLandmarks();
  }

  Future<void> removeLandmark(Place place) async {
    _setLandmarks(landmarks.where((p) => p != place).toList());
    notifyListeners();
    await _saveLandmarks();
  }

  void _setLandmarks(List<Place> value) {
    landmarks = List.unmodifiable(value);
    _places = PlaceIndex([...landmarks, ..._basePlaces.places]);
  }

  Future<void> _saveLandmarks() => db.saveSetting(
    'landmarks',
    jsonEncode([
      for (final p in landmarks) {'name': p.name, 'lat': p.lat, 'lng': p.lng},
    ]),
  );

  static List<Place> _decodeLandmarks(String? source) {
    if (source == null) return const [];
    try {
      return PlaceIndex.fromJson(source).places;
    } on Object {
      // Réglage abîmé : on repart sans repères plutôt que de bloquer.
      return const [];
    }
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
    for (final subscription in _pushSubscriptions) {
      unawaited(subscription.cancel());
    }
    _pokeTimer?.cancel();
    backend?.live.stop();
    _sync?.dispose();
    unawaited(_recorder.stop());
    super.dispose();
  }
}
