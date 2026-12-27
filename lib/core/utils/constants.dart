import 'package:flutter/material.dart';

// SharedPreferences keys
const String prefUserName = 'user_name';
const String prefSemesterStart = 'semester_start';
const String prefSemesterEnd = 'semester_end';
const String prefDefaultTargetPercent = 'default_target_percent';
const String prefAllowPreMarking = 'allow_pre_marking';
const String prefThemeMode = 'theme_mode';
const String prefAccentPalette = 'accent_palette';
const String prefUseDynamicColor = 'use_dynamic_color';
const String prefCornerStyle = 'corner_style';
const String prefCardStyle = 'card_style';
const String prefDensity = 'ui_density';
const String prefMotionMode = 'motion_mode';
const String prefExactReminders = 'exact_reminders';
const String prefBackgroundCatchUp = 'background_catch_up';
const String prefShowTestReminderButton = 'show_test_reminder_button';
const String prefOldWorkManagerCancelled = 'old_workmanager_cancelled';
const String prefUpdateIncludePrereleases = 'update_include_prereleases';
const String prefUpdateLastCheckMs = 'update_last_check_ms';
const String prefUpdateDismissedTag = 'update_dismissed_tag';
const String prefUpdateLastInstalledTag = 'update_last_installed_tag';
const String prefStreakLastActiveDay = 'streak_last_active_day';
const String prefStreakCurrent = 'streak_current';
const String prefStreakLongest = 'streak_longest';

// Default values
const int defaultTargetPercent = 75;
const bool defaultAllowPreMarking = true;

// Session status constants
const String sessionStatusPresent = 'present';
const String sessionStatusAbsent = 'absent';
const String sessionStatusCancelled = 'cancelled';

// Deadline types
const List<String> deadlineTypes = [
  'assignment',
  'exam',
  'viva',
  'practical',
  'test',
  'project',
  'other',
];

// Subject color palette (8 presets)
const List<Color> subjectColors = [
  Color(0xFF2563EB), // blue
  Color(0xFF7C3AED), // violet
  Color(0xFFDB2777), // pink
  Color(0xFFEA580C), // orange
  Color(0xFF16A34A), // green
  Color(0xFF0891B2), // cyan
  Color(0xFFCA8A04), // yellow
  Color(0xFF6B7280), // grey
];

// Form mode for add/edit screens
enum FormMode { add, edit }
