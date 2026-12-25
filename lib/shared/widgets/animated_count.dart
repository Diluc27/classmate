// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../theme/ateno_tokens.dart';
import '../theme/theme_settings.dart';

/// Animated numeric readout that interpolates between old and new values using
/// tabular figures so digits never shift horizontally.
class AnimatedCount extends StatefulWidget {
  final num value;
  final int decimals;
  final String prefix;
  final String suffix;
  final TextStyle? style;
  final Duration? duration;

  const AnimatedCount({
    super.key,
    required this.value,
    this.decimals = 0,
    this.prefix = '',
    this.suffix = '',
    this.style,
    this.duration,
  });

  @override
  State<AnimatedCount> createState() => _AnimatedCountState();
}

class _AnimatedCountState extends State<AnimatedCount>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _animation;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _animation = AlwaysStoppedAnimation<double>(widget.value.toDouble());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _animateFrom(0.0, widget.value.toDouble());
    }
  }

  @override
  void didUpdateWidget(covariant AnimatedCount oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _animateFrom(_animation.value, widget.value.toDouble());
    }
  }

  void _animateFrom(double begin, double end) {
    final tokens = AtenoTokens.of(context);
    final effective = AtenoMotionTokens.resolveEffective(context);
    final duration = tokens.motion.resolveDuration(
      context,
      widget.duration ?? tokens.motion.slow,
    );
    if (effective == MotionPreference.off || duration == Duration.zero) {
      _animation = AlwaysStoppedAnimation<double>(end);
      _controller.value = 1.0;
    } else {
      _controller.duration = duration;
      _animation = Tween<double>(begin: begin, end: end).animate(
        CurvedAnimation(
          parent: _controller,
          curve: tokens.motion.resolveCurve(
            context,
            tokens.motion.emphasizedDecelerate,
          ),
        ),
      );
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _format(double val) {
    final number = widget.decimals <= 0
        ? val.round().toString()
        : val.toStringAsFixed(widget.decimals);
    return '${widget.prefix}$number${widget.suffix}';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AtenoTokens.of(context);
    final baseStyle = widget.style ?? tokens.typography.statMedium;
    final tabularStyle = baseStyle.copyWith(
      fontFamily: baseStyle.fontFamily ?? AtenoTypography.fontFamily,
      fontFeatures: const [
        ...?null,
        ...AtenoTypography.tabularFeatures,
      ],
    );

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Text(
          _format(_animation.value),
          style: tabularStyle,
        );
      },
    );
  }
}
