import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'core/config.dart';
import 'data/app_database.dart';
import 'data/app_store.dart';
import 'data/backend.dart';
import 'domain/place.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final places = PlaceIndex.fromJson(
    await rootBundle.loadString('assets/places.json'),
  );
  final config = AppConfig.fromEnvironment();
  final store = AppStore(
    db: await AppDatabase.open(),
    places: places,
    backend: config == null ? null : await Backend.supabase(config),
  );
  await store.load();
  runApp(ToppApp(store: store));
}
