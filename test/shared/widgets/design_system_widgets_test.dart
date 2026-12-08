// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ateno/features/debug/design_gallery_screen.dart';
import 'package:ateno/shared/theme/app_colors.dart';
import 'package:ateno/shared/theme/app_theme.dart';
import 'package:ateno/shared/theme/theme_settings.dart';
import 'package:ateno/shared/widgets/animated_count.dart';
import 'package:ateno/shared/widgets/animated_entrance.dart';
import 'package:ateno/shared/widgets/ateno_card.dart';
import 'package:ateno/shared/widgets/empty_state.dart';
import 'package:ateno/shared/widgets/press_scale.dart';
import 'package:ateno/shared/widgets/progress_ring.dart';
import 'package:ateno/shared/widgets/section_header.dart';
import 'package:ateno/shared/widgets/staggered_list.dart';
import 'package:ateno/shared/widgets/stat_chip.dart';

void main() {
  group('Design system widgets', () {
    testWidgets('AtenoCard renders flat, tonal, and glass and handles taps', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(mode: AppColorMode.light),
          home: Scaffold(
            body: Column(
              children: [
                AtenoCard(
                  style: AtenoCardStyle.flat,
                  onTap: () => taps++,
                  child: const Text('Flat'),
                ),
                const AtenoCard(
                  style: AtenoCardStyle.tonal,
                  child: Text('Tonal'),
                ),
                const AtenoCard(
                  style: AtenoCardStyle.glass,
                  child: Text('Glass'),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Flat'), findsOneWidget);
      expect(find.text('Tonal'), findsOneWidget);
      expect(find.text('Glass'), findsOneWidget);

      await tester.tap(find.text('Flat'));
      await tester.pumpAndSettle();
      expect(taps, 1);
    });

    testWidgets('ProgressRing animates from previous value and respects off motion', (
      tester,
    ) async {
      Widget buildRing(double value, MotionPreference motion) {
        return MaterialApp(
          home: Theme(
            data: AppTheme.build(
              mode: AppColorMode.light,
              settings: ThemeSettings(motion: motion),
            ),
            child: Scaffold(
              body: ProgressRing(
                progress: value,
                center: Text('${(value * 100).round()}%'),
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(buildRing(0.2, MotionPreference.full));
      await tester.pumpAndSettle();

      await tester.pumpWidget(buildRing(0.8, MotionPreference.full));
      await tester.pump(const Duration(milliseconds: 200));

      final paintFinder = find.descendant(
        of: find.byType(ProgressRing),
        matching: find.byType(CustomPaint),
      );
      final dynamic painter = tester.widget<CustomPaint>(paintFinder).painter;
      expect(painter.progress, greaterThan(0.2));
      expect(painter.progress, lessThan(0.8));

      await tester.pumpAndSettle();
      final dynamic settled = tester.widget<CustomPaint>(paintFinder).painter;
      expect(settled.progress, closeTo(0.8, 0.001));

      await tester.pumpWidget(buildRing(0.35, MotionPreference.off));
      await tester.pump();
      final dynamic snapped = tester.widget<CustomPaint>(paintFinder).painter;
      expect(snapped.progress, closeTo(0.35, 0.001));
    });

    testWidgets('AnimatedCount uses tabular figures and snaps when motion is off', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(
            mode: AppColorMode.dark,
            settings: const ThemeSettings(motion: MotionPreference.off),
          ),
          home: const Scaffold(
            body: AnimatedCount(value: 87, suffix: '%'),
          ),
        ),
      );

      final text = tester.widget<Text>(find.text('87%'));
      expect(text.style?.fontFeatures, contains(const FontFeature.tabularFigures()));
    });

    testWidgets('EntranceFadeSlide and StaggeredList respect system reduce-motion and clean up timers', (
      tester,
    ) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            theme: AppTheme.build(mode: AppColorMode.light),
            home: const Scaffold(
              body: Column(
                children: [
                  EntranceFadeSlide(child: Text('Entrance')),
                  StaggeredList(
                    children: [
                      Text('Item 1'),
                      Text('Item 2'),
                      Text('Item 3'),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // No Transform from slide translation should be applied in reduced motion.
      expect(
        find.descendant(
          of: find.byType(EntranceFadeSlide),
          matching: find.byType(Transform),
        ),
        findsNothing,
      );

      await tester.pumpAndSettle();
      expect(find.text('Item 3'), findsOneWidget);

      // Unmount immediately after mounting with full motion to verify no pending timers leak.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(mode: AppColorMode.light),
          home: const Scaffold(
            body: StaggeredList(
              children: [Text('A'), Text('B'), Text('C')],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('StatChip, SectionHeader, PressScale, and EmptyState render cleanly', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(mode: AppColorMode.light),
          home: Scaffold(
            body: ListView(
              children: [
                const SectionHeader(title: 'Overview', subtitle: 'This week'),
                const StatChip(
                  label: 'Safe',
                  value: '84%',
                  tone: StatChipTone.success,
                ),
                PressScale(
                  onTap: () {},
                  semanticLabel: 'Interactive row',
                  child: const Text('Pressable'),
                ),
                const EmptyState(
                  compact: true,
                  icon: Icons.inbox_outlined,
                  title: 'Nothing here',
                  subtitle: 'Add a class to get started',
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('OVERVIEW'), findsOneWidget);
      expect(find.text('84%'), findsOneWidget);
      expect(find.text('Nothing here'), findsOneWidget);
    });

    testWidgets('DesignGalleryScreen renders Light, Dark, and AMOLED sections', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.build(mode: AppColorMode.light),
            home: const DesignGalleryScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Design Gallery (Debug)'), findsOneWidget);
      expect(find.text('LIGHT MODE'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('DARK MODE'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('DARK MODE'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('AMOLED MODE'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('AMOLED MODE'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
