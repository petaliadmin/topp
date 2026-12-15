import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../domain/protocol.dart';
import '../domain/tracker.dart';

/// Base locale : l'application fonctionne entièrement sans réseau.
class AppDatabase {
  AppDatabase._(this._db);

  final Database _db;

  static Future<AppDatabase> open({
    DatabaseFactory? factory,
    String? path,
  }) async {
    final databases = factory ?? databaseFactory;
    final file = path ?? p.join(await databases.getDatabasesPath(), 'topp.db');
    final db = await databases.openDatabase(
      file,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: _create,
      ),
    );
    return AppDatabase._(db);
  }

  static Future<void> _create(Database db, int version) async {
    await db.execute('''
      CREATE TABLE trackers(
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        protocol TEXT NOT NULL,
        identifier TEXT NOT NULL UNIQUE,
        is_this_phone INTEGER NOT NULL DEFAULT 0,
        fence_lat REAL, fence_lng REAL, fence_km REAL
      )''');
    // La clé (traceur, heure) rend chaque insertion idempotente.
    await db.execute('''
      CREATE TABLE fixes(
        tracker_id TEXT NOT NULL REFERENCES trackers(id) ON DELETE CASCADE,
        time INTEGER NOT NULL,
        lat REAL NOT NULL, lng REAL NOT NULL,
        speed REAL NOT NULL, heading REAL NOT NULL,
        accuracy REAL, battery INTEGER,
        synced INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY(tracker_id, time)
      ) WITHOUT ROWID''');
    await db.execute('CREATE INDEX fixes_pending ON fixes(synced, time)');
    await db.execute('''
      CREATE TABLE alerts(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        tracker_id TEXT NOT NULL REFERENCES trackers(id) ON DELETE CASCADE,
        kind TEXT NOT NULL, time INTEGER NOT NULL, place TEXT NOT NULL
      )''');
    await db.execute(
      'CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)',
    );
  }

  Future<void> close() => _db.close();

  // ---------------------------------------------------------------- traceurs

  Future<List<Tracker>> trackers() async {
    final rows = await _db.query('trackers', orderBy: 'rowid');
    return rows.map(_trackerFromRow).toList();
  }

  Future<void> insertTracker(Tracker t) => _db.insert('trackers', {
    'id': t.id,
    'name': t.name,
    'type': t.type.name,
    'protocol': t.protocol.name,
    'identifier': t.identifier,
    'is_this_phone': t.isThisPhone ? 1 : 0,
    ..._fenceToRow(t.fence),
  });

  Future<void> saveFence(String trackerId, GeoFence? fence) => _db.update(
    'trackers',
    _fenceToRow(fence),
    where: 'id = ?',
    whereArgs: [trackerId],
  );

  Future<void> deleteTracker(String id) =>
      _db.delete('trackers', where: 'id = ?', whereArgs: [id]);

  // --------------------------------------------------------------- positions

  /// Renvoie `false` si la position était déjà connue.
  Future<bool> insertFix(
    String trackerId,
    Fix fix, {
    bool synced = false,
  }) async {
    // rawUpdate renvoie le nombre de lignes réellement ajoutées.
    final changed = await _db.rawUpdate(
      'INSERT OR IGNORE INTO fixes'
      '(tracker_id, time, lat, lng, speed, heading, accuracy, battery, synced)'
      ' VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        trackerId,
        fix.time.millisecondsSinceEpoch,
        fix.lat,
        fix.lng,
        fix.speedKmh,
        fix.heading,
        fix.accuracyM,
        fix.battery,
        synced ? 1 : 0,
      ],
    );
    return changed != 0;
  }

  Future<Fix?> lastFix(String trackerId) async {
    final rows = await _db.query(
      'fixes',
      where: 'tracker_id = ?',
      whereArgs: [trackerId],
      orderBy: 'time DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : _fixFromRow(rows.first);
  }

  Future<List<Fix>> history(String trackerId, DateTime since) async {
    final rows = await _db.query(
      'fixes',
      where: 'tracker_id = ? AND time >= ?',
      whereArgs: [trackerId, since.millisecondsSinceEpoch],
      orderBy: 'time',
    );
    return rows.map(_fixFromRow).toList();
  }

  /// Positions en attente d'envoi, les plus anciennes d'abord.
  Future<List<Fix>> pendingFixes(String trackerId, {int limit = 100}) async {
    final rows = await _db.query(
      'fixes',
      where: 'synced = 0 AND tracker_id = ?',
      whereArgs: [trackerId],
      orderBy: 'time',
      limit: limit,
    );
    return rows.map(_fixFromRow).toList();
  }

  Future<int> pendingCount() async =>
      Sqflite.firstIntValue(
        await _db.rawQuery('SELECT COUNT(*) FROM fixes WHERE synced = 0'),
      ) ??
      0;

  Future<void> markSynced(String trackerId, DateTime time) => _db.update(
    'fixes',
    {'synced': 1},
    where: 'tracker_id = ? AND time = ?',
    whereArgs: [trackerId, time.millisecondsSinceEpoch],
  );

  /// Applique la durée de conservation choisie par l'utilisateur.
  Future<int> purgeBefore(DateTime limit) => _db.delete(
    'fixes',
    where: 'time < ?',
    whereArgs: [limit.millisecondsSinceEpoch],
  );

  // ----------------------------------------------------------------- alertes

  Future<void> insertAlert(TrackerAlert a) => _db.insert('alerts', {
    'tracker_id': a.trackerId,
    'kind': a.kind.name,
    'time': a.time.millisecondsSinceEpoch,
    'place': a.place,
  });

  Future<List<TrackerAlert>> alerts({int limit = 100}) async {
    final rows = await _db.query('alerts', orderBy: 'time DESC', limit: limit);
    return [
      for (final r in rows)
        TrackerAlert(
          trackerId: r['tracker_id']! as String,
          kind: AlertKind.values.byName(r['kind']! as String),
          time: _time(r['time']),
          place: r['place']! as String,
        ),
    ];
  }

  // ---------------------------------------------------------------- réglages

  Future<Map<String, String>> settings() async => {
    for (final r in await _db.query('settings'))
      r['key']! as String: r['value']! as String,
  };

  Future<void> saveSetting(String key, String value) => _db.insert(
    'settings',
    {'key': key, 'value': value},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  // ------------------------------------------------------------- conversions

  static DateTime _time(Object? millis) =>
      DateTime.fromMillisecondsSinceEpoch(millis! as int, isUtc: true);

  static Map<String, Object?> _fenceToRow(GeoFence? f) => {
    'fence_lat': f?.lat,
    'fence_lng': f?.lng,
    'fence_km': f?.radiusKm,
  };

  static Tracker _trackerFromRow(Map<String, Object?> r) {
    final km = r['fence_km'] as num?;
    return Tracker(
      id: r['id']! as String,
      name: r['name']! as String,
      type: TrackerType.values.byName(r['type']! as String),
      protocol: LinkProtocol.values.byName(r['protocol']! as String),
      identifier: r['identifier']! as String,
      isThisPhone: r['is_this_phone'] == 1,
      fence: km == null
          ? null
          : GeoFence(
              lat: (r['fence_lat']! as num).toDouble(),
              lng: (r['fence_lng']! as num).toDouble(),
              radiusKm: km.toDouble(),
            ),
    );
  }

  static Fix _fixFromRow(Map<String, Object?> r) => Fix(
    lat: (r['lat']! as num).toDouble(),
    lng: (r['lng']! as num).toDouble(),
    time: _time(r['time']),
    speedKmh: (r['speed']! as num).toDouble(),
    heading: (r['heading']! as num).toDouble(),
    accuracyM: (r['accuracy'] as num?)?.toDouble(),
    battery: r['battery'] as int?,
  );
}
