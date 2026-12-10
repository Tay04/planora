import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../app/app_providers.dart';
import '../../core/responsive/planora_breakpoints.dart';
import '../../core/theme/planora_colors.dart';
import '../../core/theme/planora_tokens.dart';
import '../../core/theme/planora_typography.dart';
import '../../core/widgets/planora_button.dart';
import '../../core/widgets/planora_card.dart';
import '../../core/widgets/planora_module_shell_card.dart';
import '../../core/widgets/planora_section_header.dart';
import '../../core/widgets/planora_segmented_bar.dart';
import '../../core/widgets/planora_status_tag.dart';

/// Phase 0 Plan Hub Shell.
/// Demonstrates Structure A telemetry layout, Palette B warmth, Typography D,
/// and responsive adaptation (single column on mobile, bento split on desktop Web).
class PlanShellScreen extends ConsumerWidget {
  const PlanShellScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = context.layoutSize;
    final pad = context.horizontalPadding;
    final isDemoMode = ref.watch(offlineDemoModeProvider);

    final heroCard = _FoundationTelemetryCard(
      layoutName: layout.name.toUpperCase(),
      viewportWidth: context.viewportWidth.round(),
      isDemoMode: isDemoMode,
      onOpenDesignSystem: () => context.push('/design-system'),
    );

