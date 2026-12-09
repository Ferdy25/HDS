import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/hds_database.dart';

void main() {
  late HdsDatabase db;

  setUp(() {
    db = HdsDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'DB-1 initializes, creates tables, and supports insert/read/delete',
    () async {
      // Opening the database triggers its schema creation.
      await db.select(db.habits).get();

      const testId = 'db1-verification-habit';
      final now = DateTime(2026, 1, 1);

      await db
          .into(db.habits)
          .insert(
            HabitsCompanion.insert(
              id: testId,
              title: 'DB-1 verification test',
              durationMinutes: 15,
              habitType: 'once',
              createdAt: now,
              updatedAt: now,
            ),
          );

      final result = await (db.select(
        db.habits,
      )..where((habit) => habit.id.equals(testId))).get();

      expect(result, hasLength(1));
      expect(result.first.title, 'DB-1 verification test');

      await (db.delete(
        db.habits,
      )..where((habit) => habit.id.equals(testId))).go();

      final afterDelete = await (db.select(
        db.habits,
      )..where((habit) => habit.id.equals(testId))).get();
      expect(afterDelete, isEmpty);
    },
  );
}
