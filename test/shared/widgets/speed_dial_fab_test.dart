// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ateno/shared/theme/app_colors.dart';
import 'package:ateno/shared/theme/app_theme.dart';
import 'package:ateno/shared/theme/theme_settings.dart';
import 'package:ateno/shared/widgets/speed_dial_fab.dart';

List<SpeedDialAction> _sampleActions(List<String> log) => <SpeedDialAction>[
  SpeedDialAction(
    icon: Icons.add_rounded,
    label: 'Add Class',
    onTap: () => log.add('class'),
  ),
  SpeedDialAction(
    icon: Icons.book_outlined,
    label: 'Add Subject',
    onTap: () => log.add('subject'),
  ),
  SpeedDialAction(
    icon: Icons.event_note_outlined,
    label: 'Add Deadline',
    onTap: () => log.add('deadline'),
  ),
];

Widget _buildHost({
  required List<SpeedDialAction> actions,
  AppColorMode mode = AppColorMode.light,
  ThemeSettings settings = const ThemeSettings(),
  MediaQueryData? mediaQuery,
  GlobalKey<NavigatorState>? navigatorKey,
}) {
  Widget app = MaterialApp(
    navigatorKey: navigatorKey,
    theme: AppTheme.build(mode: mode, settings: settings),
    home: Scaffold(
      body: const Center(child: Text('Shell Body')),
      floatingActionButton: SpeedDialFAB(actions: actions),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: const SizedBox(
        height: 64,
        child: Center(child: Text('Bottom Nav')),
      ),
    ),
  );
  if (mediaQuery != null) {
    app = MediaQuery(data: mediaQuery, child: app);
  }
  return app;
}

