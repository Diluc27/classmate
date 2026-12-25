import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import '../theme/ateno_tokens.dart';
import '../theme/theme_settings.dart';

/// Data for a single action button in the speed dial.
class SpeedDialAction {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const SpeedDialAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });
}

/// A floating action button docked at the bottom that opens a vertical stack of
/// identically sized, edge-aligned pill action buttons anchored above it.
///
/// Designed for `Scaffold.floatingActionButton` with
/// `FloatingActionButtonLocation.centerDocked`.
class SpeedDialFAB extends StatefulWidget {
  final List<SpeedDialAction> actions;

  const SpeedDialFAB({super.key, required this.actions});

  @override
  State<SpeedDialFAB> createState() => _SpeedDialFABState();
}

class _SpeedDialFABState extends State<SpeedDialFAB>
    with SingleTickerProviderStateMixin {
  static const double _minPillHeight = 52.0;
  static const double _minPillWidth = 208.0;

  bool _open = false;
  int _generation = 0;
  final GlobalKey _fabKey = GlobalKey();
  final FocusScopeNode _menuFocusNode = FocusScopeNode(
    debugLabel: 'SpeedDialMenuFocus',
  );
  OverlayEntry? _overlayEntry;
  LocalHistoryEntry? _localHistoryEntry;
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );
    _controller.addListener(() => _overlayEntry?.markNeedsBuild());
  }

  @override
  void dispose() {
    _open = false;
    _detachLocalHistory();
    _removeOverlay();
    _menuFocusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_open) {
      _close();
    } else {
      _openDial();
    }
  }

  void _detachLocalHistory() {
    final LocalHistoryEntry? entry = _localHistoryEntry;
    _localHistoryEntry = null;
    entry?.remove();
  }

  void _handleLocalHistoryRemoved() {
    _localHistoryEntry = null;
    if (_open && mounted) {
      _close(fromHistory: true);
    }
  }

  void _openDial() {
    if (_open || widget.actions.isEmpty) return;

    final AtenoTokens tokens = AtenoTokens.of(context);
    final MotionPreference motion = AtenoMotionTokens.resolveEffective(context);
    final Duration duration = tokens.motion.resolveDuration(
      context,
      tokens.motion.medium,
    );
    _controller.duration = duration;

    _generation += 1;
    final OverlayState overlay = Overlay.of(context, rootOverlay: true);

    final LocalHistoryEntry historyEntry = LocalHistoryEntry(
      onRemove: _handleLocalHistoryRemoved,
    );
    _localHistoryEntry = historyEntry;
    ModalRoute.of(context)?.addLocalHistoryEntry(historyEntry);

    setState(() => _open = true);
    _overlayEntry = OverlayEntry(builder: _buildOverlay);
    overlay.insert(_overlayEntry!);

    if (motion == MotionPreference.off || duration == Duration.zero) {
      _controller.value = 1.0;
    } else {
      _controller.forward(from: 0.0);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _open && _menuFocusNode.canRequestFocus) {
        _menuFocusNode.requestFocus();
      }
    });
  }

  void _close({bool immediate = false, bool fromHistory = false}) {
    if (!_open) return;

    if (!fromHistory) {
      _detachLocalHistory();
    } else {
      _localHistoryEntry = null;
    }

    final MotionPreference motion = AtenoMotionTokens.resolveEffective(context);
    final int closeGen = ++_generation;

    setState(() => _open = false);
    if (immediate ||
        motion == MotionPreference.off ||
        _controller.duration == Duration.zero) {
      _controller.value = 0.0;
      _removeOverlay();
      return;
    }

    _controller.reverse().whenComplete(() {
      if (closeGen == _generation) {
        _removeOverlay();
      }
    });
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  Rect _fabRect(BuildContext overlayContext, Size size, EdgeInsets padding) {
    final RenderObject? renderObject = _fabKey.currentContext
        ?.findRenderObject();
    if (renderObject is RenderBox && renderObject.hasSize) {
      final Offset topLeft = renderObject.localToGlobal(Offset.zero);
      return topLeft & renderObject.size;
    }

    return Rect.fromCenter(
      center: Offset(
        size.width / 2,
        size.height - padding.bottom - kBottomNavigationBarHeight,
      ),
      width: 56,
      height: 56,
    );
  }

  Widget _buildOverlay(BuildContext overlayContext) {
    final AtenoTokens tokens = AtenoTokens.of(context);
    final MotionPreference motion = AtenoMotionTokens.resolveEffective(context);
    final EdgeInsets padding = MediaQuery.paddingOf(context);
    final TextScaler textScaler = MediaQuery.textScalerOf(context);

    return LayoutBuilder(
      builder: (BuildContext layoutContext, BoxConstraints constraints) {
        final Size screenSize = constraints.biggest;
        final Rect fabRect = _fabRect(layoutContext, screenSize, padding);

        final double safeLeft = padding.left + tokens.spacing.md;
        final double safeRight = padding.right + tokens.spacing.md;
        final double safeTop = padding.top + tokens.spacing.md;
        final double minNavClearance =
            padding.bottom + kBottomNavigationBarHeight + tokens.spacing.md;
        final double bottomClearance = math.max(
          screenSize.height - fabRect.top + tokens.spacing.md,
          minNavClearance,
        );

        final double usableWidth = math.max(
          120.0,
          screenSize.width - safeLeft - safeRight,
        );
        final double normalizedX =
            (((fabRect.center.dx - safeLeft) / usableWidth) * 2.0 - 1.0).clamp(
              -1.0,
              1.0,
            );

        final double scaledLineHeight = textScaler.scale(16.0);
        final double pillHeight = math.max(
          _minPillHeight,
          scaledLineHeight + 32.0,
        );
        final double pillGap = tokens.spacing.sm;

        final double t = _controller.value.clamp(0.0, 1.0);
        final double scrimT = motion == MotionPreference.off
            ? 1.0
            : Curves.easeOut.transform(t);
        final Color scrimColor = tokens.scrim.withValues(
          alpha: tokens.scrim.a * scrimT,
        );

        final Curve itemCurve = switch (motion) {
          MotionPreference.off => Curves.linear,
          MotionPreference.reduced => Curves.easeOut,
          MotionPreference.full =>
            _controller.status == AnimationStatus.reverse
                ? tokens.motion.emphasizedAccelerate
                : tokens.motion.emphasizedDecelerate,
        };

        return BlockSemantics(
          child: FocusScope(
            node: _menuFocusNode,
            child: CallbackShortcuts(
              bindings: <ShortcutActivator, VoidCallback>{
                const SingleActivator(LogicalKeyboardKey.escape): _close,
              },
              child: Material(
                color: Colors.transparent,
                child: Stack(
                  children: <Widget>[
                    Positioned.fill(
                      child: Semantics(
                        label: 'Dismiss quick actions menu',
                        button: true,
                        child: GestureDetector(
                          onTap: _close,
                          behavior: HitTestBehavior.opaque,
                          child: ColoredBox(color: scrimColor),
                        ),
                      ),
                    ),
                    Positioned(
                      left: safeLeft,
                      right: safeRight,
                      top: safeTop,
                      bottom: bottomClearance,
                      child: Align(
                        alignment: Alignment(normalizedX, 1.0),
                        child: FocusTraversalGroup(
                          policy: OrderedTraversalPolicy(),
                          child: SingleChildScrollView(
                            reverse: true,
                            physics: const ClampingScrollPhysics(),
                            child: IntrinsicWidth(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  minWidth: math.min(
                                    _minPillWidth,
                                    usableWidth,
                                  ),
                                  maxWidth: usableWidth,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: List<Widget>.generate(
                                    widget.actions.length,
                                    (int i) {
                                      final SpeedDialAction action =
                                          widget.actions[i];
                                      final int reverseIdx =
                                          (widget.actions.length - 1) - i;

                                      final double stepProgress;
                                      if (motion == MotionPreference.off) {
                                        stepProgress = 1.0;
                                      } else if (motion ==
                                          MotionPreference.reduced) {
                                        stepProgress = itemCurve.transform(t);
                                      } else {
                                        final double sd = reverseIdx * 0.08;
                                        final double raw =
                                            ((t - sd) / (1.0 - sd)).clamp(
                                              0.0,
                                              1.0,
                                            );
                                        stepProgress = itemCurve.transform(raw);
                                      }

                                      final Widget pill = Padding(
                                        padding: EdgeInsets.only(
                                          bottom: i == widget.actions.length - 1
                                              ? 0.0
                                              : pillGap,
                                        ),
                                        child: SizedBox(
                                          height: pillHeight,
                                          child: SpeedDialPill(
                                            key: ValueKey<String>(
                                              'speed_dial_pill_$i',
                                            ),
                                            action: action,
                                            tokens: tokens,
                                            onTap: () {
                                              _close(immediate: true);
                                              action.onTap();
                                            },
                                          ),
                                        ),
                                      );

                                      if (motion == MotionPreference.off) {
                                        return FocusTraversalOrder(
                                          order: NumericFocusOrder(
                                            i.toDouble(),
                                          ),
                                          child: pill,
                                        );
                                      }

                                      if (motion == MotionPreference.reduced) {
                                        return FocusTraversalOrder(
                                          order: NumericFocusOrder(
                                            i.toDouble(),
                                          ),
                                          child: Opacity(
                                            opacity: stepProgress.clamp(
                                              0.0,
                                              1.0,
                                            ),
                                            child: pill,
                                          ),
                                        );
                                      }

                                      return FocusTraversalOrder(
                                        order: NumericFocusOrder(i.toDouble()),
                                        child: Opacity(
                                          opacity: stepProgress.clamp(0.0, 1.0),
                                          child: Transform.translate(
                                            offset: Offset(
                                              0.0,
                                              (1.0 - stepProgress) * 14.0,
                                            ),
                                            child: Transform.scale(
                                              scale:
                                                  0.94 + (0.06 * stepProgress),
                                              alignment: Alignment.bottomCenter,
                                              child: pill,
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned.fromRect(
                      rect: fabRect,
                      child: Semantics(
                        label: 'Close quick actions menu',
                        button: true,
                        child: FloatingActionButton(
                          key: const ValueKey<String>('speed_dial_close_fab'),
                          heroTag: null,
                          tooltip: 'Close quick actions menu',
                          onPressed: _close,
                          elevation: 8,
                          backgroundColor: tokens.primary,
                          foregroundColor: tokens.onPrimary,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              tokens.radius.md,
                            ),
                          ),
                          child: Transform.rotate(
                            angle: motion == MotionPreference.off
                                ? 0.0
                                : (1.0 - t) * (-math.pi / 4),
                            child: const Icon(Icons.close_rounded, size: 28),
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final AtenoTokens tokens = AtenoTokens.of(context);
    final MotionPreference motion = AtenoMotionTokens.resolveEffective(context);
    final Duration switchDuration = motion == MotionPreference.off
        ? Duration.zero
        : tokens.motion.fast;

    return IgnorePointer(
      ignoring: _open,
      child: ExcludeSemantics(
        excluding: _open,
        child: Opacity(
          opacity: _open ? 0.0 : 1.0,
          child: Semantics(
            label: 'Open quick actions menu',
            button: true,
            expanded: _open,
            child: FloatingActionButton(
              key: _fabKey,
              tooltip: 'Open quick actions menu',
              onPressed: _toggle,
              elevation: _open ? 8 : 4,
              child: AnimatedSwitcher(
                duration: switchDuration,
                child: Icon(
                  _open ? Icons.close_rounded : Icons.add_rounded,
                  key: ValueKey<bool>(_open),
                  size: 28,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Token-aligned pill button used inside [SpeedDialFAB].
class SpeedDialPill extends StatelessWidget {
  final SpeedDialAction action;
  final AtenoTokens tokens;
  final VoidCallback onTap;

  const SpeedDialPill({
    required this.action,
    required this.tokens,
    required this.onTap,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final bool isLight = tokens.mode == AppColorMode.light;
    final bool isAmoled = tokens.mode == AppColorMode.amoled;
    final Color surfaceColor = isLight
        ? tokens.surfaceCard
        : tokens.surfaceElevated;
    final Color borderColor = isAmoled ? tokens.border : tokens.borderSubtle;
    final Color iconForeground = isLight ? tokens.primary : tokens.primaryLight;
    final Color iconBadgeColor = tokens.primary.withValues(
      alpha: isLight ? 0.12 : 0.22,
    );
    final BorderRadius pillRadius = BorderRadius.circular(tokens.radius.pill);

    return Semantics(
      button: true,
      container: true,
      label: action.label,
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: pillRadius,
          border: Border.all(color: borderColor, width: 1.0),
          boxShadow: tokens.elevatedShadow,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            excludeFromSemantics: true,
            onTap: onTap,
            borderRadius: pillRadius,
            splashColor: tokens.primary.withValues(alpha: 0.12),
            highlightColor: tokens.primary.withValues(alpha: 0.08),
            child: ExcludeSemantics(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: tokens.spacing.sm + 2,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.max,
                  children: <Widget>[
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: iconBadgeColor,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(action.icon, size: 18, color: iconForeground),
                    ),
                    SizedBox(width: tokens.spacing.sm),
                    Expanded(
                      child: Text(
                        action.label,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.left,
                        style: tokens.typography.labelLarge.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: tokens.textPrimary,
                        ),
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
}
