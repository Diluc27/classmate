import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../theme/ateno_tokens.dart';
import '../theme/theme_settings.dart';

/// Staggers a list of children cleanly using [StaggeredItem].
class StaggeredList extends StatelessWidget {
  final List<Widget> children;
  final Duration? staggerStep;
  final double slideDistance;
  final CrossAxisAlignment crossAxisAlignment;
  final double? spacing;

  const StaggeredList({
    super.key,
    required this.children,
    this.staggerStep,
    this.slideDistance = 14.0,
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
    this.spacing,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AtenoTokens.of(context);
    final gap = spacing ?? tokens.spacing.listGap;

    return Column(
      crossAxisAlignment: crossAxisAlignment,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < children.length; i++) ...[
          StaggeredItem(
            index: i,
            staggerStep: staggerStep ?? const Duration(milliseconds: 40),
            slideDistance: slideDistance,
            child: children[i],
          ),
          if (i < children.length - 1 && gap > 0) SizedBox(height: gap),
        ],
      ],
    );
  }
}

/// Animates a single list item in with a staggered delay, respecting both the
/// system reduce-motion setting and the in-app Motion preference.
class StaggeredItem extends StatefulWidget {
  final int index;
  final Widget child;
  final Duration staggerStep;
  final int maxStaggerIndex;
  final double slideDistance;
  final Duration? duration;

  const StaggeredItem({
    super.key,
    required this.index,
    required this.child,
    this.staggerStep = const Duration(milliseconds: 40),
    this.maxStaggerIndex = 6,
    this.slideDistance = 14.0,
    this.duration,
  });

  @override
  State<StaggeredItem> createState() => _StaggeredItemState();
}

class _StaggeredItemState extends State<StaggeredItem>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _opacity;
  late Animation<Offset> _slide;
  Timer? _delayTimer;
  bool _started = false;
  MotionPreference _effectiveMotion = MotionPreference.full;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );
    _opacity = const AlwaysStoppedAnimation<double>(1.0);
    _slide = const AlwaysStoppedAnimation<Offset>(Offset.zero);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;

    final tokens = AtenoTokens.of(context);
    _effectiveMotion = AtenoMotionTokens.resolveEffective(context);

    if (_effectiveMotion == MotionPreference.off) {
      _controller.value = 1.0;
      _opacity = const AlwaysStoppedAnimation<double>(1.0);
      _slide = const AlwaysStoppedAnimation<Offset>(Offset.zero);
      return;
    }

    final duration = tokens.motion.resolveDuration(
      context,
      widget.duration ?? tokens.motion.medium,
    );
    _controller.duration = duration;
    final curve = CurvedAnimation(
      parent: _controller,
      curve: tokens.motion.resolveCurve(
        context,
        tokens.motion.emphasizedDecelerate,
      ),
    );

    _opacity = Tween<double>(begin: 0.0, end: 1.0).animate(curve);
    final distance = _effectiveMotion == MotionPreference.reduced
        ? 0.0
        : widget.slideDistance;
    _slide = Tween<Offset>(
      begin: Offset(0, distance),
      end: Offset.zero,
    ).animate(curve);

    final cappedIndex = widget.index.clamp(0, widget.maxStaggerIndex);
    final delay = _effectiveMotion == MotionPreference.reduced
        ? Duration.zero
        : Duration(milliseconds: widget.staggerStep.inMilliseconds * cappedIndex);

    if (delay == Duration.zero) {
      _controller.forward();
    } else {
      _delayTimer = Timer(delay, () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_effectiveMotion == MotionPreference.off) {
      return widget.child;
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Opacity(
          opacity: _opacity.value.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: _slide.value,
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}
