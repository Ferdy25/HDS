import 'habit_execution_scope.dart';

/// Product policy. Raw legacy flags may remain in sync records; all readers
/// use these effective values, so applying a remote record never echoes it.
abstract final class HabitExecutionPolicy {
  static Map<String, dynamic> effective(
    Map<String, dynamic> source,
    String priority,
  ) {
    final high = priority == 'High';
    return {
      'reminderEnabled': high || source['reminderEnabled'] != false,
      'focusEnabled': true,
      'appLockEnabled': high || source['appLockEnabled'] == true,
      'antiInterventionEnabled': true,
      ...HabitExecutionScope.scopes(source),
    };
  }
}
