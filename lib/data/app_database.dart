import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../domain/protocol.dart';
import '../domain/tracker.dart';
import '../domain/zone.dart';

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
        version: 9,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: _create,
        onUpgrade: _upgrade,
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
        is_owner INTEGER NOT NULL DEFAULT 1,
        fence_lat REAL, fence_lng REAL, fence_km REAL,
        return_by INTEGER, zones_json TEXT, night_json TEXT, theft_json TEXT,
        herd_id TEXT, stolen INTEGER NOT NULL DEFAULT 0, still_minutes INTEGER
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
        kind TEXT NOT NULL, time INTEGER NOT NULL, place TEXT NOT NULL,
        server_id INTEGER, zone_name TEXT, detail TEXT
      )''');
    await _alertIndex(db);
    await db.execute(
      'CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)',
    );
  }

  /// Une alerte du serveur n'est gardée qu'une fois.
  static Future<void> _alertIndex(Database db) => db.execute(
    'CREATE UNIQUE INDEX alerts_server_id ON alerts(server_id)'
    ' WHERE server_id IS NOT NULL',
  );

  static Future<void> _upgrade(Database db, int from, int to) async {
    if (from < 2) {
      await db.execute(
        'ALTER TABLE trackers ADD COLUMN is_owner INTEGER NOT NULL DEFAULT 1',
      );
    }
    if (from < 3) {
      await db.execute('ALTER TABLE trackers ADD COLUMN return_by INTEGER');
      await db.execute('ALTER TABLE alerts ADD COLUMN server_id INTEGER');
      await _alertIndex(db);
    }
    if (from < 4) {
      await db.execute('ALTER TABLE trackers ADD COLUMN zones_json TEXT');
      await db.execute('ALTER TABLE alerts ADD COLUMN zone_name TEXT');
    }
    if (from < 5) {
      await db.execute('ALTER TABLE trackers ADD COLUMN night_json TEXT');
    }
    if (from < 6) {
      await db.execute('ALTER TABLE trackers ADD COLUMN theft_json TEXT');
      await db.execute('ALTER TABLE alerts ADD COLUMN detail TEXT');
    }
    if (from < 7) {
      await db.execute('ALTER TABLE trackers ADD COLUMN herd_id TEXT');
    }
    if (from < 8) {
      await db.execute(
        'ALTER TABLE trackers ADD COLUMN stolen INTEGER NOT NULL DEFAULT 0',
      );
    }
    if (from < 9) {
      await db.execute('ALTER TABLE trackers ADD COLUMN still_minutes INTEGER');
    }
  }

  Future<void> close() => _db.close();

  // ---------------------------------------------------------------- traceurs

  Future<List<Tracker>> trackers() async {
    final rows = await _db.query('trackers', orderBy: 'rowid');
    return rows.map(_trackerFromRow).toList();
  }

  Future<void> insertTracker(Tracker t) => _db.insert('trackers', _toRow(t));

  /// Met à jour un traceur reçu du serveur, qui fait foi pour sa zone et
  /// son heure de retour, sans toucher au fait que ce soit ce téléphone.
  Future<void> upsertRemoteTracker(Tracker t) => _db.rawInsert(
    'INSERT INTO trackers(id, name, type, protocol, identifier, is_owner,'
    ' fence_lat, fence_lng, fence_km, return_by, zones_json, night_json,'
    ' theft_json, herd_id, stolen, still_minutes)'
    ' VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)'
    ' ON CONFLICT(id) DO UPDATE SET name = excluded.name,'
    ' type = excluded.type, protocol = excluded.protocol,'
    ' identifier = excluded.identifier, is_owner = excluded.is_owner,'
    ' fence_lat = excluded.fence_lat, fence_lng = excluded.fence_lng,'
    ' fence_km = excluded.fence_km, return_by = excluded.return_by,'
    ' zones_json = excluded.zones_json, night_json = excluded.night_json,'
    ' theft_json = excluded.theft_json, herd_id = excluded.herd_id,'
    ' stolen = excluded.stolen, still_minutes = excluded.still_minutes',
    [
      t.id,
      t.name,
      t.type.name,
      t.protocol.name,
      t.identifier,
      if (t.isOwner) 1 else 0,
      t.fence?.lat,
      t.fence?.lng,
      t.fence?.radiusKm,
      t.returnBy?.millisecondsSinceEpoch,
      _zonesToJson(t.zones),
      _nightToJson(t.nightWatch),
      _theftToJson(t.theftWatch),
      t.herdId,
      if (t.stolen) 1 else 0,
      t.stillMinutes,
    ],
  );

  Future<void> saveStillMinutes(String trackerId, int? minutes) => _db.update(
    'trackers',
    {'still_minutes': minutes},
    where: 'id = ?',
    whereArgs: [trackerId],
  );

  Future<void> saveTheftWatch(String trackerId, TheftWatch? watch) =>
      _db.update(
        'trackers',
        {'theft_json': _theftToJson(watch)},
        where: 'id = ?',
        whereArgs: [trackerId],
      );

  static String? _theftToJson(TheftWatch? watch) =>
      watch == null || watch.isEmpty ? null : jsonEncode(watch.toJson());

  static TheftWatch? _theftFromJson(Object? source) {
    if (source is! String) return null;
    try {
      return TheftWatch.fromJson(jsonDecode(source));
    } on FormatException {
      return null;
    }
  }

  Future<void> saveNightWatch(String trackerId, NightWatch? watch) =>
      _db.update(
        'trackers',
        {'night_json': _nightToJson(watch)},
        where: 'id = ?',
        whereArgs: [trackerId],
      );

  static String? _nightToJson(NightWatch? watch) =>
      watch == null ? null : jsonEncode(watch.toJson());

  static NightWatch? _nightFromJson(Object? source) {
    if (source is! String) return null;
    try {
      return NightWatch.fromJson(jsonDecode(source));
    } on FormatException {
      return null;
    }
  }

  Future<void> saveZones(String trackerId, List<Zone> zones) => _db.update(
    'trackers',
    {'zones_json': _zonesToJson(zones)},
    where: 'id = ?',
    whereArgs: [trackerId],
  );

  static String? _zonesToJson(List<Zone> zones) => zones.isEmpty
      ? null
      : jsonEncode([for (final z in zones) z.toJson()]);

  static List<Zone> _zonesFromJson(Object? source) {
    if (source is! String) return const [];
    try {
      return [
        for (final item in jsonDecode(source) as List<dynamic>)
          ?Zone.fromJson(item),
      ];
    } on FormatException {
      return const [];
    }
  }

  Future<void> saveReturnBy(String trackerId, DateTime? value) => _db.update(
    'trackers',
    {'return_by': value?.millisecondsSinceEpoch},
    where: 'id = ?',
    whereArgs: [trackerId],
  );

  /// Remplace l'identifiant local d'un traceur par celui donné par le
  /// serveur, en gardant ses positions et ses alertes.
  Future<void> replaceTrackerId(String oldId, Tracker updated) =>
      _db.transaction((txn) async {
        // L'identifiant d'appareil est unique : on libère l'ancien d'abord.
        await txn.update(
          'trackers',
          {'identifier': '$oldId#ancien'},
          where: 'id = ?',
          whereArgs: [oldId],
        );
        await txn.insert('trackers', _toRow(updated));
        for (final table in ['fixes', 'alerts']) {
          await txn.update(
            table,
            {'tracker_id': updated.id},
            where: 'tracker_id = ?',
            whereArgs: [oldId],
          );
        }
        await txn.delete('trackers', where: 'id = ?', whereArgs: [oldId]);
      });

  /// Efface tout ce qui appartient au compte, à la déconnexion.
  Future<void> clearAccountData() => _db.transaction((txn) async {
    await txn.delete('trackers');
    await txn.delete('settings', where: 'key = ?', whereArgs: ['this_phone']);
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

  Future<void> markSynced(String trackerId, Iterable<DateTime> times) async {
    final batch = _db.batch();
    for (final time in times) {
      batch.update(
        'fixes',
        {'synced': 1},
        where: 'tracker_id = ? AND time = ?',
        whereArgs: [trackerId, time.millisecondsSinceEpoch],
      );
    }
    await batch.commit(noResult: true);
  }

  /// Applique la durée de conservation choisie par l'utilisateur.
  Future<int> purgeBefore(DateTime limit) => _db.delete(
    'fixes',
    where: 'time < ?',
    whereArgs: [limit.millisecondsSinceEpoch],
  );

  // ----------------------------------------------------------------- alertes

  /// Faux si l'alerte du serveur était déjà connue.
  Future<bool> insertAlert(TrackerAlert a) async {
    final id = await _db.insert('alerts', {
      'tracker_id': a.trackerId,
      'kind': a.kind.name,
      'time': a.time.millisecondsSinceEpoch,
      'place': a.place,
      'server_id': a.serverId,
      'zone_name': a.zoneName,
      'detail': a.detail,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    return id > 0;
  }

  Future<Set<int>> serverAlertIds() async => {
    for (final r in await _db.query(
      'alerts',
      columns: ['server_id'],
      where: 'server_id IS NOT NULL',
    ))
      r['server_id']! as int,
  };

  Future<List<TrackerAlert>> alerts({int limit = 100}) async {
    final rows = await _db.query('alerts', orderBy: 'time DESC', limit: limit);
    return [
      for (final r in rows)
        TrackerAlert(
          trackerId: r['tracker_id']! as String,
          kind: AlertKind.values.byName(r['kind']! as String),
          time: _time(r['time']),
          place: r['place']! as String,
          serverId: r['server_id'] as int?,
          zoneName: r['zone_name'] as String?,
          detail: r['detail'] as String?,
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

  static Map<String, Object?> _toRow(Tracker t) => {
    'id': t.id,
    'name': t.name,
    'type': t.type.name,
    'protocol': t.protocol.name,
    'identifier': t.identifier,
    'is_this_phone': t.isThisPhone ? 1 : 0,
    'is_owner': t.isOwner ? 1 : 0,
    ..._fenceToRow(t.fence),
    'return_by': t.returnBy?.millisecondsSinceEpoch,
    'zones_json': _zonesToJson(t.zones),
    'night_json': _nightToJson(t.nightWatch),
    'theft_json': _theftToJson(t.theftWatch),
    'herd_id': t.herdId,
    'stolen': t.stolen ? 1 : 0,
    'still_minutes': t.stillMinutes,
  };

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
      isOwner: r['is_owner'] != 0,
      returnBy: r['return_by'] == null ? null : _time(r['return_by']),
      zones: _zonesFromJson(r['zones_json']),
      nightWatch: _nightFromJson(r['night_json']),
      theftWatch: _theftFromJson(r['theft_json']),
      herdId: r['herd_id'] as String?,
      stolen: r['stolen'] == 1,
      stillMinutes: r['still_minutes'] as int?,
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
