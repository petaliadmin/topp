import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app.dart';
import 'data/app_database.dart';
import 'data/app_store.dart';
import 'domain/place.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final places = PlaceIndex.fromJson(
    await rootBundle.loadString('assets/places.json'),
  );
  final store = AppStore(db: await AppDatabase.open(), places: places);
  await store.load();
  runApp(ToppApp(store: store));
}
