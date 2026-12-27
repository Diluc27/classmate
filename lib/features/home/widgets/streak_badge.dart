// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/streak_provider.dart';
import '../../../core/providers/user_provider.dart';
import '../../../core/services/streak_service.dart';
import '../../../shared/theme/ateno_tokens.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/theme/theme_settings.dart';

/// Compact top-right badge showing the current daily streak.
///
/// Procedural Flutter fallback for the Rive concept (no `.riv` asset or rive
/// dependency is bundled), with a single one-shot entrance animation that
/// respects the app/system motion preference.
class StreakBadge extends ConsumerWidget {
  const StreakBadge({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final streak = ref.watch(streakProvider).valueOrNull;
    if (streak == null) return const SizedBox.shrink();

    final motion = AtenoMotionTokens.resolveEffective(context);
    final duration = switch (motion) {
      MotionPreference.off => Duration.zero,
      MotionPreference.reduced => const Duration(milliseconds: 150),
      MotionPreference.full => const Duration(milliseconds: 650),
    };

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(
        button: true,
        label: 'Daily streak: ${streak.current} days',
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.7, end: 1.0),
          duration: duration,
          curve: Curves.easeOutBack,
          builder: (context, value, child) {
            final opacity = ((value - 0.7) / 0.3).clamp(0.0, 1.0);
            return Opacity(
              opacity: opacity,
              child: Transform.scale(scale: value, child: child),
            );
          },
          child: Material(
            color: AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: const Key('streak_badge'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => _showProfileSheet(context, streak),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const _FlameIcon(size: 18, color: Color(0xFFFF7A1A)),
                    const SizedBox(width: 4),
                    Text(
                      '${streak.current}',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showProfileSheet(BuildContext context, StreakData streak) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppColors.surfaceCard,
      builder: (sheetContext) => Consumer(
        builder: (context, ref, _) {
          final name =
              ref.watch(userNameProvider).valueOrNull ?? defaultUserName;
          final initial = name.trim().isEmpty
              ? '?'
              : name.trim().substring(0, 1).toUpperCase();
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundColor: AppColors.primary.withValues(
                          alpha: 0.15,
                        ),
                        child: Text(
                          initial,
                          style: TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Ateno profile',
                            style: TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 12,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: _StatTile(
                          label: 'Current streak',
                          value: '${streak.current}',
                          suffix: streak.current == 1 ? 'day' : 'days',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _StatTile(
                          label: 'Longest streak',
                          value: '${streak.longest}',
                          suffix: streak.longest == 1 ? 'day' : 'days',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'You showed up today. Come back tomorrow to keep it going.',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 13,
                      color: AppColors.textMuted,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.suffix,
  });

  final String label;
  final String value;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                suffix,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FlameIcon extends StatelessWidget {
  const _FlameIcon({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size),
      painter: _FlamePainter(color: color),
    );
  }
}

class _FlamePainter extends CustomPainter {
  const _FlamePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final outer = Path()
      ..moveTo(w * 0.52, h * 0.02)
      ..cubicTo(w * 0.56, h * 0.22, w * 0.78, h * 0.34, w * 0.82, h * 0.58)
      ..cubicTo(w * 0.86, h * 0.82, w * 0.70, h * 0.99, w * 0.50, h * 0.99)
      ..cubicTo(w * 0.30, h * 0.99, w * 0.14, h * 0.84, w * 0.18, h * 0.62)
      ..cubicTo(w * 0.21, h * 0.46, w * 0.34, h * 0.40, w * 0.36, h * 0.22)
      ..cubicTo(w * 0.42, h * 0.30, w * 0.46, h * 0.28, w * 0.52, h * 0.02)
      ..close();
    final outerPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [color.withValues(alpha: 0.92), color],
      ).createShader(Offset.zero & size);
    canvas.drawPath(outer, outerPaint);

    final inner = Path()
      ..moveTo(w * 0.52, h * 0.48)
      ..cubicTo(w * 0.58, h * 0.56, w * 0.66, h * 0.66, w * 0.64, h * 0.78)
      ..cubicTo(w * 0.62, h * 0.90, w * 0.56, h * 0.94, w * 0.50, h * 0.94)
      ..cubicTo(w * 0.42, h * 0.94, w * 0.36, h * 0.86, w * 0.38, h * 0.76)
      ..cubicTo(w * 0.40, h * 0.68, w * 0.48, h * 0.60, w * 0.52, h * 0.48)
      ..close();
    canvas.drawPath(inner, Paint()..color = const Color(0xFFFFE082));
  }

  @override
  bool shouldRepaint(covariant _FlamePainter oldDelegate) =>
      oldDelegate.color != color;
}
