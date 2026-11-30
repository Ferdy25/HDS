import 'package:drift/drift.dart';

class Habits extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get category => text().nullable()();
  IntColumn get durationMinutes => integer()();
  TextColumn get habitType => text()(); // once | custom
  TextColumn get weekdaysJson => text().nullable()();
  DateTimeColumn get startDate => dateTime().nullable()();
  DateTimeColumn get endDate => dateTime().nullable()();
  DateTimeColumn get onceDate => dateTime().nullable()();
  TextColumn get status => text().withDefault(const Constant('active'))();
  DateTimeColumn get archivedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class HabitOccurrences extends Table {
  TextColumn get id => text()();
  TextColumn get habitId => text()();
  DateTimeColumn get occurrenceDate => dateTime()();
  TextColumn get status => text().withDefault(const Constant('scheduled'))();
  TextColumn get snapshotJson => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class HabitCompletions extends Table {
  TextColumn get id => text()();
  TextColumn get habitId => text()();
  TextColumn get occurrenceId => text().nullable()();
  DateTimeColumn get occurrenceDate => dateTime()();
  TextColumn get completionStatus => text()();
  DateTimeColumn get completedAt => dateTime().nullable()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class HabitScheduleOverrides extends Table {
  TextColumn get id => text()();
  TextColumn get habitId => text()();
  DateTimeColumn get occurrenceDate => dateTime()();
  TextColumn get overrideJson => text()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class HabitExceptions extends Table {
  TextColumn get id => text()();
  TextColumn get habitId => text()();
  DateTimeColumn get occurrenceDate => dateTime()();
  TextColumn get reason => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class HabitArchives extends Table {
  TextColumn get id => text()();
  TextColumn get habitId => text()();
  TextColumn get occurrenceId => text().nullable()();
  DateTimeColumn get occurrenceDate => dateTime().nullable()();
  TextColumn get archiveScope => text()(); // occurrence | series | legacy
  TextColumn get snapshotJson => text()();
  DateTimeColumn get archivedAt => dateTime()();
  DateTimeColumn get restoredAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class Journals extends Table {
  TextColumn get id => text()();
  DateTimeColumn get journalDate => dateTime()();
  TextColumn get content => text()();
  TextColumn get linkedHabitId => text().nullable()();
  TextColumn get linkedOccurrenceId => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class HabitEvents extends Table {
  TextColumn get id => text()();
  TextColumn get habitId => text()();
  TextColumn get eventType => text()();
  TextColumn get payloadJson => text().nullable()();
  DateTimeColumn get occurredAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// DB-2 Stage 1: serialized cache of HabitStore state for safe initial migration.
/// This is a transitional persistence bridge; typed tables remain available for later stages.
class HabitStoreSnapshots extends Table {
  TextColumn get id => text()();
  TextColumn get payloadJson => text()();
  DateTimeColumn get updatedAt => dateTime()();
  @override
  Set<Column> get primaryKey => {id};
}
