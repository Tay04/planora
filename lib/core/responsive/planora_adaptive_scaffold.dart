import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../app/app_providers.dart';
import '../theme/planora_colors.dart';
import '../theme/planora_tokens.dart';
import '../theme/planora_typography.dart';
import '../widgets/planora_status_tag.dart';
import 'planora_breakpoints.dart';

/// Primary navigation items shared identically across Mobile, Tablet, and Web.
class PlanoraNavDestination {
  const PlanoraNavDestination({
    required this.label,
    required this.shortLabel,
    required this.icon,
  });

  final String label;
  final String shortLabel;
  final IconData icon;
}

const List<PlanoraNavDestination> planoraDestinations = [
  PlanoraNavDestination(
    label: 'Plan',
    shortLabel: 'PLAN',
    icon: LucideIcons.compass,
  ),
  PlanoraNavDestination(
    label: 'Expense',
    shortLabel: 'EXPENSE',
    icon: LucideIcons.wallet,
  ),
  PlanoraNavDestination(
    label: 'Ask AI',
    shortLabel: 'ASK AI',
    icon: LucideIcons.sparkles,
  ),
  PlanoraNavDestination(
    label: 'Profile',
    shortLabel: 'PROFILE',
    icon: LucideIcons.user,
  ),
];

/// Adaptive navigation shell:
/// - Compact (< 600dp): Structure A docked 4-tab bottom utility bar.
/// - Medium (600-1023dp): Left NavigationRail (84dp) with hairline divider.
/// - Expanded (>= 1024dp): Fixed 248dp warm paper sidebar for Flutter Web.
class PlanoraAdaptiveScaffold extends ConsumerWidget {
  const PlanoraAdaptiveScaffold({
    super.key,
    required this.navigationShell,
  });

  final StatefulNavigationShell navigationShell;

  void _onSelectIndex(int index) {
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = context.layoutSize;
    final isDemoMode = ref.watch(offlineDemoModeProvider);

    final bodyWithBanner = Column(
      children: [
        if (isDemoMode) _OfflineDemoBanner(onExit: () {
          ref.read(offlineDemoModeProvider.notifier).setEnabled(false);
        }),
        Expanded(child: navigationShell),
      ],
    );

    if (layout == PlanoraLayoutSize.compact) {
      return Scaffold(
        backgroundColor: PlanoraColors.canvas,
        body: SafeArea(bottom: false, child: bodyWithBanner),
        bottomNavigationBar: _DockedBottomBar(
          currentIndex: navigationShell.currentIndex,
          onSelect: _onSelectIndex,
        ),
      );
    }

    if (layout == PlanoraLayoutSize.medium) {
      return Scaffold(
        backgroundColor: PlanoraColors.canvas,
        body: SafeArea(
          child: Row(
            children: [
              _TabletNavRail(
                currentIndex: navigationShell.currentIndex,
                onSelect: _onSelectIndex,
              ),
              const VerticalDivider(width: 1),
              Expanded(child: bodyWithBanner),
            ],
          ),
        ),
      );
    }

    // Expanded Desktop / Flutter Web (>= 1024dp)
    return Scaffold(
      backgroundColor: PlanoraColors.canvas,
      body: Row(
        children: [
          _DesktopSidebar(
            currentIndex: navigationShell.currentIndex,
            isDemoMode: isDemoMode,
            onSelect: _onSelectIndex,
            onOpenDesignSystem: () => context.push('/design-system'),
            onToggleDemoMode: () =>
                ref.read(offlineDemoModeProvider.notifier).toggle(),
          ),
          const VerticalDivider(width: 1),
          Expanded(child: bodyWithBanner),
        ],
      ),
    );
  }
}