void main() {
  group('SpeedDialFAB aligned pill menu', () {
    testWidgets(
      'opens identically sized aligned pills clear of bottom nav with left-aligned icon/label columns',
      (WidgetTester tester) async {
        final List<String> tapped = <String>[];
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(_buildHost(actions: _sampleActions(tapped)));
        await tester.pumpAndSettle();

        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();

        final Rect pill0 = tester.getRect(
          find.byKey(const ValueKey<String>('speed_dial_pill_0')),
        );
        final Rect pill1 = tester.getRect(
          find.byKey(const ValueKey<String>('speed_dial_pill_1')),
        );
        final Rect pill2 = tester.getRect(
          find.byKey(const ValueKey<String>('speed_dial_pill_2')),
        );
        final Rect navRect = tester.getRect(find.text('Bottom Nav'));
        final Rect closeFabRect = tester.getRect(
          find.byKey(const ValueKey<String>('speed_dial_close_fab')),
        );

        // Identical widths and heights, >= 48dp minimum touch target.
        expect(pill0.width, closeTo(pill1.width, 0.01));
        expect(pill1.width, closeTo(pill2.width, 0.01));
        expect(pill0.height, closeTo(pill1.height, 0.01));
        expect(pill1.height, closeTo(pill2.height, 0.01));
        expect(pill0.height, greaterThanOrEqualTo(48.0));

        // Same left & right edges, uniform vertical spacing, above FAB and nav.
        expect(pill0.left, closeTo(pill1.left, 0.01));
        expect(pill1.left, closeTo(pill2.left, 0.01));
        expect(pill0.right, closeTo(pill1.right, 0.01));
        expect(pill1.right, closeTo(pill2.right, 0.01));
        expect(
          pill1.top - pill0.bottom,
          closeTo(pill2.top - pill1.bottom, 0.01),
        );
        expect(pill2.bottom, lessThanOrEqualTo(closeFabRect.top - 12.0));
        expect(pill2.bottom, lessThan(navRect.top));

        // Left-aligned icon & text columns share identical X offsets.
        final double text0Left = tester.getTopLeft(find.text('Add Class')).dx;
        final double text1Left = tester.getTopLeft(find.text('Add Subject')).dx;
        final double text2Left = tester
            .getTopLeft(find.text('Add Deadline'))
            .dx;
        expect(text0Left, closeTo(text1Left, 0.01));
        expect(text1Left, closeTo(text2Left, 0.01));

        expect(
          tester.getTopLeft(find.byIcon(Icons.add_rounded).last).dx,
          closeTo(tester.getTopLeft(find.byIcon(Icons.book_outlined)).dx, 0.01),
        );
        expect(
          tester.getTopLeft(find.byIcon(Icons.book_outlined)).dx,
          closeTo(
            tester.getTopLeft(find.byIcon(Icons.event_note_outlined)).dx,
            0.01,
          ),
        );

        expect(find.bySemanticsLabel('Add Class'), findsOneWidget);
        expect(find.bySemanticsLabel('Add Subject'), findsOneWidget);
        expect(find.bySemanticsLabel('Add Deadline'), findsOneWidget);
        expect(
          find.bySemanticsLabel('Close quick actions menu'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'dismisses via scrim, close button, back press, and tapping a pill triggers action',
      (WidgetTester tester) async {
        final List<String> tapped = <String>[];
        final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();

        await tester.pumpWidget(
          _buildHost(actions: _sampleActions(tapped), navigatorKey: navKey),
        );

        // 1. Open and dismiss by scrim tap.
        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        expect(find.text('Add Subject'), findsOneWidget);

        await tester.tapAt(const Offset(20, 120));
        await tester.pumpAndSettle();
        expect(find.text('Add Subject'), findsNothing);
        expect(tapped, isEmpty);

        // 2. Open and dismiss by tapping the close FAB button.
        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('speed_dial_close_fab')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Add Subject'), findsNothing);

        // 3. Open and dismiss via system back without leaving route.
        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        expect(find.text('Add Deadline'), findsOneWidget);

        final bool handled = await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(handled, isTrue);
        expect(find.text('Add Deadline'), findsNothing);
        expect(find.text('Shell Body'), findsOneWidget);

        // 4. Open and tap each action closes menu and fires callback cleanly.
        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add Subject'));
        await tester.pumpAndSettle();
        expect(find.text('Add Subject'), findsNothing);
        expect(tapped, <String>['subject']);

        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Add Deadline'));
        await tester.pumpAndSettle();
        expect(tapped, <String>['subject', 'deadline']);
      },
    );

    testWidgets(
      'renders cleanly in Dark, AMOLED, accents, small viewport, text scale 2.0, and motion off',
      (WidgetTester tester) async {
        final List<String> tapped = <String>[];
        await tester.binding.setSurfaceSize(const Size(320, 568));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        for (final AppColorMode mode in <AppColorMode>[
          AppColorMode.light,
          AppColorMode.dark,
          AppColorMode.amoled,
        ]) {
          await tester.pumpWidget(
            _buildHost(
              actions: _sampleActions(tapped),
              mode: mode,
              settings: const ThemeSettings(
                accentPalette: AtenoAccentPalette.emerald,
                motion: MotionPreference.off,
              ),
              mediaQuery: const MediaQueryData(
                size: Size(320, 568),
                padding: EdgeInsets.only(top: 24, bottom: 16),
                textScaler: TextScaler.linear(2.0),
                disableAnimations: true,
              ),
            ),
          );
          await tester.pump();

          await tester.tap(find.byType(FloatingActionButton));
          await tester.pump();

          // Immediate full visibility when motion is off.
          final Rect p0 = tester.getRect(
            find.byKey(const ValueKey<String>('speed_dial_pill_0')),
          );
          final Rect p2 = tester.getRect(
            find.byKey(const ValueKey<String>('speed_dial_pill_2')),
          );
          expect(p0.width, closeTo(p2.width, 0.01));
          expect(p0.height, closeTo(p2.height, 0.01));
          expect(p0.left, greaterThanOrEqualTo(0));
          expect(p2.right, lessThanOrEqualTo(320));
          expect(tester.takeException(), isNull);

          // Dismiss before next theme loop.
          await tester.tapAt(const Offset(10, 80));
          await tester.pump();
          expect(find.text('Add Class'), findsNothing);
        }
      },
    );
  });
}
