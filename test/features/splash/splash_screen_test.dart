import 'package:ateno/core/providers/theme_provider.dart';
import 'package:ateno/features/splash/splash_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _MotionNotifier extends ThemeSettingsNotifier {
  _MotionNotifier(MotionPreference motion)
    : super(systemReduceMotionReader: () => motion != MotionPreference.full) {
    state = state.copyWith(motion: motion);
  }
}

Widget _app(MotionPreference motion) {
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const SplashScreen(),
      ),
      GoRoute(
        path: '/home',
        builder: (_, _) => const Scaffold(body: Text('HOME_MARKER')),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      themeSettingsProvider.overrideWith((ref) => _MotionNotifier(motion)),
    ],
    child: MaterialApp.router(routerConfig: router),
  );
}

double _textOpacity(WidgetTester tester) {
  final opacity = tester.widget<Opacity>(
    find.ancestor(of: find.text('Ateno'), matching: find.byType(Opacity)).first,
  );
  return opacity.opacity;
}

void main() {
  testWidgets('full motion starts from initial frame and navigates after intro', (
    tester,
  ) async {
    await tester.pumpWidget(_app(MotionPreference.full));

    // First painted frame is the animation's initial state, not mid-flight.
    expect(find.byType(SplashScreen), findsOneWidget);
    expect(_textOpacity(tester), 0);

    // Start the ticker, then verify the animation is mid-flight at 700ms.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(_textOpacity(tester), greaterThan(0));
    expect(find.text('HOME_MARKER'), findsNothing);

    // 1200ms finishes the intro; navigation runs in the completion post-frame.
    await tester.pump(const Duration(milliseconds: 500));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('HOME_MARKER'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('reduced motion skips the intro and navigates quickly', (
    tester,
  ) async {
    await tester.pumpWidget(_app(MotionPreference.reduced));

    expect(find.byType(SplashScreen), findsOneWidget);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.text('HOME_MARKER'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