class _OfflineDemoBanner extends StatelessWidget {
  const _OfflineDemoBanner({required this.onExit});

  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: const BoxDecoration(
        color: PlanoraColors.ochreSoft,
        border: Border(
          bottom: BorderSide(color: PlanoraColors.borderStrong),
        ),
      ),
      child: Row(
        children: [
          const Icon(LucideIcons.wifiOff, size: 15, color: PlanoraColors.ochreInk),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'OFFLINE DEMO MODE ACTIVE — Local fixtures only (no live cloud writes)',
              style: PlanoraTypography.monoTag.copyWith(
                color: PlanoraColors.ochreInk,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            onTap: onExit,
            borderRadius: PlanoraRadii.tagBorder,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(
                'EXIT',
                style: PlanoraTypography.monoTag.copyWith(
                  color: PlanoraColors.inkPrimary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DockedBottomBar extends StatelessWidget {
  const _DockedBottomBar({
    required this.currentIndex,
    required this.onSelect,
  });

  final int currentIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: PlanoraColors.surface,
        border: Border(
          top: BorderSide(
            color: PlanoraColors.border,
            width: PlanoraStrokes.hairline,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: List.generate(planoraDestinations.length, (index) {
              final item = planoraDestinations[index];
              final selected = index == currentIndex;
              final fg =
                  selected ? PlanoraColors.accentInk : PlanoraColors.inkMuted;

              return Expanded(
                child: Semantics(
                  button: true,
                  selected: selected,
                  label: item.label,
                  child: InkWell(
                    onTap: () => onSelect(index),
                    borderRadius: PlanoraRadii.smBorder,
                    child: AnimatedContainer(
                      duration: PlanoraDurations.fast,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      decoration: BoxDecoration(
                        color: selected
                            ? PlanoraColors.accentSoft
                            : Colors.transparent,
                        borderRadius: PlanoraRadii.smBorder,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(item.icon, size: 19, color: fg),
                          const SizedBox(height: 4),
                          Text(
                            item.shortLabel,
                            style: PlanoraTypography.monoTag.copyWith(
                              fontSize: 9.5,
                              color: fg,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}

class _TabletNavRail extends StatelessWidget {
  const _TabletNavRail({
    required this.currentIndex,
    required this.onSelect,
  });

  final int currentIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 84,
      color: PlanoraColors.surface,
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: const BoxDecoration(
              color: PlanoraColors.accent,
              borderRadius: PlanoraRadii.smBorder,
            ),
            child: const Icon(LucideIcons.compass, color: Colors.white, size: 18),
          ),
          const SizedBox(height: 24),
          ...List.generate(planoraDestinations.length, (index) {
            final item = planoraDestinations[index];
            final selected = index == currentIndex;
            final fg =
                selected ? PlanoraColors.accentInk : PlanoraColors.inkMuted;

            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: InkWell(
                onTap: () => onSelect(index),
                borderRadius: PlanoraRadii.mdBorder,
                child: AnimatedContainer(
                  duration: PlanoraDurations.fast,
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: selected
                        ? PlanoraColors.accentSoft
                        : Colors.transparent,
                    borderRadius: PlanoraRadii.mdBorder,
                  ),
                  child: Column(
                    children: [
                      Icon(item.icon, size: 20, color: fg),
                      const SizedBox(height: 4),
                      Text(
                        item.shortLabel,
                        style: PlanoraTypography.monoTag.copyWith(
                          fontSize: 9,
                          color: fg,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({
    required this.currentIndex,
    required this.isDemoMode,
    required this.onSelect,
    required this.onOpenDesignSystem,
    required this.onToggleDemoMode,
  });

  final int currentIndex;
  final bool isDemoMode;
  final ValueChanged<int> onSelect;
  final VoidCallback onOpenDesignSystem;
  final VoidCallback onToggleDemoMode;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 248,
      color: PlanoraColors.surface,
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(
                  color: PlanoraColors.accent,
                  borderRadius: PlanoraRadii.smBorder,
                ),
                child: const Icon(
                  LucideIcons.compass,
                  color: Colors.white,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Planora', style: PlanoraTypography.headlineMedium),
                  Text(
                    'TRAVEL PLANNER',
                    style: PlanoraTypography.monoTag.copyWith(
                      color: PlanoraColors.inkMuted,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 24),
          Text('WORKSPACE', style: PlanoraTypography.monoKicker),
          const SizedBox(height: 8),
          ...List.generate(planoraDestinations.length, (index) {
            final item = planoraDestinations[index];
            final selected = index == currentIndex;
            final fg =
                selected ? PlanoraColors.accentInk : PlanoraColors.inkSecondary;

            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: InkWell(
                onTap: () => onSelect(index),
                borderRadius: PlanoraRadii.mdBorder,
                child: AnimatedContainer(
                  duration: PlanoraDurations.fast,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? PlanoraColors.accentSoft
                        : Colors.transparent,
                    borderRadius: PlanoraRadii.mdBorder,
                    border: selected
                        ? Border.all(color: PlanoraColors.accentBorder)
                        : null,
                  ),
                  child: Row(
                    children: [
                      Icon(item.icon, size: 18, color: fg),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Text(
                          item.label,
                          overflow: TextOverflow.ellipsis,
                          style: PlanoraTypography.labelLarge.copyWith(
                            color: selected
                                ? PlanoraColors.inkPrimary
                                : PlanoraColors.inkSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 12),
          Text('SYSTEM', style: PlanoraTypography.monoKicker),
          const SizedBox(height: 8),
          InkWell(
            onTap: onOpenDesignSystem,
            borderRadius: PlanoraRadii.mdBorder,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  const Icon(
                    LucideIcons.palette,
                    size: 18,
                    color: PlanoraColors.inkSecondary,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      'Design System',
                      overflow: TextOverflow.ellipsis,
                      style: PlanoraTypography.labelLarge.copyWith(
                        color: PlanoraColors.inkSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: PlanoraColors.canvas,
              borderRadius: PlanoraRadii.mdBorder,
              border: Border.all(color: PlanoraColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'OFFLINE DEMO',
                        overflow: TextOverflow.ellipsis,
                        style: PlanoraTypography.monoKicker,
                      ),
                    ),
                    const SizedBox(width: 6),
                    PlanoraStatusTag(
                      label: isDemoMode ? 'ON' : 'OFF',
                      tone: isDemoMode
                          ? PlanoraTagTone.ochre
                          : PlanoraTagTone.neutral,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Toggle local defense mode without network calls.',
                  style: PlanoraTypography.bodySmall.copyWith(fontSize: 11.5),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: onToggleDemoMode,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: PlanoraColors.inkPrimary,
                      side: const BorderSide(color: PlanoraColors.borderStrong),
                      shape: const RoundedRectangleBorder(
                        borderRadius: PlanoraRadii.smBorder,
                      ),
                    ),
                    child: Text(
                      isDemoMode ? 'Exit Demo Mode' : 'Enable Demo Mode',
                      style: PlanoraTypography.labelLarge.copyWith(fontSize: 12),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
