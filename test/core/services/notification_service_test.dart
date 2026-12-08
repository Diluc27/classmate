import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ateno/core/database/app_database.dart';
import 'package:ateno/core/services/notification_backend.dart';
import 'package:ateno/core/services/notification_service.dart';

/// In-memory backend so notification logic can be verified without the
/// platform channel.
class _FakeNotificationBackend implements NotificationBackend {
  final List<int> canceled = <int>[];
  final List<({int id, DateTime scheduledAt})> scheduled =
      <({int id, DateTime scheduledAt})>[];
  final List<int> shown = <int>[];
  int cancelAllCount = 0;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<bool> canScheduleExactAlarms() async => false;

  @override
  Future<void> requestExactAlarmPermission() async {}

  @override
  Future<bool> canScheduleExactNotifications() async => false;

  @override
  Future<bool> isExactRemindersEnabled() async => false;

  @override
  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledAt,
    required AndroidScheduleMode scheduleMode,
  }) async {
    scheduled.add((id: id, scheduledAt: scheduledAt));
  }

  @override
  Future<void> cancel(int id) async {
    canceled.add(id);
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCount++;
  }

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
  }) async {
    shown.add(id);
  }

  @override
  AndroidFlutterLocalNotificationsPlugin? resolveAndroidPlugin() => null;
}

Deadline _deadline({
  int id = 7,
  DateTime? dueDate,
  DateTime? reminderDate,
  String? reminderTime,
  String? reminderDays,
  bool isDone = false,
  bool repeatUntilDue = false,
}) {
  return Deadline(
    id: id,
    title: 'Test deadline',
    type: 'assignment',
    dueDate: dueDate ?? DateTime(2026, 12, 20),
    reminderDate: reminderDate,
    reminderTime: reminderTime,
    reminderDays: reminderDays,
    isDone: isDone,
    repeatUntilDue: repeatUntilDue,
    reminderFired: false,
    createdAt: DateTime(2026, 1, 1),
  );
}

