import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import 'app.dart';
import 'core/providers/theme_provider.dart';
import 'core/services/reminder_guardian.dart';

Future<void> _initBackgroundReminders() async {
  try {
    await Workmanager().initialize(callbackDispatcher);
    await ReminderGuardian.cancelOldPeriodicTaskOnce();
    final catchUpEnabled = await ReminderGuardian.isBackgroundCatchUpEnabled();
    if (catchUpEnabled) {
      await ReminderGuardian.registerPeriodicTask();
    }
  } catch (_) {
    // Non-fatal on startup; reminder scheduling can retry when settings open.
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  ThemeSettings? preloadedTheme;
  try {
    final prefs = await SharedPreferences.getInstance();
    preloadedTheme = ThemeSettingsNotifier.readFromPrefs(prefs);
  } catch (_) {
    preloadedTheme = null;
  }

  runApp(
    ProviderScope(
      overrides: [
        if (preloadedTheme != null)
          preloadedThemeSettingsProvider.overrideWithValue(preloadedTheme),
      ],
      child: const AtenoApp(),
    ),
  );

  // Defer WorkManager setup until after runApp so Flutter draws frame 1
  // immediately behind the aligned native splash window.
  unawaited(_initBackgroundReminders());
}
