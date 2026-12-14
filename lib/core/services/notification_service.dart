import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../database/app_database.dart';
import 'notification_backend.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._();
  factory NotificationService() => _instance;

  NotificationService._({
    NotificationBackend? backend,
    DateTime Function()? clock,
  })  : _backend = backend ?? FlutterNotificationBackend(),
        _clock = clock ?? DateTime.now;

  /// Test seam: inject a fake backend and clock so unit tests never touch the
  /// notifications platform channel.
  @visibleForTesting
  NotificationService.withBackend(
    NotificationBackend backend, {
    DateTime Function()? clock,
  })  : _backend = backend,
        _clock = clock ?? DateTime.now;

  final NotificationBackend _backend;
  final DateTime Function() _clock;

  bool _initialized = false;

  /// Offset used by the WorkManager guardian for its immediate `.show()`
  /// notifications. Kept in sync with `reminder_guardian.dart`.
  static const int guardianIdOffset = 10000;

  /// Recurring notifications use `deadline.id * recurringIdStride + index`.
  static const int recurringIdStride = 100;

  /// The smallest recurring range we always clear, which covers the daily
  /// (0-13) and 4-week day-of-week (0-37) schedules.
  static const int minimumRecurringSlots = 100;

  Future<void> init() async {
    if (_initialized) return;
    await _backend.initialize();
    _initialized = true;
  }

  /// Request notification permission on Android 13+.
  /// Returns true if permission is granted (or not needed on older OS).
  Future<bool> requestPermission() => _backend.requestPermission();

  /// Check if exact alarm scheduling is allowed (Android 12+).
  Future<bool> canScheduleExactAlarms() => _backend.canScheduleExactAlarms();

  /// Open system settings to request SCHEDULE_EXACT_ALARM permission.
  Future<void> requestExactAlarmPermission() =>
      _backend.requestExactAlarmPermission();

  /// Pure function to determine schedule mode based on switch state and permission.
  static AndroidScheduleMode determineScheduleMode({
    required bool exactRemindersEnabled,
    required bool canScheduleExact,
  }) {
    if (exactRemindersEnabled && canScheduleExact) {
      return AndroidScheduleMode.exactAllowWhileIdle;
    }
    return AndroidScheduleMode.inexactAllowWhileIdle;
  }

  /// Check whether exact reminders are enabled in settings.
  Future<bool> isExactRemindersEnabled() => _backend.isExactRemindersEnabled();

  /// Resolve the appropriate [AndroidScheduleMode] based on exact reminders switch
  /// and exact alarm permission.
  /// Returns [exactAllowWhileIdle] only if the switch is ON and permission is granted,
  /// otherwise [inexactAllowWhileIdle].
  Future<AndroidScheduleMode> _resolveScheduleMode() async {
    try {
      final exactEnabled = await isExactRemindersEnabled();
      final canExact = await _backend.canScheduleExactNotifications();

      final mode = determineScheduleMode(
        exactRemindersEnabled: exactEnabled,
        canScheduleExact: canExact,
      );

      if (mode == AndroidScheduleMode.exactAllowWhileIdle) {
        debugPrint('[NotificationService] Using exactAllowWhileIdle (switch ON & permission GRANTED)');
      } else {
        debugPrint('[NotificationService] Using inexactAllowWhileIdle (switch: $exactEnabled, permission: $canExact)');
      }
      return mode;
    } catch (e) {
      debugPrint('[NotificationService] _resolveScheduleMode error: $e');
      return AndroidScheduleMode.inexactAllowWhileIdle;
    }
  }

  /// Public accessor for resolving the schedule mode.
  Future<AndroidScheduleMode> resolveScheduleMode() => _resolveScheduleMode();

  /// Strips the time component from [value].
  static DateTime dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  /// Whether [target]'s calendar day is on or before [dueDate]'s calendar day.
  ///
  /// Reminders are allowed on the due date itself but never after it.
  static bool isOnOrBeforeDueDate(DateTime target, DateTime dueDate) =>
      !dateOnly(target).isAfter(dateOnly(dueDate));

  /// Number of days from [now]'s date to the next occurrence of
  /// [targetWeekday] at [hour]:[minute].
  ///
  /// Returns `0` when the target is today and the time has not passed yet, so a
  /// same-day reminder is not pushed a week out. If the time has already
  /// passed, the next occurrence is a week later.
  static int daysUntilWeekday({
    required int targetWeekday,
    required int hour,
    required int minute,
    required DateTime now,
    int weekOffset = 0,
  }) {
    var days = targetWeekday - now.weekday;
    if (days < 0) days += 7;
    if (days == 0) {
      final nowMinutes = now.hour * 60 + now.minute;
      final targetMinutes = hour * 60 + minute;
      if (nowMinutes >= targetMinutes) {
        days = 7; // today's time has already passed
      }
    }
    return days + weekOffset * 7;
  }

  /// How many recurring slots (`deadline.id * 100 + index`) may exist for
  /// [deadline].
  ///
  /// Repeat-until-due schedules one alarm per day, so their index can exceed
  /// +99. The upper bound is measured from [Deadline.createdAt] to the due date
  /// so every index ever scheduled is covered even when the deadline is
  /// cancelled long after it was created. Non-repeating schedules always fit
  /// inside [minimumRecurringSlots].
  static int recurringSlotCount(Deadline deadline) {
    if (!deadline.repeatUntilDue) return minimumRecurringSlots;
    final days = dateOnly(deadline.dueDate)
        .difference(dateOnly(deadline.createdAt))
        .inDays;
    final needed = days + 2;
    return needed < minimumRecurringSlots ? minimumRecurringSlots : needed;
  }

  /// Every notification id that can belong to [deadline]:
  /// the one-time id, the recurring `id * 100 + index` range and the guardian id.
  static List<int> notificationIdsFor(Deadline deadline) {
    final ids = <int>{
      deadline.id,
      deadline.id + guardianIdOffset,
    };
    final slots = recurringSlotCount(deadline);
    for (var i = 0; i < slots; i++) {
      ids.add(deadline.id * recurringIdStride + i);
    }
    return ids.toList(growable: false);
  }

  /// Central cancellation: clears the one-time notification (`deadline.id`),
  /// the whole recurring `id * 100` range (including repeat-until-due indexes
  /// beyond +99) and the guardian notification (`deadline.id + 10000`).
  Future<void> cancelAllForDeadline(Deadline deadline) async {
    final ids = notificationIdsFor(deadline);
    for (final id in ids) {
      await _backend.cancel(id);
    }
  }

  /// Cancel reminders when the deadline is done, otherwise (re)schedule them.
  ///
  /// This is the single entry point for mark-done and un-mark-done paths.
  Future<void> syncDeadlineDoneState(
    Deadline deadline, {
    required bool isDone,
  }) async {
    if (isDone) {
      await cancelAllForDeadline(deadline);
    } else {
      await scheduleDeadlineReminder(deadline.copyWith(isDone: false));
    }
  }

  Future<void> _scheduleSafely({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledAt,
    required AndroidScheduleMode scheduleMode,
  }) async {
    try {
      await _backend.schedule(
        id: id,
        title: title,
        body: body,
        scheduledAt: scheduledAt,
        scheduleMode: scheduleMode,
      );
      debugPrint(
          '[NotificationService] Scheduled notification $id at $scheduledAt');
    } catch (e, stack) {
      debugPrint(
          '[NotificationService] Failed to schedule notification $id: $e\n$stack');
    }
  }

  /// Schedule a reminder for the given deadline.
  /// Returns true if successfully scheduled, false if permission was denied.
  Future<bool> scheduleDeadlineReminder(Deadline deadline) async {
    await init();

    // Request notification permission (Android 13+). If denied, don't schedule.
    final granted = await requestPermission();
    if (!granted) {
      debugPrint('[NotificationService] Permission denied — not scheduling');
      return false;
    }

    // Ensure exact alarm permission only if exact reminders switch is enabled
    final exactEnabled = await isExactRemindersEnabled();
    if (exactEnabled) {
      final canExact = await canScheduleExactAlarms();
      if (!canExact && Platform.isAndroid) {
        debugPrint('[NotificationService] Exact alarm not allowed — requesting...');
        await requestExactAlarmPermission();
      }
    }

    // Resolve schedule mode based on switch state and permission
    final scheduleMode = await _resolveScheduleMode();
    final now = _clock();

    // Cancel every existing notification for this deadline before rescheduling.
    await cancelAllForDeadline(deadline);

    // Don't schedule if due date is already past (expired)
    if (deadline.dueDate.isBefore(now)) {
      debugPrint('[NotificationService] Deadline ${deadline.id} is past due — skipping');
      return true;
    }

    // One-time reminder (legacy reminderDate field)
    if (deadline.reminderDate != null) {
      await _scheduleSafely(
        id: deadline.id,
        title: deadline.title,
        body: 'Due: ${deadline.type}',
        scheduledAt: deadline.reminderDate!,
        scheduleMode: scheduleMode,
      );
      return true;
    }

    // Recurring reminder: reminderTime + reminderDays
    if (deadline.reminderTime == null) {
      debugPrint('[NotificationService] No reminderTime set for deadline ${deadline.id} — skipping');
      return true;
    }

    final timeParts = deadline.reminderTime!.split(':');
    final hour = int.tryParse(timeParts[0]);
    final minute = timeParts.length > 1 ? int.tryParse(timeParts[1]) : null;
    if (hour == null || minute == null) {
      debugPrint('[NotificationService] Invalid reminderTime "${deadline.reminderTime}" for deadline ${deadline.id} — skipping');
      return true;
    }

    // ── Schedule one-shot exact alarms ──
    // Uses exactAllowWhileIdle instead of alarmClock mode because:
    //   - alarmClock (AlarmManager.setAlarmClock()) doesn't trigger the plugin's
    //     broadcast receiver on some Samsung One UI devices — notification never shows.
    //   - exactAllowWhileIdle (setExactAndAllowWhileIdle()) works reliably across
    //     all Samsung/Android versions.
    //   - Requires USE_EXACT_ALARM or SCHEDULE_EXACT_ALARM permission (both declared).
    //
    // TZDateTime timezone note:
    //   On some Samsung devices tz.local resolves to UTC instead of the correct
    //   timezone. So we build target times using DateTime.now() (device-local IST)
    //   and only convert to UTC inside the backend for zonedSchedule.

    if (deadline.repeatUntilDue) {
      // Schedule one alarm per day from now until the due date (inclusive).
      var targetLocal = DateTime(now.year, now.month, now.day, hour, minute);
      if (!targetLocal.isAfter(now)) {
        targetLocal = targetLocal.add(const Duration(days: 1));
      }

      int dayIndex = 0;
      while (isOnOrBeforeDueDate(targetLocal, deadline.dueDate)) {
        await _scheduleSafely(
          id: deadline.id * recurringIdStride + dayIndex,
          title: deadline.title,
          body: '${deadline.type} reminder',
          scheduledAt: targetLocal,
          scheduleMode: scheduleMode,
        );
        targetLocal = targetLocal.add(const Duration(days: 1));
        dayIndex++;
      }
      return true;
    }

    // Parse selected days (1=Monday ... 7=Sunday)
    final days = deadline.reminderDays != null && deadline.reminderDays!.isNotEmpty
        ? deadline.reminderDays!
            .split(',')
            .map((s) => int.tryParse(s.trim()))
            .whereType<int>()
            .toList()
        : [1, 2, 3, 4, 5, 6, 7];

    if (days.length == 7) {
      // ── Daily (schedule next 14 days worth, bounded by the due date) ──
      var targetLocal = DateTime(now.year, now.month, now.day, hour, minute);
      if (!targetLocal.isAfter(now)) {
        targetLocal = targetLocal.add(const Duration(days: 1));
      }

      for (int i = 0; i < 14; i++) {
        if (!isOnOrBeforeDueDate(targetLocal, deadline.dueDate)) break;
        await _scheduleSafely(
          id: deadline.id * recurringIdStride + i,
          title: deadline.title,
          body: '${deadline.type} reminder',
          scheduledAt: targetLocal,
          scheduleMode: scheduleMode,
        );
        targetLocal = targetLocal.add(const Duration(days: 1));
      }
    } else {
      // ── Specific days of week (next 4 weeks worth, bounded by the due date) ──
      for (int week = 0; week < 4; week++) {
        for (final day in days) {
          final daysUntil = daysUntilWeekday(
            targetWeekday: day, // 1=Mon ... 7=Sun
            hour: hour,
            minute: minute,
            now: now,
            weekOffset: week,
          );

          final targetLocal = DateTime(
            now.year,
            now.month,
            now.day,
            hour,
            minute,
          ).add(Duration(days: daysUntil));

          if (!isOnOrBeforeDueDate(targetLocal, deadline.dueDate)) continue;

          await _scheduleSafely(
            id: deadline.id * recurringIdStride + day + week * 10,
            title: deadline.title,
            body: '${deadline.type} reminder',
            scheduledAt: targetLocal,
            scheduleMode: scheduleMode,
          );
        }
      }
    }
    return true;
  }

  /// Show a test notification immediately to verify the system works.
  /// Returns true if shown successfully, false if permission denied.
  Future<bool> showTestNotification() async {
    await init();

    final granted = await requestPermission();
    if (!granted) {
      debugPrint('[NotificationService] Permission denied — cannot show test');
      return false;
    }

    try {
      await _backend.show(
        id: -1, // unique test ID
        title: 'Test Notification',
        body: 'Your notification system is working!',
      );
      debugPrint('[NotificationService] Test notification shown immediately');
      return true;
    } catch (e) {
      debugPrint('[NotificationService] Failed to show test notification: $e');
      return false;
    }
  }

  /// Expose the Android-specific plugin implementation for direct API access
  /// (e.g., [canScheduleExactNotifications], [requestExactAlarmsPermission]).
  AndroidFlutterLocalNotificationsPlugin? resolveAndroidPlugin() {
    return _backend.resolveAndroidPlugin();
  }

  Future<void> rescheduleAll(List<Deadline> deadlines) async {
    await _backend.cancelAll();
    for (final d in deadlines) {
      await scheduleDeadlineReminder(d);
    }
  }

  /// Cancel notifications for deadlines with [repeatUntilDue] that are past due.
  Future<void> cancelExpiredRecurring(List<Deadline> deadlines) async {
    final now = _clock();
    for (final d in deadlines) {
      if (d.repeatUntilDue && d.dueDate.isBefore(now)) {
        await cancelAllForDeadline(d);
      }
    }
  }
}
