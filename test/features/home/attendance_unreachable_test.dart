// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ateno/core/services/attendance_service.dart';
import 'package:ateno/features/home/widgets/attendance_detail_screen.dart';
import 'package:ateno/features/home/widgets/attendance_pill.dart';

void main() {
  group('Unreachable attendance messaging', () {
    testWidgets('AttendanceDetailScreen shows the friendly message', (
      tester,
    ) async {
      final stats = AttendanceStats(
        present: 5,
        absent: 1,
        cancelled: 0,
        targetPercent: 100,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AttendanceDetailScreen(
            overallStats: stats,
            slices: const [],
          ),
        ),
      );

      expect(find.text("Can't recover to 100% anymore"), findsOneWidget);
      expect(find.text('Need 0 more'), findsNothing);
    });

    testWidgets('TotalAttendanceCard shows the friendly message', (
      tester,
    ) async {
      final stats = AttendanceStats(
        present: 5,
        absent: 1,
        cancelled: 0,
        targetPercent: 100,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TotalAttendanceCard(stats: stats, slices: const []),
            ),
          ),
        ),
      );

      expect(find.text("Can't recover to 100% anymore"), findsOneWidget);
      expect(find.text('Unreachable'), findsOneWidget);
    });
  });
}
