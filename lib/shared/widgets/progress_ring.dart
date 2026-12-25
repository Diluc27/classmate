import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../theme/ateno_tokens.dart';
import '../theme/theme_settings.dart';

/// Circular progress ring that smoothly animates from its previous value
/// whenever [progress] changes, while respecting motion preferences.
class ProgressRing extends StatefulWidget {
  final double progress;
  final double size;
  final double strokeWidth;
  final Color? color;
  final Color? trackColor;
  final Widget? center;
  final Duration? duration;
  final String? semanticLabel;

  const ProgressRing({
    super.key,
    required this.progress,
    this.size = 64,
    this.strokeWidth = 6.5,
    this.color,
    this.trackColor,
    this.center,
    this.duration,
    this.semanticLabel,
  });

  @override
  State<ProgressRing> createState() => _ProgressRingState();
}

class _ProgressRingState extends State<ProgressRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _animation;
  bool _initialized = false;

  double get _clampedTarget => widget.progress.clamp(0.0, 1.0);

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _animation = AlwaysStoppedAnimation<double>(_clampedTarget);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tokens = AtenoTokens.of(context);
    final effective = AtenoMotionTokens.resolveEffective(context);
    if (!_initialized) {
      _initialized = true;
      final duration = tokens.motion.resolveDuration(
        context,
        widget.duration ?? tokens.motion.slow,
      );
      if (effective == MotionPreference.off || duration == Duration.zero) {
        _animation = AlwaysStoppedAnimation<double>(_clampedTarget);
        _controller.value = 1.0;
      } else {
        _controller.duration = duration;
        _animation = Tween<double>(begin: 0.0, end: _clampedTarget).animate(
          CurvedAnimation(
            parent: _controller,
            curve: tokens.motion.resolveCurve(context, tokens.motion.emphasized),
          ),
        );
        _controller.forward(from: 0.0);
      }
    } else if (effective == MotionPreference.off) {
      _animation = AlwaysStoppedAnimation<double>(_clampedTarget);
      _controller.value = 1.0;
    }
  }

  @override
  void didUpdateWidget(covariant ProgressRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    final newTarget = _clampedTarget;
    final oldTarget = oldWidget.progress.clamp(0.0, 1.0);
    if (newTarget != oldTarget) {
      final current = _animation.value;
      final tokens = AtenoTokens.of(context);
      final effective = AtenoMotionTokens.resolveEffective(context);
      final duration = tokens.motion.resolveDuration(
        context,
        widget.duration ?? tokens.motion.slow,
      );
      if (effective == MotionPreference.off || duration == Duration.zero) {
        _animation = AlwaysStoppedAnimation<double>(newTarget);
        _controller.value = 1.0;
      } else {
        _controller.duration = duration;
        _animation = Tween<double>(begin: current, end: newTarget).animate(
          CurvedAnimation(
            parent: _controller,
            curve: tokens.motion.resolveCurve(context, tokens.motion.emphasized),
          ),
        );
        _controller.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AtenoTokens.of(context);
    final activeColor = widget.color ?? tokens.primary;
    final track = widget.trackColor ?? tokens.border.withValues(alpha: 0.45);

    Widget ring = SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return CustomPaint(
            painter: _ProgressRingPainter(
              progress: _animation.value,
              activeColor: activeColor,
              trackColor: track,
              strokeWidth: widget.strokeWidth,
            ),
            child: child,
          );
        },
        child: widget.center != null ? Center(child: widget.center) : null,
      ),
    );

    if (widget.semanticLabel != null) {
      ring = Semantics(
        label: widget.semanticLabel,
        value: '${(_clampedTarget * 100).round()}%',
        child: ring,
      );
    }

    return ring;
  }
}

class _ProgressRingPainter extends CustomPainter {
  final double progress;
  final Color activeColor;
  final Color trackColor;
  final double strokeWidth;

  const _ProgressRingPainter({
    required this.progress,
    required this.activeColor,
    required this.trackColor,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.max(0.0, size.shortestSide / 2 - strokeWidth / 2);
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi,
      false,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round,
    );

    if (progress > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * progress.clamp(0.0, 1.0),
        false,
        Paint()
          ..color = activeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ProgressRingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}
