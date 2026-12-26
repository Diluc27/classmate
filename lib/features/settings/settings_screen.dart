import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/app_update/app_update.dart';
import '../../core/app_update/app_update_host.dart';
import '../../core/services/android_share_service.dart';
import '../../core/services/notification_service.dart';
import '../../core/services/reminder_guardian.dart';
import '../../core/providers/theme_provider.dart';
import '../../core/utils/navigation.dart';
import '../../features/debug/design_gallery_screen.dart';
import '../../shared/theme/app_colors.dart';
import '../../shared/theme/ateno_tokens.dart';
import '../../core/utils/constants.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/session_generator.dart';
import '../../core/database/app_database.dart';
import '../../core/database/daos/subject_dao.dart';
import '../../core/database/daos/slot_dao.dart';
import '../../core/database/daos/session_dao.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  /// Pure helper to decide whether the test reminder button should be shown.
  /// Defaults to true (ON) when [storedValue] is null.
  static bool shouldShowTestReminderButton(bool? storedValue) {
    return storedValue ?? true;
  }

  /// Read the stored test reminder button preference from SharedPreferences.
  /// Defaults to true if no preference is stored.
  static Future<bool> isTestReminderButtonEnabled({
    SharedPreferences? prefs,
  }) async {
    final p = prefs ?? await SharedPreferences.getInstance();
    return shouldShowTestReminderButton(p.getBool(prefShowTestReminderButton));
  }

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen>
    with WidgetsBindingObserver {
  DateTime? _semesterStart;
  DateTime? _semesterEnd;
  double _defaultTarget = defaultTargetPercent.toDouble();
  String _collegeName = '';
  int _lectureDuration = 50;
  TimeOfDay _firstLectureStart = const TimeOfDay(hour: 10, minute: 0);
  TimeOfDay? _breakStart = const TimeOfDay(hour: 12, minute: 30);
  TimeOfDay? _breakEnd = const TimeOfDay(hour: 13, minute: 0);
  bool? _notificationGranted;
  bool _exactReminders = false;
  bool _backgroundCatchUp = true;
  bool _showTestReminderButton = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadSettings();
    _loadLectureConfig();
    _checkNotificationPermission();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          ref
              .read(appUpdateControllerProvider.notifier)
              .loadInstalledInfoOnly(),
        );
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshNotificationPermission();
    }
  }

  Future<void> _refreshNotificationPermission() async {
    if (!Platform.isAndroid) return;
    final ns = NotificationService();
    await ns.init();
    final plugin = ns.resolveAndroidPlugin();
    final granted = await plugin?.areNotificationsEnabled() ?? false;
    if (mounted) setState(() => _notificationGranted = granted);
  }

  Future<void> _checkNotificationPermission() async {
    if (!Platform.isAndroid) return;
    final ns = NotificationService();
    await ns.init();
    final granted = await ns.requestPermission();
    if (mounted) setState(() => _notificationGranted = granted);
  }

  Future<void> _sendTestNotification() async {
    final ns = NotificationService();
    final sent = await ns.showTestNotification();
    if (!mounted) return;
    if (sent) {
      setState(() => _notificationGranted = true);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Test notification sent — check your notification shade',
            ),
            duration: Duration(seconds: 3),
          ),
        );
    } else {
      await _refreshNotificationPermission();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Notification permission denied — enable in system settings',
            ),
            duration: Duration(seconds: 4),
          ),
        );
    }
  }

  Future<void> _checkExactAlarmStatus() async {
    if (!Platform.isAndroid) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Exact alarms: not applicable (iOS)')),
        );
      return;
    }
    try {
      final ns = NotificationService();
      await ns.init();
      final plugin = ns.resolveAndroidPlugin();
      final canExact = await plugin?.canScheduleExactNotifications() ?? false;
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      if (canExact) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Exact alarms: GRANTED — reminders will fire on time',
            ),
            backgroundColor: Color(0xFF2E7D32),
            duration: Duration(seconds: 4),
          ),
        );
      } else {
        messenger.showSnackBar(
          SnackBar(
            content: const Text(
              'Exact alarms: DENIED — reminders may be delayed. Tap to open settings',
            ),
            backgroundColor: const Color(0xFFC62828),
            duration: const Duration(seconds: 6),
            persist: false,
            action: SnackBarAction(
              label: 'Open Settings',
              textColor: Colors.white,
              onPressed: () async {
                final ns = NotificationService();
                await ns.requestExactAlarmPermission();
              },
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Error checking alarm status: $e')),
        );
    }
  }

  Future<void> _sendTestReminder() async {
    try {
      final ns = NotificationService();
      await ns.init();
      final plugin = ns.resolveAndroidPlugin();

      // Determine schedule mode based on user setting and system permission
      final mode = await ns.resolveScheduleMode();

      // Schedule 1 minute from now
      final now = DateTime.now();
      final target = now.add(const Duration(minutes: 1));
      final tzTarget = tz.TZDateTime.from(target.toUtc(), tz.UTC);

      final androidDetails = AndroidNotificationDetails(
        'classmate_deadlines',
        'Deadline Reminders',
        channelDescription: 'Reminders for upcoming deadlines',
        importance: Importance.high,
        priority: Priority.high,
        playSound: true,
      );

      // AndroidFlutterLocalNotificationsPlugin.zonedSchedule uses
      // AndroidNotificationDetails and 'scheduleMode' (not 'androidScheduleMode')
      await plugin?.zonedSchedule(
        -2, // test reminder ID
        'Test Reminder',
        'This is a 1-minute test reminder',
        tzTarget,
        androidDetails,
        scheduleMode: mode,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Test reminder scheduled for ${target.hour}:${target.minute.toString().padLeft(2, '0')} '
            '(1 min) — mode: ${mode.name}',
          ),
          duration: const Duration(seconds: 5),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to schedule test reminder: $e')),
      );
    }
  }

  Future<void> _runGuardianCheck() async {
    if (!mounted) return;
    final db = ref.read(databaseProvider);
    try {
      await checkAndFireDueReminders(db);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Guardian check complete — due reminders fired'),
          backgroundColor: Color(0xFF2E7D32),
          duration: Duration(seconds: 3),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Guardian check error: $e')));
    }
  }

  Future<void> _requestNotificationPermission() async {
    if (!Platform.isAndroid) return;
    final ns = NotificationService();
    await ns.init();
    final granted = await ns.requestPermission();
    if (mounted) setState(() => _notificationGranted = granted);
    if (!granted && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Notification permission denied — enable in app settings',
          ),
        ),
      );
    }
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final start = prefs.getString(prefSemesterStart);
    final end = prefs.getString(prefSemesterEnd);
    final target = prefs.getInt(prefDefaultTargetPercent);
    final exact = prefs.getBool(prefExactReminders) ?? false;
    final catchUp = await ReminderGuardian.isBackgroundCatchUpEnabled(
      prefs: prefs,
    );
    final showTestReminder = await SettingsScreen.isTestReminderButtonEnabled(
      prefs: prefs,
    );
    if (mounted) {
      setState(() {
        if (start != null) _semesterStart = DateTime.tryParse(start);
        if (end != null) _semesterEnd = DateTime.tryParse(end);
        if (target != null) _defaultTarget = target.toDouble();
        _exactReminders = exact;
        _backgroundCatchUp = catchUp;
        _showTestReminderButton = showTestReminder;
      });
    }
  }

  Future<void> _onShowTestReminderButtonChanged(bool value) async {
    setState(() => _showTestReminderButton = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefShowTestReminderButton, value);
  }

  Future<void> _onBackgroundCatchUpChanged(bool value) async {
    setState(() => _backgroundCatchUp = value);
    await ReminderGuardian.setBackgroundCatchUp(value);
  }

  Future<void> _onExactRemindersChanged(bool value) async {
    if (!value) {
      setState(() => _exactReminders = false);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefExactReminders, false);
      await _rescheduleReminders();
      return;
    }

    final ns = NotificationService();
    await ns.init();
    bool canExact = await ns.canScheduleExactAlarms();

    if (!canExact) {
      await ns.requestExactAlarmPermission();
      canExact = await ns.canScheduleExactAlarms();
    }

    if (!canExact) {
      if (mounted) {
        setState(() => _exactReminders = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Exact alarm permission not granted'),
            duration: Duration(seconds: 4),
          ),
        );
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefExactReminders, false);
      return;
    }

    if (mounted) {
      setState(() => _exactReminders = true);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefExactReminders, true);
    await _rescheduleReminders();
  }

  Future<void> _rescheduleReminders() async {
    try {
      final db = ref.read(databaseProvider);
      final deadlines = await db.deadlineDao.getDeadlinesWithReminders();
      final ns = NotificationService();
      await ns.init();
      await ns.rescheduleAll(deadlines);
    } catch (e) {
      debugPrint('[SettingsScreen] Reschedule error: $e');
    }
  }

  Future<void> _loadLectureConfig() async {
    final db = ref.read(databaseProvider);
    final config = await db.lectureConfigDao.getConfig();
    if (config != null && mounted) {
      setState(() {
        _collegeName = config.collegeName ?? '';
        _lectureDuration = config.lectureDurationMins;
        _firstLectureStart = _parseTime(config.firstLectureStart);
        _breakStart = _parseTime(config.breakStart);
        _breakEnd = _parseTime(config.breakEnd);
      });
    }
  }

  TimeOfDay _parseTime(String hhmm) {
    final parts = hhmm.split(':');
    return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
  }

  Future<void> _saveSemesterDates() async {
    final prefs = await SharedPreferences.getInstance();
    if (_semesterStart != null) {
      await prefs.setString(
        prefSemesterStart,
        _semesterStart!.toIso8601String(),
      );
    }
    if (_semesterEnd != null) {
      await prefs.setString(prefSemesterEnd, _semesterEnd!.toIso8601String());
    }

    if (_semesterStart != null && _semesterEnd != null) {
      final db = ref.read(databaseProvider);
      final generator = SessionGeneratorService(db);
      final count = await generator.generateSessions(
        semesterStart: _semesterStart!,
        semesterEnd: _semesterEnd!,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Generated $count class sessions')),
        );
      }
    }
  }

  Future<void> _saveTarget() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(prefDefaultTargetPercent, _defaultTarget.round());
  }

  Future<void> _saveLectureConfig() async {
    final db = ref.read(databaseProvider);
    await db.lectureConfigDao.upsertConfig(
      LectureScheduleConfigCompanion(
        id: const Value(1),
        collegeName: Value(_collegeName.isEmpty ? null : _collegeName),
        lectureDurationMins: Value(_lectureDuration),
        firstLectureStart: Value(
          '${_firstLectureStart.hour.toString().padLeft(2, '0')}:${_firstLectureStart.minute.toString().padLeft(2, '0')}',
        ),
        breakStart: Value(
          '${_breakStart!.hour.toString().padLeft(2, '0')}:${_breakStart!.minute.toString().padLeft(2, '0')}',
        ),
        breakEnd: Value(
          '${_breakEnd!.hour.toString().padLeft(2, '0')}:${_breakEnd!.minute.toString().padLeft(2, '0')}',
        ),
      ),
    );
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Lecture schedule saved')));
    }
  }

  Future<void> _selectThemeMode() async {
    final currentThemeMode = ref.read(themeModeProvider);
    final selected = await showModalBottomSheet<AppThemePreference>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: AppThemePreference.values.map((mode) {
            final isSelected = mode == currentThemeMode;
            return ListTile(
              title: Text(themeModeLabel(mode)),
              trailing: isSelected ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(context, mode),
            );
          }).toList(),
        ),
      ),
    );

    if (selected == null) return;
    await ref.read(themeModeProvider.notifier).setThemeMode(selected);
  }

  Future<void> _selectMotionPreference() async {
    final currentMotion = ref.read(themeSettingsProvider).motion;
    final selected = await showModalBottomSheet<MotionPreference>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: MotionPreference.values.map((mode) {
            final isSelected = mode == currentMotion;
            return ListTile(
              title: Text(motionPreferenceLabel(mode)),
              trailing: isSelected ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(context, mode),
            );
          }).toList(),
        ),
      ),
    );

    if (selected == null) return;
    await ref.read(themeSettingsProvider.notifier).setMotion(selected);
  }

  Future<void> _checkForUpdates() async {
    final updateStateBefore = ref.read(appUpdateControllerProvider);
    final controller = ref.read(appUpdateControllerProvider.notifier);
    if (updateStateBefore.hasActiveUpdateFlow) {
      controller.showPendingDialog();
      return;
    }
    final result = await controller.checkForUpdates(manual: true);
    if (!mounted) return;
    final updateState = ref.read(appUpdateControllerProvider);
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    if (result != null && result.decision == AppUpdateDecision.none) {
      final latest = updateState.latestCheckedManifest?.displayVersion;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            latest != null
                ? 'You are on the latest version (checked: $latest).'
                : 'You are on the latest version.',
          ),
        ),
      );
    } else if (updateState.status == AppUpdateCheckStatus.error) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            updateState.errorMessage ?? 'Could not check for updates.',
          ),
          action: SnackBarAction(
            label: 'Retry',
            onPressed: () {
              unawaited(_checkForUpdates());
            },
          ),
        ),
      );
    }
  }

  String _formatInstalledVersion(InstalledAppInfo? installed) {
    final String version = installed?.versionName ?? '1.0.0';
    final int code = installed?.versionCode ?? 1;
    final String? commit = ref.read(appUpdateConfigProvider).buildCommit;
    if (commit != null && commit.isNotEmpty) {
      return 'v$version (build $code · $commit)';
    }
    return 'v$version (build $code)';
  }

  String _buildUpdateSubtitle(AppUpdateControllerState updateState) {
    final String base = _formatInstalledVersion(updateState.installed);
    if (updateState.phase == AppUpdatePhase.downloading) {
      final int? total =
          updateState.totalBytes ??
          updateState.pendingResult?.manifest?.sizeBytes;
      if (total != null && total > 0) {
        final int pct = ((updateState.receivedBytes / total) * 100)
            .clamp(0, 100)
            .round();
        return '$base · Downloading update… $pct%';
      }
      return '$base · Downloading update…';
    }
    if (updateState.phase == AppUpdatePhase.verifying) {
      return '$base · Verifying update…';
    }
    if (updateState.phase == AppUpdatePhase.permissionRequired ||
        updateState.phase == AppUpdatePhase.readyToInstall ||
        updateState.phase == AppUpdatePhase.installCancelled) {
      final ver =
          updateState.pendingResult?.manifest?.displayVersion ?? 'update';
      return '$base · Ready to install $ver';
    }
    return switch (updateState.status) {
      AppUpdateCheckStatus.checking => '$base · Checking GitHub Releases…',
      AppUpdateCheckStatus.upToDate =>
        updateState.latestCheckedManifest != null
            ? '$base · Up to date (${updateState.latestCheckedManifest!.displayVersion})'
            : '$base · Up to date',
      AppUpdateCheckStatus.updateAvailable =>
        updateState.pendingResult?.manifest != null
            ? '$base · Update available: ${updateState.pendingResult!.manifest!.displayVersion}'
            : '$base · Update available',
      AppUpdateCheckStatus.error =>
        '$base · ${updateState.errorMessage ?? 'Check failed'}',
      AppUpdateCheckStatus.idle => '$base · Tap to check for updates',
    };
  }

  Future<void> _importData() async {
    // Read JSON from clipboard
    final clipboardData = await Clipboard.getData(Clipboard.kTextPlain);
    if (clipboardData == null ||
        clipboardData.text == null ||
        clipboardData.text!.trim().isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Nothing to import — copy exported JSON first'),
          ),
        );
      }
      return;
    }

    final raw = clipboardData.text!.trim();
    Map<String, dynamic> json;
    try {
      json = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Invalid JSON — check clipboard content'),
          ),
        );
      }
      return;
    }

    final db = ref.read(databaseProvider);

    if (!mounted) return;

    // Confirm with user
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import Data'),
        content: const Text(
          'This will add all subjects, timetable slots, and sessions '
          'from the clipboard. Existing subjects with the same name '
          'will be reused.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    // Parse & import subjects
    final subjectDao = SubjectDao(db);
    final subjectsJson = json['subjects'] as List<dynamic>? ?? [];
    final subjectNameToId = <String, int>{};

    for (final sJson in subjectsJson) {
      final name = sJson['name'] as String? ?? '';
      if (name.isEmpty) continue;

      // Check if subject already exists
      final existing = await subjectDao.getAllSubjects();
      final match = existing
          .where((s) => s.name.toLowerCase() == name.toLowerCase())
          .firstOrNull;

      if (match != null) {
        subjectNameToId[name.toLowerCase()] = match.id;
      } else {
        final inserted = await subjectDao.insertSubject(
          SubjectsCompanion(
            name: Value(name),
            colorHex: Value(sJson['colorHex'] as String? ?? '#4A90D9'),
            targetPercent: Value(sJson['targetPercent'] as int? ?? 75),
          ),
        );
        subjectNameToId[name.toLowerCase()] = inserted.id;
      }
    }

    // Parse & import timetable slots
    final slotDao = SlotDao(db);
    var slotsImported = 0;
    final slotsJson = json['timetableSlots'] as List<dynamic>? ?? [];
    for (final slJson in slotsJson) {
      final subjectName = (slJson['subject'] as String? ?? '').toLowerCase();
      final subjectId = subjectNameToId[subjectName];
      if (subjectId == null) continue;

      final weekday = slJson['weekday'] as int?;
      if (weekday == null || weekday < 1 || weekday > 7) continue;

      final startTime = slJson['startTime'] as String? ?? '00:00';
      final endTime = slJson['endTime'] as String? ?? '00:00';

      // Skip if conflicting slot already exists
      final hasConflict = await slotDao.hasConflict(
        weekday,
        startTime,
        endTime,
      );
      if (hasConflict) continue;

      await slotDao.insertSlot(
        TimetableSlotsCompanion(
          subjectId: Value(subjectId),
          weekday: Value(weekday),
          startTime: Value(startTime),
          endTime: Value(endTime),
          room: Value(slJson['room'] as String?),
        ),
      );
      slotsImported++;
    }

    // Parse & import sessions
    final sessionDao = SessionDao(db);
    final sessionsJson = json['sessions'] as List<dynamic>? ?? [];
    var sessionsImported = 0;

    for (final sJson in sessionsJson) {
      final subjectName = (sJson['subject'] as String? ?? '').toLowerCase();
      final subjectId = subjectNameToId[subjectName];
      if (subjectId == null) continue;

      final dateStr = sJson['date'] as String?;
      if (dateStr == null) continue;
      final date = DateTime.tryParse(dateStr);
      if (date == null) continue;

      await sessionDao.insertSession(
        ClassSessionsCompanion(
          subjectId: Value(subjectId),
          date: Value(date),
          startTime: Value(sJson['startTime'] as String? ?? '00:00'),
          endTime: Value(sJson['endTime'] as String? ?? '00:00'),
          status: Value(sJson['status'] as String? ?? 'absent'),
        ),
      );
      sessionsImported++;
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported ${subjectsJson.length} subject(s), '
            '$slotsImported slot(s), and $sessionsImported session(s)',
          ),
        ),
      );
    }
  }

  Future<void> _clearAllData() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear All Data?'),
        content: const Text(
          'This will permanently delete ALL subjects, deadlines, timetable slots, '
          'class sessions, and reset all settings. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete Everything'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    // Clear database
    final db = ref.read(databaseProvider);
    await db.clearAllData();

    // Reset SharedPreferences
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(prefUserName);
    await prefs.remove(prefSemesterStart);
    await prefs.remove(prefSemesterEnd);
    await prefs.remove(prefDefaultTargetPercent);
    await prefs.remove(prefAllowPreMarking);
    await prefs.remove(prefThemeMode);
    await prefs.remove(prefAccentPalette);
    await prefs.remove(prefUseDynamicColor);
    await prefs.remove(prefCornerStyle);
    await prefs.remove(prefCardStyle);
    await prefs.remove(prefDensity);
    await prefs.remove(prefMotionMode);
    await prefs.remove(prefUpdateIncludePrereleases);
    await prefs.remove(prefUpdateLastCheckMs);
    await prefs.remove(prefUpdateDismissedTag);
    await prefs.remove(prefUpdateLastInstalledTag);

    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('All data cleared.')));

    // Pop back so user sees the empty app state
    Navigator.of(context).pop();
    ref.invalidate(databaseProvider);
    ref.invalidate(themeSettingsProvider);
    ref.invalidate(themeModeProvider);
    ref.invalidate(appUpdateControllerProvider);
  }

  Future<void> _exportData() async {
    try {
      final db = ref.read(databaseProvider);
      final subjects = await db.subjectDao.getAllSubjects();
      final allSessions = <Map<String, dynamic>>[];
      for (final s in subjects) {
        final sessions = await db.sessionDao.getSessionsBySubject(s.id);
        allSessions.addAll(
          sessions.map(
            (ss) => {
              'subject': s.name,
              'date': ss.date.toIso8601String(),
              'startTime': ss.startTime,
              'endTime': ss.endTime,
              'status': ss.status,
            },
          ),
        );
      }

      final export = jsonEncode({
        'exportDate': DateTime.now().toIso8601String(),
        'semesterStart': _semesterStart?.toIso8601String(),
        'semesterEnd': _semesterEnd?.toIso8601String(),
        'subjects': subjects
            .map(
              (s) => {
                'name': s.name,
                'targetPercent': s.targetPercent,
                'colorHex': s.colorHex,
              },
            )
            .toList(),
        'sessions': allSessions,
      });

      await AndroidShareService.shareText(
        text: export,
        subject: 'Ateno Data Export',
        title: 'Share Ateno Data Export',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Export error: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          // Semester section
          _SectionHeader(title: 'Semester'),
          _SettingTile(
            title: 'Start Date',
            subtitle: _semesterStart != null
                ? '${_semesterStart!.day}/${_semesterStart!.month}/${_semesterStart!.year}'
                : 'Not set',
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _semesterStart ?? DateTime.now(),
                firstDate: DateTime(2024),
                lastDate: DateTime(2030),
              );
              if (!context.mounted) return;
              if (picked != null) {
                setState(() => _semesterStart = picked);
                _saveSemesterDates();
              }
            },
          ),
          _SettingTile(
            title: 'End Date',
            subtitle: _semesterEnd != null
                ? '${_semesterEnd!.day}/${_semesterEnd!.month}/${_semesterEnd!.year}'
                : 'Not set',
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate:
                    _semesterEnd ??
                    DateTime.now().add(const Duration(days: 180)),
                firstDate: DateTime(2024),
                lastDate: DateTime(2030),
              );
              if (!context.mounted) return;
              if (picked != null) {
                if (_semesterStart != null &&
                    picked.isBefore(_semesterStart!)) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('End date must be after start date'),
                    ),
                  );
                  return;
                }
                setState(() => _semesterEnd = picked);
                _saveSemesterDates();
              }
            },
          ),

          const Divider(),

          // Attendance section
          _SectionHeader(title: 'Attendance'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Default Target %',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      '${_defaultTarget.round()}%',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _defaultTarget,
                  min: 50,
                  max: 100,
                  divisions: 10,
                  onChanged: (v) => setState(() => _defaultTarget = v),
                  onChangeEnd: (_) => _saveTarget(),
                ),
              ],
            ),
          ),

          const Divider(),

          // Lecture Schedule section
          _SectionHeader(title: 'Lecture Schedule'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  initialValue: _collegeName,
                  decoration: const InputDecoration(
                    labelText: 'College Name',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _collegeName = v),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Text(
                      'Duration (min): ',
                      style: TextStyle(fontSize: 14),
                    ),
                    SizedBox(
                      width: 80,
                      child: TextFormField(
                        initialValue: _lectureDuration.toString(),
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (v) => setState(() {
                          _lectureDuration = int.tryParse(v) ?? 50;
                        }),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _SettingTile(
                  title: 'First Lecture Start',
                  subtitle: _firstLectureStart.format(context),
                  onTap: () async {
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: _firstLectureStart,
                    );
                    if (picked != null) {
                      setState(() => _firstLectureStart = picked);
                    }
                  },
                ),
                _SettingTile(
                  title: 'Break Start',
                  subtitle: _breakStart?.format(context) ?? '—',
                  onTap: () async {
                    final picked = await showTimePicker(
                      context: context,
                      initialTime:
                          _breakStart ?? const TimeOfDay(hour: 12, minute: 0),
                    );
                    if (picked != null) setState(() => _breakStart = picked);
                  },
                ),
                _SettingTile(
                  title: 'Break End',
                  subtitle: _breakEnd?.format(context) ?? '—',
                  onTap: () async {
                    final picked = await showTimePicker(
                      context: context,
                      initialTime:
                          _breakEnd ?? const TimeOfDay(hour: 13, minute: 0),
                    );
                    if (picked != null) setState(() => _breakEnd = picked);
                  },
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _saveLectureConfig,
                    icon: const Icon(Icons.save),
                    label: const Text('Save Lecture Schedule'),
                  ),
                ),
              ],
            ),
          ),

          const Divider(),

          // App section
          _SectionHeader(title: 'App'),
          _SettingTile(
            title: 'Theme',
            subtitle: themeModeLabel(ref.watch(themeModeProvider)),
            trailing: const Icon(Icons.chevron_right),
            onTap: _selectThemeMode,
          ),
          _SettingTile(
            title: 'Motion',
            subtitle: motionPreferenceLabel(
              ref.watch(themeSettingsProvider).motion,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: _selectMotionPreference,
          ),
          if (kDebugMode)
            _SettingTile(
              title: 'Design Gallery (Debug)',
              subtitle: 'Preview components in Light, Dark, and AMOLED',
              trailing: const Icon(Icons.chevron_right),
              onTap: () => pushPage(context, const DesignGalleryScreen()),
            ),
          _SettingTile(
            title: 'Import Data',
            subtitle: 'Paste exported JSON from clipboard',
            trailing: const Icon(Icons.chevron_right),
            onTap: _importData,
          ),
          _SettingTile(
            title: 'Export Data',
            subtitle: 'Export all data as JSON',
            trailing: const Icon(Icons.chevron_right),
            onTap: _exportData,
          ),
          _SettingTile(
            title: 'Check for updates',
            subtitle: _buildUpdateSubtitle(
              ref.watch(appUpdateControllerProvider),
            ),
            trailing:
                ref.watch(appUpdateControllerProvider).status ==
                    AppUpdateCheckStatus.checking
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.chevron_right),
            onTap: _checkForUpdates,
          ),
          _SettingTile(
            title: 'Include prereleases',
            subtitle: 'Check master prerelease builds on GitHub',
            trailing: Switch(
              value: ref.watch(appUpdateControllerProvider).includePrereleases,
              onChanged: (v) => ref
                  .read(appUpdateControllerProvider.notifier)
                  .setIncludePrereleases(v),
            ),
            onTap: () {
              final current = ref
                  .read(appUpdateControllerProvider)
                  .includePrereleases;
              ref
                  .read(appUpdateControllerProvider.notifier)
                  .setIncludePrereleases(!current);
            },
          ),
          _SettingTile(
            title: 'About',
            subtitle:
                'Ateno ${_formatInstalledVersion(ref.watch(appUpdateControllerProvider).installed)}',
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              final installed = ref.read(appUpdateControllerProvider).installed;
              final ver = installed?.versionName ?? '1.0.0';
              final code = installed?.versionCode ?? 1;
              showAboutDialog(
                context: context,
                applicationName: 'Ateno',
                applicationVersion: '$ver (build $code)',
              );
            },
          ),

          const Divider(),

          // Notification section
          _SectionHeader(title: 'Notifications & Reminders'),
          _SettingTile(
            title: 'Notification Status',
            subtitle: _notificationGranted == null
                ? 'Checking...'
                : _notificationGranted!
                ? 'Notifications enabled'
                : 'Notifications disabled — tap to enable',
            trailing: Icon(
              _notificationGranted == true
                  ? Icons.notifications_active
                  : Icons.notifications_off,
              color: _notificationGranted == true
                  ? AppColors.success
                  : AppColors.danger,
            ),
            onTap: _notificationGranted == false
                ? _requestNotificationPermission
                : () {},
          ),
          _SettingTile(
            title: 'Reminder Default',
            subtitle: 'New deadlines default to 9:00 AM on weekdays',
            trailing: const Icon(Icons.access_time),
            onTap: () {},
          ),
          _SettingTile(
            title: 'Exact reminders',
            subtitle:
                'On means it rings at the exact minute but needs a system permission; off means it may arrive a few minutes late.',
            trailing: Switch(
              value: _exactReminders,
              onChanged: _onExactRemindersChanged,
            ),
            onTap: () => _onExactRemindersChanged(!_exactReminders),
          ),
          _SettingTile(
            title: 'Background catch-up',
            subtitle:
                'Re-checks reminders about every 15 minutes so they survive reboots and background kills',
            trailing: Switch(
              value: _backgroundCatchUp,
              onChanged: _onBackgroundCatchUpChanged,
            ),
            onTap: () => _onBackgroundCatchUpChanged(!_backgroundCatchUp),
          ),
          if (!_exactReminders && !_backgroundCatchUp)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: AppColors.warning,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Reminders may arrive late or be missed after a restart.',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13,
                        color: AppColors.warning,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          _SettingTile(
            title: 'Show test reminder button',
            subtitle: 'Display the 1-minute test reminder button below',
            trailing: Switch(
              value: _showTestReminderButton,
              onChanged: _onShowTestReminderButtonChanged,
            ),
            onTap: () =>
                _onShowTestReminderButtonChanged(!_showTestReminderButton),
          ),
          const SizedBox(height: 8),
          Center(
            child: SizedBox(
              width: 240,
              child: OutlinedButton.icon(
                onPressed: _sendTestNotification,
                icon: const Icon(Icons.notifications_outlined, size: 18),
                label: const Text('Send Test Notification'),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Center(
            child: SizedBox(
              width: 240,
              child: OutlinedButton.icon(
                onPressed: _checkExactAlarmStatus,
                icon: const Icon(Icons.alarm_outlined, size: 18),
                label: const Text('Check Exact Alarm Status'),
              ),
            ),
          ),
          if (_showTestReminderButton) ...[
            const SizedBox(height: 8),
            Center(
              child: SizedBox(
                width: 240,
                child: OutlinedButton.icon(
                  onPressed: _sendTestReminder,
                  icon: const Icon(Icons.timer_outlined, size: 18),
                  label: const Text('Send Test Reminder (1 min)'),
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Center(
            child: SizedBox(
              width: 240,
              child: OutlinedButton.icon(
                onPressed: _runGuardianCheck,
                icon: const Icon(Icons.shield_outlined, size: 18),
                label: const Text('Run Guardian Check Now'),
              ),
            ),
          ),
          const SizedBox(height: 4),

          const Divider(),

          // Danger zone
          _SectionHeader(title: 'Data'),
          _SettingTile(
            title: 'Clear All Data',
            subtitle:
                'Delete all subjects, deadlines, sessions, and reset settings',
            trailing: const Icon(Icons.delete_outline, color: Colors.redAccent),
            onTap: _clearAllData,
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;

  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    final tokens = AtenoTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 28, 16, 10),
      child: Row(
        children: [
          Container(
            width: 4,
            height: 14,
            decoration: BoxDecoration(
              color: tokens.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            title.toUpperCase(),
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: tokens.textMuted,
              letterSpacing: 1.2,
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback onTap;

  const _SettingTile({
    required this.title,
    required this.subtitle,
    this.trailing,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AtenoTokens.of(context);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      title: Text(
        title,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: tokens.textPrimary,
        ),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Text(
          subtitle,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 13,
            color: tokens.textMuted,
          ),
        ),
      ),
      trailing: trailing,
      onTap: onTap,
    );
  }
}
