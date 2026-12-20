import 'dart:async';
import 'dart:math';

import '../domain/tracker.dart';
import 'api_client.dart';
import 'app_database.dart';

enum SyncState { localOnly, syncing, upToDate, offline, signedOut }

final _serverId = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

/// Vrai pour un traceur connu du serveur ; faux pour un traceur créé hors
/// compte, qui n'existe encore que sur ce téléphone.
bool isServerId(String id) => _serverId.hasMatch(id);

/// Envoie les positions de ce téléphone puis récupère l'état des traceurs.
///
/// Sans réseau, l'attente double à chaque échec pour ménager la batterie.
class SyncService {
  SyncService({
    required this.db,
    required this.api,
    required this.onRemote,
    required this.onGone,
    required this.onState,
    this.onAlerts,
  });

  final AppDatabase db;
  final ToppApi api;
  final Future<void> Function(List<RemoteTracker> trackers) onRemote;
  final Future<void> Function(String trackerId) onGone;
  final void Function(SyncState state) onState;

  /// Alertes calculées par le serveur, les plus récentes d'abord.
  final Future<void> Function(List<RemoteAlert> alerts)? onAlerts;

  /// Taille maximale d'un lot acceptée par l'API.
  static const batchSize = 500;
  static const _normalDelay = Duration(seconds: 30);
  static const _maxDelay = Duration(minutes: 10);

  Timer? _timer;
  int _failures = 0;
  bool _running = false;
  bool _again = false;
  bool _active = false;

  static Duration delayAfter(int failures) {
    final seconds = _normalDelay.inSeconds * pow(2, min(failures, 10));
    return Duration(seconds: min(seconds.toInt(), _maxDelay.inSeconds));
  }

  void start() {
    _active = true;
    _failures = 0;
    unawaited(syncNow());
  }

  void stop() {
    _active = false;
    _timer?.cancel();
  }

  Future<void> syncNow() async {
    if (!_active) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    _timer?.cancel();
    onState(SyncState.syncing);
    try {
      // Un envoi refusé ne doit pas empêcher de voir les autres traceurs.
      ApiException? pushFailure;
      final trackers = await db.trackers();
      for (final tracker in trackers) {
        if (!tracker.isThisPhone || !isServerId(tracker.id)) continue;
        try {
          await _push(tracker);
        } on ApiException catch (e) {
          if (e.isOffline || e.isUnauthorized) rethrow;
          pushFailure = e;
        }
      }
      await onRemote(await api.listTrackers());
      final onAlerts = this.onAlerts;
      if (onAlerts != null) await onAlerts(await api.alerts());
      if (pushFailure != null) throw pushFailure;
      _failures = 0;
      _report(SyncState.upToDate);
    } on ApiException catch (e) {
      _failures++;
      _report(e.isUnauthorized ? SyncState.signedOut : SyncState.offline);
    } on Exception {
      _failures++;
      _report(SyncState.offline);
    } finally {
      _running = false;
      if (_active) {
        final delay = _again ? Duration.zero : delayAfter(_failures);
        _again = false;
        _timer = Timer(delay, () => unawaited(syncNow()));
      }
    }
  }

  void _report(SyncState state) {
    if (_active) onState(state);
  }

  Future<void> _push(Tracker tracker) async {
    while (true) {
      final batch = await db.pendingFixes(tracker.id, limit: batchSize);
      if (batch.isEmpty) return;
      try {
        await api.sendPositions(tracker.id, batch);
      } on ApiException catch (e) {
        if (!e.isGone) rethrow;
        await onGone(tracker.id);
        return;
      }
      // Acceptées, déjà reçues ou refusées comme absurdes : aucune n'est
      // à renvoyer.
      await db.markSynced(tracker.id, batch.map((f) => f.time));
    }
  }

  void dispose() => stop();
}
