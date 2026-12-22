import 'dart:convert';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import '../../../core/database/habit_store_persistence.dart';
import '../../accountability/domain/accountability.dart';
import '../../accountability/presentation/viewmodels/accountability_viewmodel.dart';
import '../domain/habit_reminder_planner.dart';

final habitReminderServiceProvider = Provider<HabitReminderService>(
  (ref) {
    return HabitReminderService(
      persistence: ref.watch(habitStorePersistenceProvider),
      repository: ref.watch(accountabilityRepositoryProvider),
    );
  },
  dependencies: [
    habitStorePersistenceProvider,
    accountabilityRepositoryProvider,
  ],
);

class HabitReminderService {
  static const String channelId = 'hds_habit_reminders';
  static const String payloadPrefix = 'hds-reminder-v1:';

  final HabitStorePersistence persistence;
  final AccountabilityRepository repository;

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  final HabitReminderPlanner _planner = HabitReminderPlanner();

  Future<void>? _initialization;
  Future<void> _queue = Future<void>.value();
  bool _closed = false;

  HabitReminderService({required this.persistence, required this.repository});

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  Future<void> initialize() {
    return _initialization ??= _initialize();
  }

  Future<void> _initialize() async {
    if (!_isAndroid) return;

    tz.initializeTimeZones();

    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_habit_reminder'),
      ),
    );

    await _android?.createNotificationChannel(
      const AndroidNotificationChannel(
        channelId,
        'Habit Reminders',
        description: 'Notifications for scheduled habits',
        importance: Importance.high,
      ),
    );
  }

  Future<({bool notifications, bool exact})> readPermissionStatus() async {
    if (!_isAndroid) {
      return (notifications: false, exact: false);
    }
    await initialize();
    final android = _android;
    return (
      notifications: await android?.areNotificationsEnabled() == true,
      exact: await android?.canScheduleExactNotifications() == true,
    );
  }

  Future<String?> requestPermissions({bool exact = false}) async {
    if (!_isAndroid) return 'Reminders require Android.';

    await initialize();

    final android = _android;

    if (android == null) {
      return 'Notification service is unavailable.';
    }

    if (await android.areNotificationsEnabled() != true) {
      await android.requestNotificationsPermission();
    }

    if (await android.areNotificationsEnabled() != true) {
      return 'Allow notifications in Android Settings.';
    }

    if (exact && await android.canScheduleExactNotifications() != true) {
      await android.requestExactAlarmsPermission();
    }

    await sync();

    if (await android.canScheduleExactNotifications() != true) {
      return 'Reminders enabled. Android may delay delivery.';
    }

    return null;
  }

  bool isEnabled(Map<String, dynamic> habit) {
    return persistence.store.reminderEnabledFor(habit);
  }

  Future<void> setEnabled({
    required String occurrenceId,
    required DateTime date,
    required bool enabled,
  }) async {
    final success = persistence.store.setHabitReminderEnabled(
      occurrenceId,
      date,
      enabled,
    );

    if (!success) {
      throw StateError('Habit is no longer available.');
    }

    await persistence.flush();
    await sync();
  }

  Future<void> sync() {
    if (_closed) return Future<void>.value();
    _queue = _queue
        .catchError((Object error, StackTrace stack) {
          debugPrint('Previous reminder sync failed: $error');
        })
        .then((_) => _sync());

    return _queue;
  }

  Future<void> shutdown() async {
    _closed = true;
    try {
      await _queue;
    } finally {
      await cancelDeviceNotifications();
    }
  }

  static Future<void> cancelDeviceNotifications() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_habit_reminder'),
      ),
    );
    final pending = await plugin.pendingNotificationRequests();
    for (final item in pending) {
      if (item.payload?.startsWith(payloadPrefix) == true) {
        await plugin.cancel(id: item.id);
      }
    }
  }

  Future<void> _sync() async {
    if (!_isAndroid || _closed) return;

    await initialize();

    final android = _android;
    if (android == null) return;

    final zone = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(zone.identifier));

    final pending = await _plugin.pendingNotificationRequests();

    final ownPending = pending
        .where((item) => item.payload?.startsWith(payloadPrefix) == true)
        .toList();

    final enabled = await android.areNotificationsEnabled() == true;

    if (!enabled) {
      for (final item in ownPending) {
        await _plugin.cancel(id: item.id);
      }

      return;
    }

    final exact = await android.canScheduleExactNotifications() == true;

    final mode = exact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;

    final statuses = await repository.watchStatuses().first;

    final plans = _planner.build(
      store: persistence.store,
      statuses: statuses,
      now: DateTime.now(),
    );

    String payloadFor(HabitReminderPlan plan) {
      return '$payloadPrefix${jsonEncode([plan.occurrenceId, plan.title, plan.scheduledAt.millisecondsSinceEpoch, zone.identifier, mode.name, 2])}';
    }

    final desired = {for (final plan in plans) payloadFor(plan): plan};

    final retained = <String>{};

    // Cancel obsolete and duplicate pending reminders.
    for (final item in ownPending) {
      final payload = item.payload;

      if (payload != null &&
          desired.containsKey(payload) &&
          retained.add(payload)) {
        continue;
      }

      await _plugin.cancel(id: item.id);
    }

    final occupiedIds = pending.map((item) => item.id).toSet();

    // Reserve a separate ID range for habit notifications.
    var nextId = 100000000;

    for (final entry in desired.entries) {
      if (retained.contains(entry.key)) continue;

      final plan = entry.value;

      if (!plan.scheduledAt.isAfter(DateTime.now())) {
        continue;
      }

      while (occupiedIds.contains(nextId)) {
        nextId++;
      }

      final notificationId = nextId++;
      occupiedIds.add(notificationId);

      await _plugin.zonedSchedule(
        id: notificationId,
        title: plan.title,
        body: 'It’s time to begin. Open HDS and start your first minute.',
        scheduledDate: tz.TZDateTime.from(plan.scheduledAt, tz.local),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            channelId,
            'Habit Reminders',
            channelDescription: 'Notifications for scheduled habits',
            importance: Importance.high,
            priority: Priority.high,
            visibility: NotificationVisibility.private,
            icon: 'ic_habit_reminder',
            color: Color(0xffff8a14),
            category: AndroidNotificationCategory.reminder,
            styleInformation: BigTextStyleInformation(
              'It’s time to begin. Open HDS and start your first minute.',
              summaryText: 'Habit reminder',
            ),
          ),
        ),
        androidScheduleMode: mode,
        payload: entry.key,
      );
    }
  }
}
