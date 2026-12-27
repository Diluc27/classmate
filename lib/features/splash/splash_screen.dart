import 'dart:async';
import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_update/app_update_host.dart';
import '../../core/providers/theme_provider.dart';
import '../../shared/theme/app_colors.dart';
import '../../shared/theme/ateno_tokens.dart';

/// Cold-start (and optional Design Gallery preview) opening animation for Ateno.
///
/// Design & lifecycle contract:
/// - Matches the active [AtenoTokens] surface (`#F8FAFC` Light, `#0F172A` Dark,
///   `#000000` AMOLED) and accent palette from frame 1 so there is no white flash
///   or jump after the Android native splash window.
/// - Runs on cold start only (`initialLocation: '/splash'`); warm resume never
///   navigates back to `/splash`.
/// - Respects [ThemeSettings.motion] and OS reduce-motion / disable-animations
///   accessibility settings cleanly.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({
    super.key,
    this.isPreview = false,
    this.onCompleted,
    this.durationOverride,
  });

  /// When true (Design Gallery preview), shows a non-trapping close control
  /// and calls [onCompleted] instead of routing via `GoRouter`.
  final bool isPreview;

  /// Optional callback invoked when the opening animation completes.
  final VoidCallback? onCompleted;

  /// Optional duration override for testing.
  final Duration? durationOverride;

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  static const Duration _fullDuration = Duration(milliseconds: 1250);
  static const Duration _reducedDuration = Duration(milliseconds: 600);
  static const Duration _offDuration = Duration(milliseconds: 450);
  static const Duration _previewOffDuration = Duration(milliseconds: 450);

  late final AnimationController _controller;
  MotionPreference _effectiveMotion = MotionPreference.full;
  bool _hasStarted = false;
  bool _hasFinished = false;
  Timer? _previewOffTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _fullDuration);
    _controller.addStatusListener(_handleStatusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasStarted) return;
    _hasStarted = true;

    final userMotion = ref.read(themeSettingsProvider).motion;
    var resolved = AtenoMotionTokens.resolveEffective(
      context,
      overridePreference: userMotion,
    );
    final platformFeatures =
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures;
    if (resolved != MotionPreference.off &&
        (platformFeatures.reduceMotion || platformFeatures.disableAnimations)) {
      resolved = MotionPreference.reduced;
    }
    _effectiveMotion = resolved;

    if (resolved == MotionPreference.off) {
      // Setting value = 1.0 reports AnimationStatus.completed; detach the
      // listener so the static lockup stays for the minimum off duration
      // instead of finishing on the next frame.
      _controller.removeStatusListener(_handleStatusChanged);
      _controller.value = 1.0;
      // Motion "Off" disables animation, not the branded launch frame: keep
      // the static lockup visible briefly so cold start never flashes straight
      // to Home (which read as a missing opening animation on device).
      _previewOffTimer = Timer(
        widget.durationOverride ??
            (widget.isPreview ? _previewOffDuration : _offDuration),
        _finish,
      );
      return;
    }

    _controller.duration =
        widget.durationOverride ??
        (resolved == MotionPreference.reduced
            ? _reducedDuration
            : _fullDuration);
    _controller.forward(from: 0.0);
  }

  void _handleStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
    }
  }

  void _finish() {
    if (!mounted || _hasFinished) return;
    _hasFinished = true;
    final callback = widget.onCompleted;
    if (callback != null) {
      callback();
      return;
    }
    if (!widget.isPreview) {
      context.go('/home');
      ref
          .read(appUpdateControllerProvider.notifier)
          .markStartupAnimationCompleted();
    }
  }

  @override
  void dispose() {
    _previewOffTimer?.cancel();
    _controller.removeStatusListener(_handleStatusChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AtenoTokens.of(context);
    final isDark = tokens.mode != AppColorMode.light;
    final iconAsset = isDark
        ? 'assets/icon/icon_dark.png'
        : 'assets/icon/icon_light.png';
    final emphasizedDecel = tokens.motion.emphasizedDecelerate;
    final isReducedOrOff = _effectiveMotion != MotionPreference.full;

    return Scaffold(
      backgroundColor: tokens.surface,
      body: Semantics(
        label: widget.isPreview
            ? 'Ateno opening animation preview'
            : 'Ateno is loading',
        container: true,
        child: Stack(
          fit: StackFit.expand,
          children: [
            AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final double raw = isReducedOrOff
                    ? 1.0
                    : _controller.value.clamp(0.0, 1.0);

                // Under reduced/off motion, render the static lockup at full
                // clarity immediately without sliding, orbital rotation, or glow.
                final double ringProgress = isReducedOrOff
                    ? 1.0
                    : emphasizedDecel.transform(
                        ((raw - 0.06) / 0.56).clamp(0.0, 1.0),
                      );
                final double haloProgress = isReducedOrOff
                    ? 0.65
                    : Curves.easeOutCubic.transform(
                        (raw / 0.45).clamp(0.0, 1.0),
                      );
                final double settleBreath = isReducedOrOff
                    ? 0.0
                    : math.sin(((raw - 0.58) / 0.42).clamp(0.0, 1.0) * math.pi);
                final double emblemScale = isReducedOrOff
                    ? 1.0
                    : (0.94 +
                          0.06 *
                              emphasizedDecel.transform(
                                (raw / 0.36).clamp(0.0, 1.0),
                              ));
                final double emblemLift = isReducedOrOff
                    ? 0.0
                    : -8.0 *
                          emphasizedDecel.transform(
                            ((raw - 0.10) / 0.40).clamp(0.0, 1.0),
                          );
                final double wordmarkT = isReducedOrOff
                    ? (widget.isPreview ||
                              _effectiveMotion == MotionPreference.off
                          ? 1.0
                          : Curves.easeOut.transform(
                              (_controller.value / 0.85).clamp(0.0, 1.0),
                            ))
                    : emphasizedDecel.transform(
                        ((raw - 0.18) / 0.38).clamp(0.0, 1.0),
                      );
                final double ruleT = isReducedOrOff
                    ? 1.0
                    : emphasizedDecel.transform(
                        ((raw - 0.28) / 0.36).clamp(0.0, 1.0),
                      );
                final double subtitleT = isReducedOrOff
                    ? wordmarkT
                    : emphasizedDecel.transform(
                        ((raw - 0.32) / 0.36).clamp(0.0, 1.0),
                      );
                final double exitSettleScale = isReducedOrOff
                    ? 1.0
                    : (1.0 -
                          0.015 *
                              Curves.easeInOut.transform(
                                ((raw - 0.84) / 0.16).clamp(0.0, 1.0),
                              ));

                return Container(
                  color: tokens.surface,
                  child: SafeArea(
                    child: Center(
                      child: Transform.scale(
                        scale: exitSettleScale,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Transform.translate(
                              offset: Offset(0, emblemLift),
                              child: SizedBox(
                                width: 176,
                                height: 176,
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    ExcludeSemantics(
                                      child: RepaintBoundary(
                                        child: CustomPaint(
                                          size: const Size(176, 176),
                                          painter: AtenoOpeningPainter(
                                            primary: tokens.primary,
                                            accent: tokens.accent,
                                            borderSubtle: tokens.borderSubtle,
                                            isAmoled:
                                                tokens.mode ==
                                                AppColorMode.amoled,
                                            ringProgress: ringProgress,
                                            haloProgress: haloProgress,
                                            breath: settleBreath,
                                            showMotionFlourish: !isReducedOrOff,
                                          ),
                                        ),
                                      ),
                                    ),
                                    Transform.scale(
                                      scale: emblemScale,
                                      child: Container(
                                        width: 96,
                                        height: 96,
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            24,
                                          ),
                                          boxShadow:
                                              tokens.mode == AppColorMode.amoled
                                              ? null
                                              : [
                                                  BoxShadow(
                                                    color: tokens.primary
                                                        .withValues(
                                                          alpha: isDark
                                                              ? 0.24
                                                              : 0.14,
                                                        ),
                                                    blurRadius: 24,
                                                    offset: const Offset(0, 8),
                                                    spreadRadius: -4,
                                                  ),
                                                ],
                                        ),
                                        clipBehavior: Clip.antiAlias,
                                        child: Image.asset(
                                          iconAsset,
                                          width: 96,
                                          height: 96,
                                          fit: BoxFit.cover,
                                          excludeFromSemantics: true,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 18),
                            Transform.translate(
                              offset: Offset(
                                0,
                                isReducedOrOff ? 0 : (1.0 - wordmarkT) * 14.0,
                              ),
                              child: Opacity(
                                opacity: wordmarkT,
                                child: Text(
                                  'Ateno',
                                  style: tokens.typography.displayLarge
                                      .copyWith(
                                        fontSize: 32,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.6,
                                        color: tokens.textPrimary,
                                      ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            ExcludeSemantics(
                              child: Container(
                                width: 40 * ruleT,
                                height: 2.5,
                                decoration: BoxDecoration(
                                  gradient: tokens.primaryGradient,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Transform.translate(
                              offset: Offset(
                                0,
                                isReducedOrOff ? 0 : (1.0 - subtitleT) * 10.0,
                              ),
                              child: Opacity(
                                opacity: subtitleT,
                                child: Text(
                                  'YOUR STUDENT PLANNER',
                                  style: tokens.typography.labelSmall.copyWith(
                                    letterSpacing: 1.8,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.textMuted,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            if (widget.isPreview)
              Positioned(
                top: 12,
                right: 12,
                child: SafeArea(
                  child: IconButton(
                    tooltip: 'Close preview',
                    onPressed: _finish,
                    icon: Icon(
                      Icons.close_rounded,
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Renders Ateno's restrained ambient radial glow, architectural ring marks,
/// and sweeping orbital progress arc tuned to [AtenoTokens].
class AtenoOpeningPainter extends CustomPainter {
  const AtenoOpeningPainter({
    required this.primary,
    required this.accent,
    required this.borderSubtle,
    required this.isAmoled,
    required this.ringProgress,
    required this.haloProgress,
    required this.breath,
    required this.showMotionFlourish,
  });

  final Color primary;
  final Color accent;
  final Color borderSubtle;
  final bool isAmoled;
  final double ringProgress;
  final double haloProgress;
  final double breath;
  final bool showMotionFlourish;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = size.center(Offset.zero);
    final double radius = size.width * 0.42;

    // Subtle ambient radial halo behind the emblem.
    final double glowAlpha =
        (isAmoled ? 0.14 : 0.16) * haloProgress + (0.04 * breath);
    final Paint glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          primary.withValues(alpha: glowAlpha.clamp(0.0, 0.25)),
          accent.withValues(alpha: (glowAlpha * 0.45).clamp(0.0, 0.14)),
          Colors.transparent,
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: size.width * 0.5));
    canvas.drawCircle(center, size.width * 0.5, glowPaint);

    // Subtle architectural guide circle & compass tick marks.
    final Paint guidePaint = Paint()
      ..color = borderSubtle.withValues(alpha: 0.45 * haloProgress)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawCircle(center, radius, guidePaint);

    final Paint tickPaint = Paint()
      ..color = borderSubtle.withValues(alpha: 0.65 * haloProgress)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    for (int i = 0; i < 4; i++) {
      final double angle = (math.pi / 2) * i;
      final Offset p1 = Offset(
        center.dx + math.cos(angle) * (radius - 3),
        center.dy + math.sin(angle) * (radius - 3),
      );
      final Offset p2 = Offset(
        center.dx + math.cos(angle) * (radius + 4),
        center.dy + math.sin(angle) * (radius + 4),
      );
      canvas.drawLine(p1, p2, tickPaint);
    }

    if (ringProgress <= 0) return;

    // Sweeping progress-ring arc inspired by Ateno's ProgressRing motif.
    const double startAngle = -math.pi * 0.5;
    final double sweepAngle = math.pi * 2.0 * 0.86 * ringProgress;
    final Rect arcRect = Rect.fromCircle(center: center, radius: radius);

    final Paint arcPaint = Paint()
      ..shader = LinearGradient(
        colors: [primary, accent],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(arcRect)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(arcRect, startAngle, sweepAngle, false, arcPaint);

    if (showMotionFlourish && ringProgress > 0.05) {
      final double tipAngle = startAngle + sweepAngle;
      final Offset tip = Offset(
        center.dx + math.cos(tipAngle) * radius,
        center.dy + math.sin(tipAngle) * radius,
      );
      final Paint tipGlow = Paint()
        ..color = accent.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
      canvas.drawCircle(tip, 4.5, tipGlow);
      final Paint tipDot = Paint()..color = accent;
      canvas.drawCircle(tip, 2.6, tipDot);
    }
  }

  @override
  bool shouldRepaint(covariant AtenoOpeningPainter oldDelegate) {
    return oldDelegate.primary != primary ||
        oldDelegate.accent != accent ||
        oldDelegate.borderSubtle != borderSubtle ||
        oldDelegate.isAmoled != isAmoled ||
        oldDelegate.ringProgress != ringProgress ||
        oldDelegate.haloProgress != haloProgress ||
        oldDelegate.breath != breath ||
        oldDelegate.showMotionFlourish != showMotionFlourish;
  }
}