void main() {
  final now = DateTime(2026, 12, 8, 10, 0); // Tuesday

  group('NotificationService exact reminders mode decision', () {
    test('Combination 1: Switch OFF, Permission DENIED -> inexactAllowWhileIdle', () {
      final mode = NotificationService.determineScheduleMode(
        exactRemindersEnabled: false,
        canScheduleExact: false,
      );
      expect(mode, AndroidScheduleMode.inexactAllowWhileIdle);
    });

    test('Combination 2: Switch OFF, Permission GRANTED -> inexactAllowWhileIdle', () {
      final mode = NotificationService.determineScheduleMode(
        exactRemindersEnabled: false,
        canScheduleExact: true,
      );
      expect(mode, AndroidScheduleMode.inexactAllowWhileIdle);
    });

    test('Combination 3: Switch ON, Permission DENIED -> inexactAllowWhileIdle', () {
      final mode = NotificationService.determineScheduleMode(
        exactRemindersEnabled: true,
        canScheduleExact: false,
      );
      expect(mode, AndroidScheduleMode.inexactAllowWhileIdle);
    });

    test('Combination 4: Switch ON, Permission GRANTED -> exactAllowWhileIdle', () {
      final mode = NotificationService.determineScheduleMode(
        exactRemindersEnabled: true,
        canScheduleExact: true,
      );
      expect(mode, AndroidScheduleMode.exactAllowWhileIdle);
    });
  });

  group('NotificationService central cancellation', () {
    test('cancels one-time, recurring and guardian id ranges', () async {
      final backend = _FakeNotificationBackend();
      final service = NotificationService.withBackend(backend, clock: () => now);

      final deadline = _deadline(
        dueDate: DateTime(2026, 12, 20),
        reminderTime: '09:00',
        reminderDays: '1',
      );
      await service.cancelAllForDeadline(deadline);

      expect(backend.canceled, contains(7)); // one-time id
      expect(backend.canceled, contains(7 + 10000)); // guardian id
      expect(backend.canceled, contains(7 * 100)); // recurring start
      expect(backend.canceled, contains(7 * 100 + 99)); // recurring end
      // The central method must not enqueue duplicate cancels.
      expect(backend.canceled.toSet().length, backend.canceled.length);
    });

    test('repeat-until-due cancels recurring indexes beyond +99', () async {
      final backend = _FakeNotificationBackend();
      final service = NotificationService.withBackend(backend, clock: () => now);

      final deadline = _deadline(
        id: 3,
        dueDate: now.add(const Duration(days: 150)),
        reminderTime: '09:00',
        repeatUntilDue: true,
      );
      await service.cancelAllForDeadline(deadline);

      expect(backend.canceled, contains(3 * 100 + 99));
      expect(backend.canceled, contains(3 * 100 + 151));
      // The range is bounded by createdAt -> dueDate, so it also covers stale
      // indexes from long before the currently remaining days.
      expect(backend.canceled, contains(3 * 100 + 400));
      expect(backend.canceled, contains(3 + 10000));
    });

    test('un-marking done reschedules the deadline reminders', () async {
      final backend = _FakeNotificationBackend();
      final service = NotificationService.withBackend(backend, clock: () => now);

      final deadline = _deadline(
        id: 5,
        dueDate: DateTime(2026, 12, 15),
        reminderTime: '09:00',
        reminderDays: '1,2,3,4,5,6,7',
      );

      await service.syncDeadlineDoneState(deadline, isDone: true);
      expect(backend.scheduled, isEmpty);
      expect(backend.canceled, contains(5 + 10000));

      backend.canceled.clear();
      await service.syncDeadlineDoneState(
        deadline.copyWith(isDone: false),
        isDone: false,
      );

      expect(backend.scheduled, isNotEmpty);
      expect(backend.canceled, contains(5 + 10000));
    });
  });

  group('NotificationService recurring scheduling bounds', () {
    test('daily reminders are not scheduled after the due date', () async {
      final backend = _FakeNotificationBackend();
      final service = NotificationService.withBackend(backend, clock: () => now);

      final dueDate = DateTime(2026, 12, 10); // Thursday, midnight
      final deadline = _deadline(
        dueDate: dueDate,
        reminderTime: '09:00',
        reminderDays: '1,2,3,4,5,6,7',
      );

      await service.scheduleDeadlineReminder(deadline);

      // The clock is 10:00, so today's 09:00 slot has passed: tomorrow and the
      // due day itself remain, but nothing after the due day.
      expect(backend.scheduled, hasLength(2));
      for (final entry in backend.scheduled) {
        expect(
          NotificationService.dateOnly(entry.scheduledAt).isAfter(dueDate),
          isFalse,
        );
      }
      expect(
        backend.scheduled.map((e) => e.scheduledAt).toList(),
        [
          DateTime(2026, 12, 9, 9, 0),
          DateTime(2026, 12, 10, 9, 0),
        ],
      );
    });

    test('weekday reminders are not scheduled after the due date', () async {
      final backend = _FakeNotificationBackend();
      final service = NotificationService.withBackend(backend, clock: () => now);

      final deadline = _deadline(
        dueDate: DateTime(2026, 12, 21), // Monday
        reminderTime: '09:00',
        reminderDays: '1', // Mondays only
      );

      await service.scheduleDeadlineReminder(deadline);

      expect(
        backend.scheduled.map((e) => e.scheduledAt).toList(),
        [
          DateTime(2026, 12, 14, 9, 0),
          DateTime(2026, 12, 21, 9, 0),
        ],
      );
    });
  });

  group('NotificationService same-day weekday math', () {
    test('a same-day reminder whose time has not passed is scheduled today', () {
      expect(
        NotificationService.daysUntilWeekday(
          targetWeekday: DateTime(2026, 12, 8).weekday, // Tuesday
          hour: 11,
          minute: 0,
          now: DateTime(2026, 12, 8, 8, 0),
        ),
        0,
      );
    });

    test('a same-day reminder whose time has passed moves to next week', () {
      expect(
        NotificationService.daysUntilWeekday(
          targetWeekday: DateTime(2026, 12, 8).weekday,
          hour: 9,
          minute: 0,
          now: DateTime(2026, 12, 8, 10, 0),
        ),
        7,
      );
    });

    test('weekly offset preserves the weekday base', () {
      expect(
        NotificationService.daysUntilWeekday(
          targetWeekday: DateTime(2026, 12, 8).weekday,
          hour: 11,
          minute: 0,
          now: DateTime(2026, 12, 8, 8, 0),
          weekOffset: 2,
        ),
        14,
      );
    });

    test('scheduling a today reminder uses today, not a week out', () async {
      final backend = _FakeNotificationBackend();
      final service = NotificationService.withBackend(backend, clock: () => now);

      final deadline = _deadline(
        dueDate: DateTime(2026, 12, 11),
        reminderTime: '11:00',
        reminderDays: '2', // Tuesday, today
      );

      await service.scheduleDeadlineReminder(deadline);

      expect(backend.scheduled, hasLength(1));
      expect(backend.scheduled.single.id, 7 * 100 + 2);
      expect(backend.scheduled.single.scheduledAt, DateTime(2026, 12, 8, 11, 0));
    });
  });
}
