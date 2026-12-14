import 'package:flutter_test/flutter_test.dart';
import 'package:ateno/core/services/attendance_service.dart';

void main() {
  group('AttendanceStats', () {
    test('Test 1: Zero classes held returns zeros', () {
      final stats = AttendanceStats(
        present: 0,
        absent: 0,
        cancelled: 0,
        targetPercent: 75,
      );
      expect(stats.total, 0);
      expect(stats.percent, 0);
      expect(stats.safeLeaves, 0);
      expect(stats.classesNeeded, 0);
    });

    test('Test 2: Exactly at target percent', () {
      final stats = AttendanceStats(
        present: 3,
        absent: 1,
        cancelled: 0,
        targetPercent: 75,
      );
      expect(stats.total, 4);
      expect(stats.percent, 75.0);
      expect(stats.safeLeaves, 0);
      expect(stats.classesNeeded, 0);
      expect(stats.isSafe, isTrue);
    });

    test('Test 3: Below target clamps safeLeaves to 0 and classesNeeded positive', () {
      final stats = AttendanceStats(
        present: 6,
        absent: 4,
        cancelled: 0,
        targetPercent: 75,
      );
      expect(stats.percent, 60.0);
      expect(stats.safeLeaves, 0);
      expect(stats.classesNeeded, 6);
      expect(stats.classesNeeded, greaterThan(0));
      expect(stats.isDanger, isTrue);
    });

    test('Test 4: 9 present, 1 absent at 75% gives 2 safe leaves', () {
      // floor(9 * 100 / 75 - 10) = floor(12 - 10) = 2, not 1.
      final stats = AttendanceStats(
        present: 9,
        absent: 1,
        cancelled: 0,
        targetPercent: 75,
      );
      expect(stats.percent, 90.0);
      expect(stats.safeLeaves, 2);
      expect(stats.safeLeaves, greaterThan(0));
      expect(stats.classesNeeded, 0);
      expect(stats.isSafe, isTrue);
    });

    test('Test 5: classesNeeded rounds up to next whole integer', () {
      // With targetPercent = 85, 3 present out of 5 total (60%):
      // ((85 * 5 - 100 * 3) / (100 - 85)) = 125 / 15 = 8.333...
      // Ceil rounds 8.333... up to 9.
      final stats = AttendanceStats(
        present: 3,
        absent: 2,
        cancelled: 0,
        targetPercent: 85,
      );
      expect(stats.classesNeeded, 9);
    });

    test('Test 6: safeLeaves is never negative', () {
      final stats = AttendanceStats(
        present: 1,
        absent: 9,
        cancelled: 0,
        targetPercent: 75,
      );
      expect(stats.safeLeaves, 0);
    });

    test('Test 7: 100% target with an absence is explicitly unreachable', () {
      final stats = AttendanceStats(
        present: 5,
        absent: 1,
        cancelled: 0,
        targetPercent: 100,
      );
      expect(stats.isSafe, isFalse);
      expect(stats.isUnreachable, isTrue);
      // Must not divide by zero / return infinity / throw.
      expect(stats.classesNeeded, 0);
      expect(stats.safeLeaves, 0);
      expect(stats.percent, closeTo(83.333, 0.001));
    });

    test('Test 8: 100% target with no absence is reachable and on track', () {
      final stats = AttendanceStats(
        present: 5,
        absent: 0,
        cancelled: 0,
        targetPercent: 100,
      );
      expect(stats.isUnreachable, isFalse);
      expect(stats.isSafe, isTrue);
      expect(stats.classesNeeded, 0);
      expect(stats.safeLeaves, 0);
      expect(stats.percent, 100.0);
    });

    test('Test 9: 100% target with no data does not throw', () {
      final stats = AttendanceStats(
        present: 0,
        absent: 0,
        cancelled: 0,
        targetPercent: 100,
      );
      expect(stats.isUnreachable, isFalse);
      expect(stats.isSafe, isTrue);
      expect(stats.classesNeeded, 0);
      expect(stats.safeLeaves, 0);
    });

    test('Test 10: classesNeeded stays finite for every 100% combination', () {
      for (var present = 0; present <= 10; present++) {
        for (var absent = 0; absent <= 5; absent++) {
          final stats = AttendanceStats(
            present: present,
            absent: absent,
            cancelled: 0,
            targetPercent: 100,
          );
          // int can never be Infinity/NaN; this also proves no throw above.
          expect(stats.classesNeeded, isNonNegative);
          expect(stats.safeLeaves, isNonNegative);
        }
      }
    });
  });

  group('safeLeaves invariant', () {
    const cases = <({int present, int absent, int target})>[
      (present: 9, absent: 1, target: 75),
      (present: 10, absent: 0, target: 75),
      (present: 75, absent: 0, target: 75),
      (present: 3, absent: 1, target: 75),
      (present: 17, absent: 2, target: 85),
      (present: 8, absent: 2, target: 80),
    ];

    for (final c in cases) {
      test(
        'present ${c.present}, absent ${c.absent}, target ${c.target}%: '
        'safeLeaves is the exact boundary',
        () {
          final stats = AttendanceStats(
            present: c.present,
            absent: c.absent,
            cancelled: 0,
            targetPercent: c.target,
          );

          // Taking exactly safeLeaves more absences still meets the target.
          final afterSafeLeaves = AttendanceStats(
            present: c.present,
            absent: c.absent + stats.safeLeaves,
            cancelled: 0,
            targetPercent: c.target,
          );
          expect(
            afterSafeLeaves.percent,
            greaterThanOrEqualTo(c.target.toDouble()),
          );

          // One more absence drops below the target.
          final afterOneMore = AttendanceStats(
            present: c.present,
            absent: c.absent + stats.safeLeaves + 1,
            cancelled: 0,
            targetPercent: c.target,
          );
          expect(afterOneMore.percent, lessThan(c.target.toDouble()));
        },
      );
    }
  });

  group('classesNeeded invariant', () {
    const cases = <({int present, int absent, int target})>[
      (present: 6, absent: 4, target: 75),
      (present: 3, absent: 2, target: 85),
      (present: 0, absent: 5, target: 90),
      (present: 95, absent: 5, target: 100),
    ];

    for (final c in cases) {
      test(
        'present ${c.present}, absent ${c.absent}, target ${c.target}%: '
        'attending classesNeeded reaches the target',
        () {
          final stats = AttendanceStats(
            present: c.present,
            absent: c.absent,
            cancelled: 0,
            targetPercent: c.target,
          );

          if (stats.isUnreachable) {
            expect(stats.classesNeeded, 0);
            return;
          }

          final afterNeeded = AttendanceStats(
            present: c.present + stats.classesNeeded,
            absent: c.absent,
            cancelled: 0,
            targetPercent: c.target,
          );
          expect(
            afterNeeded.percent,
            greaterThanOrEqualTo(c.target.toDouble()),
          );

          // One fewer present class is not enough (skip when 0 needed).
          if (stats.classesNeeded > 0) {
            final oneFewer = AttendanceStats(
              present: c.present + stats.classesNeeded - 1,
              absent: c.absent,
              cancelled: 0,
              targetPercent: c.target,
            );
            expect(oneFewer.percent, lessThan(c.target.toDouble()));
          }
        },
      );
    }
  });
}
