/// Attendance statistics for a single subject or for an aggregate of subjects.
///
/// Every derived value is finite and safe to render directly in widgets:
/// [safeLeaves] and [classesNeeded] are always >= 0, never `Infinity` or `NaN`,
/// and never throw. When a 100% target (or higher) can no longer be reached
/// because of existing absences, [isUnreachable] is `true` and [classesNeeded]
/// is `0`; screens should surface a friendly "can't recover" message instead
/// of a number.
class AttendanceStats {
  final int present;
  final int absent;
  final int cancelled;
  final int targetPercent;

  AttendanceStats({
    required this.present,
    required this.absent,
    required this.cancelled,
    required this.targetPercent,
  });

  int get total => present + absent;

  double get percent => total == 0 ? 0 : (present / total) * 100;

  /// Maximum number of additional absences that keep [percent] at or above
  /// [targetPercent].
  ///
  /// Computed as `floor(present * 100 / target - total)` and clamped so it is
  /// never negative. Taking exactly [safeLeaves] more absences still meets the
  /// target; taking one more drops below it.
  int get safeLeaves {
    if (total == 0) return 0;
    // A non-positive target is met by any attendance; report the render cap.
    if (targetPercent <= 0) return 999;
    final raw = (present * 100) / targetPercent - total;
    return raw.floor().clamp(0, 999);
  }

  /// Number of consecutive future present classes required to lift [percent]
  /// back to [targetPercent].
  ///
  /// Returns `0` when already on track, when there is no data, or when the
  /// target can never be reached (see [isUnreachable]). The 100% case is
  /// guarded explicitly so it cannot divide by zero and produce infinity.
  int get classesNeeded {
    if (total == 0) return 0;
    if (targetPercent >= 100) return 0;
    if (targetPercent <= 0) return 0;
    final raw =
        ((targetPercent * total) - (100 * present)) / (100 - targetPercent);
    return raw.ceil().clamp(0, 999);
  }

  /// True when no number of future present classes can raise [percent] up to
  /// [targetPercent].
  ///
  /// A 100% target with any absence is permanently unreachable: every absence
  /// keeps the ratio strictly below 100%, no matter how many presents follow.
  bool get isUnreachable {
    if (targetPercent > 100) return true;
    if (targetPercent == 100) return absent > 0;
    return false;
  }

  bool get isSafe => total == 0 || percent >= targetPercent;

  bool get isDanger => !isSafe;
}

class AttendanceService {
  static AttendanceStats calculate({
    required int present,
    required int absent,
    required int cancelled,
    required int targetPercent,
  }) {
    return AttendanceStats(
      present: present,
      absent: absent,
      cancelled: cancelled,
      targetPercent: targetPercent,
    );
  }
}
