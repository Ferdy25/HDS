import 'package:flutter/material.dart';

import 'app.dart';
import 'core/database/hds_database.dart';
import 'core/database/habit_store_persistence.dart';
import 'features/habits/data/habit_store.dart';

// Keep these alive for the lifetime of the application.
late final HdsDatabase hdsDatabase;
late final HabitStorePersistence habitStorePersistence;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  hdsDatabase = HdsDatabase();
  // Hydrate the store before any UI can read or mutate habit data.
  habitStorePersistence = await HabitStorePersistence.attach(
    db: hdsDatabase,
    store: habitStore,
  );

  runApp(const HDSApp());
}
