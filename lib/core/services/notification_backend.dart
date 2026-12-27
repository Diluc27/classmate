import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../utils/constants.dart';

/// Thin seam around [FlutterLocalNotificationsPlugin] and the platform
/// permission APIs.
///
/// Production code uses [FlutterNotificationBackend]. Unit tests inject a fake
/// implementation so notification scheduling/cancellation can be verified
/// without touching a platform channel.
abstract class NotificationBackend {
  Future<void> initialize();

  Future<bool> requestPermission();

  Future<bool> canScheduleExactAlarms();

  Future<void> requestExactAlarmPermission();

  Future<bool> canScheduleExactNotifications();

  Future<bool> isExactRemindersEnabled();

  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledAt,
    required AndroidScheduleMode scheduleMode,
  });

  Future<void> cancel(int id);

  Future<void> cancelAll();

  Future<void> show({
    required int id,
    required String title,
    required String body,
  });

  AndroidFlutterLocalNotificationsPlugin? resolveAndroidPlugin();
}

/// Real backend backing [NotificationBackend] with the notifications plugin.
class FlutterNotificationBackend implements NotificationBackend {
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  static const _channelId = 'classmate_deadlines';
  static const _channelName = 'Deadline Reminders';

  @override
  Future<void> initialize() async {
    if (_initialized) return;
    tz_data.initializeTimeZones();
    const androidSettings = AndroidInitializationSettings('ic_stat_ateno');
    const settings = InitializationSettings(android: androidSettings);
    await _plugin.initialize(
      settings,
      onDidReceiveNotificationResponse: (response) {
        debugPrint(
          '[NotificationService] Notification tapped: ${response.payload}',
        );
      },
    );
    _initialized = true;
  }

  @override
  Future<bool> requestPermission() async {
    if (!Platform.isAndroid) return true;

    final androidImpl = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (androidImpl == null) return true;

    final granted = await androidImpl.requestNotificationsPermission();
    final result = granted ?? false;

    debugPrint('[NotificationService] Permission request result: $result');
    return result;
  }

  @override
  Future<bool> canScheduleExactAlarms() async {
    if (!Platform.isAndroid) return false;
    try {
      const channel = MethodChannel('com.ateno.app/alarm');
      final result = await channel.invokeMethod<bool>('canScheduleExactAlarms');
      return result ?? false;
    } catch (e) {
      debugPrint('[NotificationService] canScheduleExactAlarms error: $e');
      return false;
    }
  }

  @override
  Future<void> requestExactAlarmPermission() async {
    if (!Platform.isAndroid) return;
    try {
      const channel = MethodChannel('com.ateno.app/alarm');
      await channel.invokeMethod('requestExactAlarmPermission');
    } catch (e) {
      debugPrint('[NotificationService] requestExactAlarmPermission error: $e');
    }
  }

  @override
  Future<bool> canScheduleExactNotifications() async {
    final androidImpl = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    return await androidImpl?.canScheduleExactNotifications() ?? false;
  }

  @override
  Future<bool> isExactRemindersEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(prefExactReminders) ?? false;
  }

  AndroidNotificationDetails get _androidDetails => AndroidNotificationDetails(
    _channelId,
    _channelName,
    channelDescription: 'Reminders for upcoming deadlines',
    icon: 'ic_stat_ateno',
    importance: Importance.high,
    priority: Priority.high,
  );

  @override
  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledAt,
    required AndroidScheduleMode scheduleMode,
  }) async {
    final tzTarget = tz.TZDateTime.from(scheduledAt.toUtc(), tz.UTC);
    await _plugin.zonedSchedule(
      id,
      title,
      body,
      tzTarget,
      NotificationDetails(android: _androidDetails),
      androidScheduleMode: scheduleMode,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
  }

  @override
  Future<void> cancel(int id) => _plugin.cancel(id);

  @override
  Future<void> cancelAll() => _plugin.cancelAll();

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
  }) {
    return _plugin.show(
      id,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription: 'Reminders for upcoming deadlines',
          icon: 'ic_stat_ateno',
          importance: Importance.high,
          priority: Priority.high,
          playSound: true,
        ),
      ),
    );
  }

  @override
  AndroidFlutterLocalNotificationsPlugin? resolveAndroidPlugin() {
    return _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
  }
}
