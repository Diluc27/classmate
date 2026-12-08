// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../theme/ateno_tokens.dart';
import '../theme/theme_settings.dart';

/// Subtle tap-down scale feedback that respects system and in-app motion
/// settings.
class PressScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scaleDown;
  final String? semanticLabel;
  final HitTestBehavior behavior;

  const PressScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scaleDown = 0.97,
    this.semanticLabel,
    this.behavior = HitTestBehavior.opaque,
  });

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _scale;
  MotionPreference _effectiveMotion = MotionPreference.full;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
      reverseDuration: const Duration(milliseconds: 250),
    );
    _scale = Tween<double>(begin: 1.0, end: widget.scaleDown).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeOutBack,
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tokens = AtenoTokens.of(context);
    _effectiveMotion = AtenoMotionTokens.resolveEffective(context);
    _controller.duration = tokens.motion.fast;
    _controller.reverseDuration = tokens.motion.medium;
    _scale = Tween<double>(begin: 1.0, end: widget.scaleDown).animate(
      CurvedAnimation(
        parent: _controller,
        curve: tokens.motion.emphasized,
        reverseCurve: tokens.motion.emphasizedDecelerate,
      ),
    );
    if (_effectiveMotion != MotionPreference.full && _controller.value != 0.0) {
      _controller.value = 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant PressScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scaleDown != widget.scaleDown) {
      final tokens = AtenoTokens.of(context);
      _scale = Tween<double>(begin: 1.0, end: widget.scaleDown).animate(
        CurvedAnimation(
          parent: _controller,
          curve: tokens.motion.emphasized,
          reverseCurve: tokens.motion.emphasizedDecelerate,
        ),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleTapDown(TapDownDetails _) {
    if (_effectiveMotion != MotionPreference.full) return;
    if (widget.onTap == null && widget.onLongPress == null) return;
    _controller.forward();
  }

  void _handleTapUp(TapUpDetails _) {
    if (_effectiveMotion == MotionPreference.full) {
      _controller.reverse();
    }
    widget.onTap?.call();
  }

  void _handleTapCancel() {
    if (_controller.value != 0.0) {
      _controller.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final interactive = widget.onTap != null || widget.onLongPress != null;
    Widget content = _effectiveMotion == MotionPreference.full
        ? ScaleTransition(scale: _scale, child: widget.child)
        : widget.child;

    if (interactive) {
      content = GestureDetector(
        behavior: widget.behavior,
        onTapDown: _handleTapDown,
        onTapUp: _handleTapUp,
        onTapCancel: _handleTapCancel,
        onLongPress: widget.onLongPress,
        child: content,
      );
    }

    if (widget.semanticLabel != null) {
      content = Semantics(
        button: widget.onTap != null,
        label: widget.semanticLabel,
        child: content,
      );
    }

    return content;
  }
}
