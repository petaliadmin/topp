import 'dart:async';
import 'dart:math';

import '../domain/tracker.dart';
import 'app_database.dart';
import 'traccar_client.dart';

enum SyncState { notConfigured, upToDate, offline, badToken }

/// Envoie les positions gardées puis récupère celles des autres traceurs.
///
/// Sans réseau, l'attente double à chaque échec pour ménager la batterie.
class SyncService {
  SyncService({required this.db, required this.onFix, required this.onState});

  final AppDatabase db;
  final Future<void> Function(Tracker tracker, Fix fix) onFix;
  final void Function(SyncState state) onState;

  static const _normalDelay = Duration(seconds: 30);
  static const _maxDelay = Duration(minutes: 10);

  TraccarClient? _client;
  Timer? _timer;
  int _failures = 0;
  bool _running = false;
  bool _disposed = false;

  static Duration delayAfter(int failures) {
    final seconds = _normalDelay.inSeconds * pow(2, min(failures, 10));
    return Duration(seconds: min(seconds.toInt(), _maxDelay.inSeconds));
  }

  void configure(TraccarClient? client) {
    _client?.close();
    _client = client;
    _failures = 0;
    _timer?.cancel();
    if (client == null) {
      onState(SyncState.notConfigured);
    } else {
      unawaited(syncNow());
    }
  }

  Future<void> syncNow() async {
    final client = _client;
    if (client == null || _running || _disposed) return;
    _running = true;
    _timer?.cancel();
    try {
      final trackers = await db.trackers();
      // Traccar refuse les positions d'un appareil inconnu : on le déclare
      // avant d'envoyer quoi que ce soit.
      final remote = await client.latestFixes();
      for (final tracker in trackers) {
        if (!remote.containsKey(tracker.identifier)) {
          await client.registerDevice(tracker);
        }
        if (tracker.isThisPhone) {
          await _push(client, tracker);
        } else if (remote[tracker.identifier] case final fix?) {
          await onFix(tracker, fix);
        }
      }
      _failures = 0;
      _report(client, SyncState.upToDate);
    } on ServerException catch (e) {
      _failures++;
      _report(client, e.isAuthError ? SyncState.badToken : SyncState.offline);
    } on Exception {
      // Coupure, délai dépassé ou réponse illisible : on réessaiera.
      _failures++;
      _report(client, SyncState.offline);
    } finally {
      _running = false;
      if (!_disposed && _client != null) {
        final changed = !identical(client, _client);
        _timer = Timer(
          changed ? Duration.zero : delayAfter(_failures),
          () => unawaited(syncNow()),
        );
      }
    }
  }

  void _report(TraccarClient client, SyncState state) {
    if (!_disposed && identical(client, _client)) onState(state);
  }

  Future<void> _push(TraccarClient client, Tracker tracker) async {
    while (true) {
      final batch = await db.pendingFixes(tracker.id);
      if (batch.isEmpty) return;
      for (final fix in batch) {
        await client.sendFix(tracker.identifier, fix);
        await db.markSynced(tracker.id, fix.time);
      }
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _client?.close();
  }
}
