// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ateno/core/services/streak_service.dart';
import 'package:ateno/core/utils/constants.dart';
import 'package:ateno/features/home/widgets/streak_badge.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  DateTime dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  Future<void> pumpBadge(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(appBar: AppBar(actions: const [StreakBadge()])),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows current streak and opens profile sheet on tap', (
    tester,
  ) async {
    final today = dateOnly(DateTime.now());
    SharedPreferences.setMockInitialValues({
      prefStreakLastActiveDay: StreakService.dayKey(today),
      prefStreakCurrent: 4,
      prefStreakLongest: 9,
      prefUserName: 'Aria',
    });

    await pumpBadge(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('streak_badge')), findsOneWidget);
    expect(find.text('4'), findsOneWidget);

    await tester.tap(find.byKey(const Key('streak_badge')));
    await tester.pumpAndSettle();

    expect(find.text('Aria'), findsOneWidget);
    expect(find.text('Ateno profile'), findsOneWidget);
    expect(find.text('Current streak'), findsOneWidget);
    expect(find.text('Longest streak'), findsOneWidget);
    expect(find.text('9'), findsOneWidget);
    expect(find.text('days'), findsNWidgets(2));
  });

  testWidgets('opening on a consecutive day increments the badge', (
    tester,
  ) async {
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    SharedPreferences.setMockInitialValues({
      prefStreakLastActiveDay: StreakService.dayKey(yesterday),
      prefStreakCurrent: 3,
      prefStreakLongest: 5,
    });

    await pumpBadge(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('4'), findsOneWidget);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(prefStreakCurrent), 4);
    expect(prefs.getInt(prefStreakLongest), 5);
  });
}
