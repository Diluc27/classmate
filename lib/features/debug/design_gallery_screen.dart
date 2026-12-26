// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/theme_provider.dart';
import '../../features/splash/splash_screen.dart';
import '../../shared/theme/app_colors.dart';
import '../../shared/theme/app_theme.dart';
import '../../shared/theme/ateno_tokens.dart';
import '../../shared/widgets/animated_count.dart';
import '../../shared/widgets/animated_entrance.dart';
import '../../shared/widgets/ateno_card.dart';
import '../../shared/widgets/empty_state.dart';
import '../../shared/widgets/press_scale.dart';
import '../../shared/widgets/progress_ring.dart';
import '../../shared/widgets/section_header.dart';
import '../../shared/widgets/staggered_list.dart';
import '../../shared/widgets/stat_chip.dart';

/// Debug-only showcase of all Ateno design system tokens and reusable widgets
/// rendered simultaneously in Light, Dark, and AMOLED themes.
class DesignGalleryScreen extends ConsumerStatefulWidget {
  const DesignGalleryScreen({super.key});

  @override
  ConsumerState<DesignGalleryScreen> createState() =>
      _DesignGalleryScreenState();
}

class _DesignGalleryScreenState extends ConsumerState<DesignGalleryScreen> {
  double _sampleProgress = 0.78;
  int _sampleCount = 42;
  int _motionReplayTick = 0;

  void _cycleSampleValues() {
    setState(() {
      _sampleProgress = _sampleProgress >= 0.92
          ? 0.48
          : (_sampleProgress + 0.14).clamp(0.0, 1.0);
      _sampleCount = _sampleCount >= 95 ? 18 : _sampleCount + 13;
      _motionReplayTick++;
    });
  }

  static String _shortThemeLabel(AppThemePreference preference) {
    return switch (preference) {
      AppThemePreference.system => 'System',
      AppThemePreference.light => 'Light',
      AppThemePreference.dark => 'Dark',
      AppThemePreference.amoled => 'AMOLED',
    };
  }

