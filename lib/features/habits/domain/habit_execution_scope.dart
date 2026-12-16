/// Persisted per-habit scope. Missing or unknown scope is always device-only.
/// This is policy metadata, not a native permission or a running session.
abstract final class HabitExecutionScope {
  static const device = 'device';
  static const all = 'all';
  static const keys = <String, String>{
    'reminderEnabled': 'reminderScope',
    'focusEnabled': 'focusScope',
    'appLockEnabled': 'appLockScope',
    'antiInterventionEnabled': 'antiInterventionScope',
  };

  static String read(Map<String, dynamic> values, String feature) =>
      values[keys[feature]] == all ? all : device;

  static Map<String, dynamic> scopes(Map<String, dynamic> values) => {
    for (final feature in keys.keys) keys[feature]!: read(values, feature),
  };

  /// A workspace snapshot retains all local preferences. Only explicitly
  /// account-wide configuration may enter the future network outbox.
  /// Missing fields in a shared record are not a command to enable a feature.
  /// A future pull reducer must preserve local preferences and handle removal
  /// of account-wide policy separately from native execution.
  static Map<String, dynamic> sharedFields(Map<String, dynamic> record) {
    final result = Map<String, dynamic>.from(record);
    for (final entry in keys.entries) {
      result.remove(entry.value);
      result.remove(entry.key);
      final value = record[entry.key];
      if (read(record, entry.key) == all && value is bool) {
        result[entry.value] = all;
        result[entry.key] = value;
      }
    }
    return result;
  }
}
