import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/streak_service.dart';

/// Records today's app open and exposes the streak for the home badge.
final streakProvider = FutureProvider<StreakData>((ref) async {
  return StreakService.recordToday();
});