  @override
  Widget build(BuildContext context) {
    final liveSettings = ref.watch(themeSettingsProvider);
    final tokens = AtenoTokens.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Design Gallery (Debug)'),
        actions: [
          IconButton(
            tooltip: 'Animate Values',
            icon: const Icon(Icons.play_arrow_rounded),
            onPressed: _cycleSampleValues,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 36),
        children: [
          _buildControls(context, liveSettings),
          _buildOpeningAnimationPreview(context, liveSettings),
          _GalleryModeSection(
            title: 'Light Mode',
            mode: AppColorMode.light,
            activeMode: tokens.mode,
            settings: liveSettings,
            sampleProgress: _sampleProgress,
            sampleCount: _sampleCount,
            motionReplayTick: _motionReplayTick,
            onBumpValues: _cycleSampleValues,
          ),
          _GalleryModeSection(
            title: 'Dark Mode',
            mode: AppColorMode.dark,
            activeMode: tokens.mode,
            settings: liveSettings,
            sampleProgress: _sampleProgress,
            sampleCount: _sampleCount,
            motionReplayTick: _motionReplayTick,
            onBumpValues: _cycleSampleValues,
          ),
          _GalleryModeSection(
            title: 'AMOLED Mode',
            mode: AppColorMode.amoled,
            activeMode: tokens.mode,
            settings: liveSettings,
            sampleProgress: _sampleProgress,
            sampleCount: _sampleCount,
            motionReplayTick: _motionReplayTick,
            onBumpValues: _cycleSampleValues,
          ),
        ],
      ),
    );
  }

  Widget _buildControls(BuildContext context, ThemeSettings settings) {
    final tokens = AtenoTokens.of(context);
    final notifier = ref.read(themeSettingsProvider.notifier);
    final systemReduceMotion =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final effectiveMotion = AtenoMotionTokens.resolveEffective(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        tokens.spacing.md,
        tokens.spacing.xs,
        tokens.spacing.md,
        tokens.spacing.xs,
      ),
      child: AtenoCard(
        padding: EdgeInsets.all(tokens.spacing.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Theme & Design Controls',
                        style: tokens.typography.titleMedium,
                      ),
                      Text(
                        'App-wide · Persisted · ${themeModeLabel(settings.themeMode)}',
                        style: tokens.typography.bodyMedium,
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: () {
                    setState(() => _motionReplayTick++);
                    notifier.reset();
                  },
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.restart_alt_rounded, size: 18),
                  label: const Text('Reset'),
                ),
              ],
            ),
            SizedBox(height: tokens.spacing.xs),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<AppThemePreference>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                segments: AppThemePreference.values
                    .map(
                      (pref) => ButtonSegment<AppThemePreference>(
                        value: pref,
                        label: Text(_shortThemeLabel(pref)),
                      ),
                    )
                    .toList(),
                selected: {settings.themeMode},
                onSelectionChanged: (selection) {
                  if (selection.isNotEmpty) {
                    notifier.setThemeMode(selection.first);
                  }
                },
              ),
            ),
            SizedBox(height: tokens.spacing.xs),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: AtenoAccentPalette.values.map((palette) {
                final selected = settings.accentPalette == palette;
                return ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  label: Text('${palette.label} (${palette.hex})'),
                  selected: selected,
                  checkmarkColor: palette.primary.computeLuminance() > 0.5
                      ? Colors.black
                      : Colors.white,
                  avatar: CircleAvatar(
                    backgroundColor: palette.primary,
                    radius: 8,
                  ),
                  onSelected: (_) => notifier.setAccentPalette(palette),
                );
              }).toList(),
            ),
            SizedBox(height: tokens.spacing.xs),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                ...MotionPreference.values.map(
                  (m) => ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    label: Text('Motion: ${m.label}'),
                    selected: settings.motion == m,
                    onSelected: (_) {
                      setState(() => _motionReplayTick++);
                      notifier.setMotion(m);
                    },
                  ),
                ),
                ...AtenoCornerStyle.values.map(
                  (c) => ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    label: Text('Radius: ${c.label}'),
                    selected: settings.cornerStyle == c,
                    onSelected: (_) => notifier.setCornerStyle(c),
                  ),
                ),
                ...AtenoCardStyle.values.map(
                  (s) => ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    label: Text('Card: ${s.label}'),
                    selected: settings.cardStyle == s,
                    onSelected: (_) => notifier.setCardStyle(s),
                  ),
                ),
                ...AtenoDensity.values.map(
                  (d) => ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    label: Text('Density: ${d.label}'),
                    selected: settings.density == d,
                    onSelected: (_) => notifier.setDensity(d),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'System reduce-motion: ${systemReduceMotion ? 'ON' : 'OFF'} · Effective: ${effectiveMotion.label}',
              style: tokens.typography.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOpeningAnimationPreview(
    BuildContext context,
    ThemeSettings settings,
  ) {
    final tokens = AtenoTokens.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        tokens.spacing.md,
        0,
        tokens.spacing.md,
        tokens.spacing.xs,
      ),
      child: AtenoCard(
        padding: EdgeInsets.all(tokens.spacing.sm),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Opening Animation',
                    style: tokens.typography.titleMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Cold-start crest reveal · Active theme, accent & ${settings.motion.label.toLowerCase()} motion',
                    style: tokens.typography.bodyMedium,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonalIcon(
              onPressed: () {
                final routeDuration =
                    AtenoMotionTokens.resolveEffective(context) ==
                        MotionPreference.off
                    ? Duration.zero
                    : const Duration(milliseconds: 200);
                Navigator.of(context, rootNavigator: true).push(
                  PageRouteBuilder<void>(
                    transitionDuration: routeDuration,
                    reverseTransitionDuration: routeDuration,
                    pageBuilder: (modalContext, animation, secondary) {
                      return FadeTransition(
                        opacity: animation,
                        child: SplashScreen(
                          isPreview: true,
                          onCompleted: () =>
                              Navigator.of(modalContext).maybePop(),
                        ),
                      );
                    },
                  ),
                );
              },
              icon: const Icon(Icons.play_circle_outline_rounded, size: 18),
              label: const Text('Replay'),
            ),
          ],
        ),
      ),
    );
  }
}

