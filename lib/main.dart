import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:workmanager/workmanager.dart';

import 'app.dart';
import 'core/services/reminder_guardian.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Paint the first frame immediately; background init must not delay startup.
  runApp(const ProviderScope(child: AtenoApp()));

  unawaited(_initBackgroundTasks());
}

Future<void> _initBackgroundTasks() async {
  try {
    // Initialize WorkManager background task dispatcher
    await Workmanager().initialize(callbackDispatcher);

    // Cancel old WorkManager task once if migrating from pre-rename build
    await ReminderGuardian.cancelOldPeriodicTaskOnce();

    // Register periodic guardian if background catch-up is enabled (ON by default)
    final catchUpEnabled = await ReminderGuardian.isBackgroundCatchUpEnabled();
    if (catchUpEnabled) {
      await ReminderGuardian.registerPeriodicTask();
    }
  } catch (e) {
    debugPrint('[main] Background task init failed: $e');
  }
}
