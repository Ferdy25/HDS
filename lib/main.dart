import 'features/reminder/presentation/reminder_monitor.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/database/hds_database.dart';
import 'core/database/habit_store_persistence.dart';
import 'core/providers/database_providers.dart';
import 'features/habits/data/habit_store.dart';
import 'features/accountability/presentation/viewmodels/accountability_viewmodel.dart';
import 'features/accountability/presentation/widgets/accountability_monitor.dart';

late final HdsDatabase hdsDatabase;
late final HabitStorePersistence habitStorePersistence;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  hdsDatabase = HdsDatabase();

  habitStorePersistence = await HabitStorePersistence.attach(
    db: hdsDatabase,
    store: habitStore,
  );

  runApp(
    ProviderScope(
      overrides: [
        hdsDatabaseProvider.overrideWithValue(hdsDatabase),
        habitStorePersistenceProvider.overrideWithValue(habitStorePersistence),
      ],
      child: const ReminderMonitor(
        child: AccountabilityMonitor(child: HDSApp()),
      ),
    ),
  );
}
