import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'data/app_database.dart';
import 'data/app_store.dart';
import 'data/demo_data.dart';
import 'domain/place.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final places = PlaceIndex.fromJson(
    await rootBundle.loadString('assets/places.json'),
  );
  final store = AppStore(db: await AppDatabase.open(), places: places);
  await store.load();
  // flutter run --dart-define=TOPP_DEMO=true : démarre avec des exemples,
  // rechargés à chaque lancement pour que leurs positions restent récentes.
  if (const bool.fromEnvironment('TOPP_DEMO')) {
    await clearDemoData(store);
    await loadDemoData(store);
  }
  runApp(ToppApp(store: store));
}
