import 'package:ateno/core/services/streak_service.dart';
import 'package:ateno/core/utils/constants.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('StreakService day keys', () {
    test('formats and parses yyyy-MM-dd', () {
      final date = DateTime(2026, 3, 7);
      expect(StreakService.dayKey(date), '2026-03-07');
      expect(StreakService.parseDayKey('2026-03-07'), DateTime(2026, 3, 7));
    });

    test('rejects invalid keys', () {
      expect(StreakService.parseDayKey(null), isNull);
      expect(StreakService.parseDayKey(''), isNull);
      expect(StreakService.parseDayKey('2026-02-31'), isNull);
      expect(StreakService.parseDayKey('abc'), isNull);
    });
  });

  group('StreakService.applyActivity', () {
    test('first open starts at 1', () {
      final result = StreakService.applyActivity(
        StreakData.empty,
        DateTime(2026, 3, 7, 9),
      );
      expect(result.current, 1);
      expect(result.longest, 1);
      expect(result.activeToday, isTrue);
      expect(result.lastActiveDay, '2026-03-07');
    });

    test('same day is idempotent', () {
      const data = StreakData(
        current: 4,
        longest: 6,
        lastActiveDay: '2026-03-07',
      );
      final result = StreakService.applyActivity(
        data,
        DateTime(2026, 3, 7, 21),
      );
      expect(result.current, 4);
      expect(result.longest, 6);
      expect(result.activeToday, isTrue);
    });

    test('consecutive day increments and updates longest', () {
      const data = StreakData(
        current: 4,
        longest: 4,
        lastActiveDay: '2026-03-06',
      );
      final result = StreakService.applyActivity(data, DateTime(2026, 3, 7));
      expect(result.current, 5);
      expect(result.longest, 5);
    });

    test('consecutive day keeps higher longest', () {
      const data = StreakData(
        current: 2,
        longest: 9,
        lastActiveDay: '2026-03-06',
      );
      final result = StreakService.applyActivity(data, DateTime(2026, 3, 7));
      expect(result.current, 3);
      expect(result.longest, 9);
    });

    test('missed day resets current but keeps longest', () {
      const data = StreakData(
        current: 5,
        longest: 12,
        lastActiveDay: '2026-03-05',
      );
      final result = StreakService.applyActivity(data, DateTime(2026, 3, 7));
      expect(result.current, 1);
      expect(result.longest, 12);
    });

    test('handles month rollover', () {
      const data = StreakData(
        current: 3,
        longest: 3,
        lastActiveDay: '2026-01-31',
      );
      final result = StreakService.applyActivity(data, DateTime(2026, 2, 1));
      expect(result.current, 4);
    });
  });

  group('StreakService.view', () {
    test('keeps current on active day and day after', () {
      const data = StreakData(
        current: 3,
        longest: 5,
        lastActiveDay: '2026-03-07',
      );
      final active = StreakService.view(data, DateTime(2026, 3, 7));
      expect(active.current, 3);
      expect(active.activeToday, isTrue);
      final nextDay = StreakService.view(data, DateTime(2026, 3, 8));
      expect(nextDay.current, 3);
      expect(nextDay.activeToday, isFalse);
    });

    test('shows 0 after a missed day', () {
      const data = StreakData(
        current: 3,
        longest: 5,
        lastActiveDay: '2026-03-07',
      );
      final stale = StreakService.view(data, DateTime(2026, 3, 9));
      expect(stale.current, 0);
      expect(stale.longest, 5);
      expect(stale.activeToday, isFalse);
    });
  });

  group('StreakService persistence', () {
    test('recordToday persists and increments across days', () async {
      SharedPreferences.setMockInitialValues({});
      final day1 = await StreakService.recordToday(now: DateTime(2026, 3, 7));
      expect(day1.current, 1);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(prefStreakLastActiveDay), '2026-03-07');
      expect(prefs.getInt(prefStreakCurrent), 1);
      expect(prefs.getInt(prefStreakLongest), 1);

      final sameDay = await StreakService.recordToday(
        now: DateTime(2026, 3, 7, 18),
      );
      expect(sameDay.current, 1);

      final day2 = await StreakService.recordToday(now: DateTime(2026, 3, 8));
      expect(day2.current, 2);
      expect(day2.longest, 2);

      final loaded = await StreakService.load(now: DateTime(2026, 3, 8));
      expect(loaded.current, 2);
      expect(loaded.longest, 2);
      expect(loaded.activeToday, isTrue);
    });

    test('stale streak loads as 0 until next open resets cycle', () async {
      SharedPreferences.setMockInitialValues({
        prefStreakLastActiveDay: '2026-03-01',
        prefStreakCurrent: 6,
        prefStreakLongest: 8,
      });
      final stale = await StreakService.load(now: DateTime(2026, 3, 5));
      expect(stale.current, 0);
      expect(stale.longest, 8);

      final reopened = await StreakService.recordToday(
        now: DateTime(2026, 3, 5),
      );
      expect(reopened.current, 1);
      expect(reopened.longest, 8);
    });
  });
}