    final statusSummaryCard = PlanoraCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'BUILD ROADMAP STATUS',
                  overflow: TextOverflow.ellipsis,
                  style: PlanoraTypography.monoKicker,
                ),
              ),
              const SizedBox(width: 8),
              const PlanoraStatusTag(
                label: 'PHASE 0 ACTIVE',
                tone: PlanoraTagTone.coral,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _MetricTile(label: 'DESIGN SYSTEM', value: 'A+B+D'),
              ),
              Expanded(
                child: _MetricTile(label: 'PLATFORMS', value: '3 Targets'),
              ),
              Expanded(
                child: _MetricTile(
                  label: 'LIVE DATA',
                  value: 'Phase 1',
                  valueColor: PlanoraColors.sageInk,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const PlanoraSegmentedBar(completedSegments: 2, activeSegments: 1),
          const SizedBox(height: 8),
          Text(
            'Phase 0 establishes governance, tokens, reusable components, routing, and responsive shells. Real Firebase Auth & Trip CRUD start in Phase 1.',
            style: PlanoraTypography.bodySmall,
          ),
        ],
      ),
    );

    final upcomingModules = [
      const PlanoraModuleShellCard(
        icon: LucideIcons.map,
        title: 'Trip Hub & Multi-Day Itinerary',
        description:
            'Create trips, switch between Overview and Daily views, and drag-reorder stops with real-time Cloud Firestore synchronization.',
        phaseLabel: 'PHASE 1',
        highlights: ['Firestore CRUD', 'Fractional Reorder', 'Saved Folders'],
      ),
      const PlanoraModuleShellCard(
        icon: LucideIcons.cloudRain,
        title: 'Geoapify Map & Weather Alerts',
        description:
            'Interactive flutter_map route overlays, Geoapify place search & walking directions, and Open-Meteo hourly rain schedule alerts.',
        phaseLabel: 'PHASE 2',
        highlights: ['Geoapify', 'Open-Meteo', '50/50 Web Split'],
      ),
    ];

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(pad, PlanoraSpacing.md, pad, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _TopBar(
                isExpanded: context.isExpanded,
                onOpenDesignSystem: () => context.push('/design-system'),
              ),
              const SizedBox(height: PlanoraSpacing.sm),
              if (context.isExpanded)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 6, child: heroCard),
                    const SizedBox(width: PlanoraSpacing.md),
                    Expanded(flex: 5, child: statusSummaryCard),
                  ],
                )
              else ...[
                heroCard,
                const SizedBox(height: PlanoraSpacing.sm),
                statusSummaryCard,
              ],
              PlanoraSectionHeader(
                title: 'Upcoming Plan Modules',
                actionLabel: 'Design System',
                actionIcon: LucideIcons.palette,
                onAction: () => context.push('/design-system'),
              ),
              if (layout == PlanoraLayoutSize.compact)
                Column(
                  children: [
                    upcomingModules[0],
                    const SizedBox(height: PlanoraSpacing.sm),
                    upcomingModules[1],
                  ],
                )
              else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: upcomingModules[0]),
                    const SizedBox(width: PlanoraSpacing.md),
                    Expanded(child: upcomingModules[1]),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.isExpanded,
    required this.onOpenDesignSystem,
  });

  final bool isExpanded;
  final VoidCallback onOpenDesignSystem;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Row(
            children: [
              if (!isExpanded) ...[
                Container(
                  width: 30,
                  height: 30,
                  decoration: const BoxDecoration(
                    color: PlanoraColors.accent,
                    borderRadius: PlanoraRadii.smBorder,
                  ),
                  child: const Icon(
                    LucideIcons.compass,
                    size: 16,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 9),
              ],
              Expanded(
                child: Text(
                  isExpanded ? 'Plan Workspace' : 'Planora',
                  overflow: TextOverflow.ellipsis,
                  style: PlanoraTypography.headlineLarge,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        PlanoraButton(
          label: 'Design System',
          icon: LucideIcons.palette,
          variant: PlanoraButtonVariant.primary,
          compact: true,
          onPressed: onOpenDesignSystem,
        ),
      ],
    );
  }
}

class _FoundationTelemetryCard extends StatelessWidget {
  const _FoundationTelemetryCard({
    required this.layoutName,
    required this.viewportWidth,
    required this.isDemoMode,
    required this.onOpenDesignSystem,
  });

  final String layoutName;
  final int viewportWidth;
  final bool isDemoMode;
  final VoidCallback onOpenDesignSystem;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(PlanoraSpacing.lg),
      decoration: BoxDecoration(
        color: PlanoraColors.ctaDark,
        borderRadius: PlanoraRadii.cardBorder,
        border: Border.all(color: const Color(0xFF352B25)),
        boxShadow: PlanoraShadows.floating,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PHASE 00 · ARCHITECTURE SHELL',
                      overflow: TextOverflow.ellipsis,
                      style: PlanoraTypography.monoTag.copyWith(
                        color: PlanoraColors.ctaDarkInk.withValues(alpha: 0.72),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '00',
                      style: PlanoraTypography.displayHero.copyWith(
                        color: PlanoraColors.ctaDarkInk,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.08),
                  borderRadius: PlanoraRadii.smBorder,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.14),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '$layoutName · ${viewportWidth}DP',
                      style: PlanoraTypography.monoTag.copyWith(
                        color: PlanoraColors.ctaDarkInk,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isDemoMode ? 'DEMO SHELL' : 'LIVE SHELL',
                      style: PlanoraTypography.monoTag.copyWith(
                        color: PlanoraColors.accent,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'Warm Architectural Utility',
            style: PlanoraTypography.headlineMedium.copyWith(
              color: PlanoraColors.ctaDarkInk,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Unified Flutter shell for Android, iOS & Chrome Web. No placeholder trips are faked before Phase 1 Firestore integration.',
            style: PlanoraTypography.bodySmall.copyWith(
              color: PlanoraColors.ctaDarkInk.withValues(alpha: 0.78),
            ),
          ),
          const SizedBox(height: 14),
          PlanoraButton(
            label: 'Inspect Tokens & 6 States',
            icon: LucideIcons.layers,
            variant: PlanoraButtonVariant.accent,
            compact: true,
            onPressed: onOpenDesignSystem,
          ),
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: PlanoraTypography.monoTag.copyWith(
            color: PlanoraColors.inkMuted,
            fontSize: 9.5,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          style: PlanoraTypography.titleMedium.copyWith(
            color: valueColor ?? PlanoraColors.inkPrimary,
          ),
        ),
      ],
    );
  }
}