class _GalleryModeSection extends StatelessWidget {
  final String title;
  final AppColorMode mode;
  final AppColorMode activeMode;
  final ThemeSettings settings;
  final double sampleProgress;
  final int sampleCount;
  final int motionReplayTick;
  final VoidCallback onBumpValues;

  const _GalleryModeSection({
    required this.title,
    required this.mode,
    required this.activeMode,
    required this.settings,
    required this.sampleProgress,
    required this.sampleCount,
    required this.motionReplayTick,
    required this.onBumpValues,
  });

  @override
  Widget build(BuildContext context) {
    final theme = AppTheme.build(mode: mode, settings: settings);
    final tokens = theme.extension<AtenoTokens>()!;
    final isActive = mode == activeMode;

    return Theme(
      data: theme,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        padding: EdgeInsets.all(tokens.spacing.md),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(tokens.radius.lg),
          border: Border.all(
            color: isActive ? tokens.primary : tokens.border,
            width: isActive ? 1.5 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(
              title: title,
              subtitle:
                  '${isActive ? 'Active now · ' : ''}Motion ${tokens.motion.preference.label} · ${settings.accentPalette.label} · ${settings.cardStyle.label}',
              padding: EdgeInsets.zero,
              trailing: TextButton(
                onPressed: onBumpValues,
                child: const Text('Animate'),
              ),
            ),
            SizedBox(height: tokens.spacing.sm),
            _buildSwatches(tokens),
            SizedBox(height: tokens.spacing.md),
            _buildCards(tokens),
            SizedBox(height: tokens.spacing.md),
            _buildMetricsAndChips(tokens),
            SizedBox(height: tokens.spacing.md),
            _buildTypeScale(tokens),
            SizedBox(height: tokens.spacing.md),
            _buildStaggerAndEmpty(tokens),
          ],
        ),
      ),
    );
  }

  Widget _buildSwatches(AtenoTokens tokens) {
    final items = [
      ('Primary', tokens.primary),
      ('Accent', tokens.accent),
      ('Success', tokens.success),
      ('Warning', tokens.warning),
      ('Danger', tokens.danger),
      ('Card', tokens.surfaceCard),
      ('Tonal', tokens.surfaceTonal),
      ('Elevated', tokens.surfaceElevated),
    ];

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (label, color) in items)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: tokens.surfaceCard,
              borderRadius: BorderRadius.circular(tokens.radius.sm),
              border: Border.all(color: tokens.borderSubtle),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(color: tokens.border),
                  ),
                ),
                const SizedBox(width: 6),
                Text(label, style: tokens.typography.labelLarge),
              ],
            ),
          ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            gradient: tokens.primaryGradient,
            borderRadius: BorderRadius.circular(tokens.radius.sm),
          ),
          child: Text(
            'Gradient',
            style: tokens.typography.labelLarge.copyWith(
              color: tokens.onPrimary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _cardSampleRow(AtenoTokens tokens, String title, String detail) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: tokens.typography.titleMedium,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            detail,
            style: tokens.typography.bodyMedium,
            textAlign: TextAlign.end,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildCards(AtenoTokens tokens) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AtenoCard(
          style: AtenoCardStyle.flat,
          onTap: onBumpValues,
          semanticLabel: 'Flat card sample',
          child: _cardSampleRow(tokens, 'AtenoCard · Flat', 'Tap (PressScale)'),
        ),
        SizedBox(height: tokens.spacing.xs),
        AtenoCard(
          style: AtenoCardStyle.tonal,
          onTap: onBumpValues,
          semanticLabel: 'Tonal card sample',
          child: _cardSampleRow(tokens, 'AtenoCard · Tonal', 'Soft depth'),
        ),
        SizedBox(height: tokens.spacing.xs),
        Container(
          decoration: BoxDecoration(
            gradient: tokens.primaryGradient,
            borderRadius: BorderRadius.circular(tokens.radius.md),
          ),
          padding: const EdgeInsets.all(10),
          child: AtenoCard(
            style: AtenoCardStyle.glass,
            onTap: onBumpValues,
            semanticLabel: 'Glass card sample',
            child: _cardSampleRow(tokens, 'AtenoCard · Glass', 'Frosted blur'),
          ),
        ),
      ],
    );
  }

  Widget _buildMetricsAndChips(AtenoTokens tokens) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ProgressRing(
              progress: sampleProgress,
              size: 68,
              strokeWidth: 7,
              semanticLabel: 'Sample attendance ring',
              center: AnimatedCount(
                value: (sampleProgress * 100).round(),
                suffix: '%',
                style: tokens.typography.statSmall,
              ),
            ),
            SizedBox(width: tokens.spacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedCount(
                    value: sampleCount,
                    suffix: ' classes',
                    style: tokens.typography.statLarge,
                  ),
                  const SizedBox(height: 4),
                  PressScale(
                    onTap: onBumpValues,
                    child: Text(
                      'Tap to animate ProgressRing & AnimatedCount',
                      style: tokens.typography.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        SizedBox(height: tokens.spacing.sm),
        const Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            StatChip(
              label: 'Safe',
              value: '82%',
              icon: Icons.check_circle_outline,
              tone: StatChipTone.success,
            ),
            StatChip(
              label: 'At Risk',
              value: '72%',
              icon: Icons.warning_amber_rounded,
              tone: StatChipTone.warning,
            ),
            StatChip(
              label: 'Danger',
              value: '61%',
              icon: Icons.error_outline,
              tone: StatChipTone.danger,
            ),
            StatChip(
              label: 'Target',
              value: '75%',
              tone: StatChipTone.primary,
              compact: true,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTypeScale(AtenoTokens tokens) {
    return AtenoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Display 32 · Inter', style: tokens.typography.displayLarge),
          Text('Headline 24 · Inter', style: tokens.typography.headlineMedium),
          Text('Title Large 20 · Inter', style: tokens.typography.titleLarge),
          Text('Title Medium 16 · Inter', style: tokens.typography.titleMedium),
          Text('Body Large 15 · Inter', style: tokens.typography.bodyLarge),
          Text('Body Medium 14 · Inter', style: tokens.typography.bodyMedium),
          Text('Label Large 13 · Inter', style: tokens.typography.labelLarge),
          Text('LABEL SMALL 11 · INTER', style: tokens.typography.labelSmall),
          const SizedBox(height: 4),
          Text(
            'Tabular 0123456789 · 88.5%',
            style: tokens.typography.statMedium,
          ),
        ],
      ),
    );
  }

  Widget _buildStaggerAndEmpty(AtenoTokens tokens) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KeyedSubtree(
          key: ValueKey(
            'stagger_${mode.name}_${motionReplayTick}_${settings.motion.name}',
          ),
          child: StaggeredList(
            spacing: 6,
            children: [
              EntranceFadeSlide(
                index: 0,
                child: AtenoCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Text(
                    'StaggeredItem 1 + EntranceFadeSlide',
                    style: tokens.typography.bodyLarge,
                  ),
                ),
              ),
              AtenoCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Text(
                  'StaggeredItem 2 (respects Motion setting)',
                  style: tokens.typography.bodyLarge,
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: tokens.spacing.sm),
        const EmptyState(
          compact: true,
          icon: Icons.auto_awesome_outlined,
          title: 'EmptyState v2',
          subtitle: 'Token-driven empty state in every mode.',
        ),
      ],
    );
  }
}
