import 'package:shared_preferences/shared_preferences.dart';

import '../utils/constants.dart';

/// Immutable snapshot of the daily-open activity streak.
class StreakData {
  final int current;
  final int longest;
  final String? lastActiveDay;
  final bool activeToday;

  const StreakData({
    required this.current,
    required this.longest,
    this.lastActiveDay,
    this.activeToday = false,
  });

  static const StreakData empty = StreakData(current: 0, longest: 0);
}

/// Tracks how many consecutive days in a row the user opened Ateno.
///
/// Phase 0: activity is a plain app open, persisted in SharedPreferences as
/// `yyyy-MM-dd` day keys so no database migration is needed.
class StreakService {
  const StreakService._();

  static String dayKey(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year.toString().padLeft(4, '0')}-$month-$day';
  }

  static DateTime? parseDayKey(String? key) {
    if (key == null) return null;
    final parts = key.split('-');
    if (parts.length != 3) return null;
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final day = int.tryParse(parts[2]);
    if (year == null || month == null || day == null) return null;
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final parsed = DateTime(year, month, day);
    // Reject rolled-over dates such as 2026-02-31.
    if (parsed.year != year || parsed.month != month || parsed.day != day) {
      return null;
    }
    return parsed;
  }

  /// Whole calendar days from [earlier] to [later], DST-safe.
  static int _dayDiff(DateTime earlier, DateTime later) {
    final a = DateTime.utc(earlier.year, earlier.month, earlier.day);
    final b = DateTime.utc(later.year, later.month, later.day);
    return b.difference(a).inDays;
  }

  /// Records activity for [now]'s calendar day and returns the updated streak.
  static StreakData applyActivity(StreakData data, DateTime now) {
    final today = dayKey(now);
    if (data.lastActiveDay == today) {
      return StreakData(
        current: data.current,
        longest: data.longest,
        lastActiveDay: today,
        activeToday: true,
      );
    }
    final last = parseDayKey(data.lastActiveDay);
    final current = last != null && _dayDiff(last, now) == 1
        ? data.current + 1
        : 1;
    final longest = current > data.longest ? current : data.longest;
    return StreakData(
      current: current,
      longest: longest,
      lastActiveDay: today,
      activeToday: true,
    );
  }

  /// Read-only view for [now]: a streak that missed a day displays as 0.
  static StreakData view(StreakData data, DateTime now) {
    final last = parseDayKey(data.lastActiveDay);
    if (last == null) {
      return StreakData(current: 0, longest: data.longest);
    }
    final diff = _dayDiff(last, now);
    final alive = diff == 0 || diff == 1;
    return StreakData(
      current: alive ? data.current : 0,
      longest: data.longest,
      lastActiveDay: data.lastActiveDay,
      activeToday: diff == 0,
    );
  }

  static StreakData _read(SharedPreferences prefs) {
    return StreakData(
      current: prefs.getInt(prefStreakCurrent) ?? 0,
      longest: prefs.getInt(prefStreakLongest) ?? 0,
      lastActiveDay: prefs.getString(prefStreakLastActiveDay),
    );
  }

  static Future<StreakData> load({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    return view(_read(prefs), now ?? DateTime.now());
  }

  static Future<StreakData> recordToday({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    final updated = applyActivity(_read(prefs), now ?? DateTime.now());
    await prefs.setString(prefStreakLastActiveDay, updated.lastActiveDay!);
    await prefs.setInt(prefStreakCurrent, updated.current);
    await prefs.setInt(prefStreakLongest, updated.longest);
    return updated;
  }
}
