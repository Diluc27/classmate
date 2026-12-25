import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards against regression of the scheduled-notification failure: the app
/// manifest must declare the flutter_local_notifications receivers, because
/// since v16 the plugin only ships POST_NOTIFICATIONS/VIBRATE in its own
/// manifest and relies on the app to register the broadcast receivers.
///
/// Source: flutter_local_notifications 17.2.4 README, "Android setup".
void main() {
  final manifest = File('android/app/src/main/AndroidManifest.xml');
  final manifestText = manifest.readAsStringSync();

  test('manifest declares ScheduledNotificationReceiver', () {
    expect(
      manifestText,
      contains(
        'com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver',
      ),
      reason:
          'Without this receiver, scheduled alarms fire but no notification '
          'is shown (broadcast has no target).',
    );
  });

  test('manifest declares ScheduledNotificationBootReceiver', () {
    expect(
      manifestText,
      contains(
        'com.dexterous.flutterlocalnotifications'
        '.ScheduledNotificationBootReceiver',
      ),
    );
  });

  test('boot receiver handles reboot and package-replaced actions', () {
    expect(manifestText, contains('android.intent.action.BOOT_COMPLETED'));
    expect(manifestText, contains('android.intent.action.MY_PACKAGE_REPLACED'));
    expect(manifestText, contains('android.intent.action.QUICKBOOT_POWERON'));
    expect(
      manifestText,
      contains('com.htc.intent.action.QUICKBOOT_POWERON'),
    );
  });

  test('manifest declares ActionBroadcastReceiver', () {
    expect(
      manifestText,
      contains(
        'com.dexterous.flutterlocalnotifications.ActionBroadcastReceiver',
      ),
      reason: 'Needed for notification action buttons.',
    );
  });

  test('all three receivers are non-exported', () {
    final receiverLines = manifestText
        .split('\n')
        .where((line) => line.contains('flutterlocalnotifications.'))
        .toList();
    expect(receiverLines, isNotEmpty);
    for (final line in receiverLines.where((l) => l.contains('<receiver'))) {
      expect(
        line,
        contains('android:exported="false"'),
        reason: 'Receivers must not be exported: $line',
      );
    }
  });
}
