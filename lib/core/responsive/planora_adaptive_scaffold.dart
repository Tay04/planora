import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../theme/planora_assets.dart';
import '../theme/planora_colors.dart';
import '../theme/planora_tokens.dart';
import '../theme/planora_typography.dart';
import 'planora_breakpoints.dart';

/// Primary navigation items shared identically across Mobile, Tablet, and Web.
class PlanoraNavDestination {
  const PlanoraNavDestination({
    required this.label,
    required this.shortLabel,
    required this.icon,
    required this.assetPath,
  });

  final String label;
  final String shortLabel;
  final IconData icon;
  final String assetPath;
}

const List<PlanoraNavDestination> planoraDestinations = [
  PlanoraNavDestination(
    label: 'Plan',
    shortLabel: 'PLAN',
    icon: LucideIcons.compass,
    assetPath: PlanoraAssets.navPlans,
  ),
  PlanoraNavDestination(
    label: 'Expense',
    shortLabel: 'EXPENSE',
    icon: LucideIcons.wallet,
    assetPath: PlanoraAssets.navExpenses,
  ),
  PlanoraNavDestination(
    label: 'Ask AI',
    shortLabel: 'ASK AI',
    icon: LucideIcons.sparkles,
    assetPath: PlanoraAssets.navAskAi,
  ),
  PlanoraNavDestination(
    label: 'Profile',
    shortLabel: 'PROFILE',
    icon: LucideIcons.user,
    assetPath: PlanoraAssets.navMy,
  ),
];

/// Adaptive navigation shell:
/// - Compact (< 600dp): Crisp white 4-tab bottom navigation bar with custom PNG icons.
/// - Medium (600-1023dp): Left NavigationRail (88dp) with hairline divider.
/// - Expanded (>= 1024dp): Fixed 248dp crisp white sidebar for Flutter Web.
class PlanoraAdaptiveScaffold extends StatelessWidget {
  const PlanoraAdaptiveScaffold({
    super.key,
    required this.navigationShell,
  });

  final StatefulNavigationShell navigationShell;

  void _onSelectIndex(BuildContext context, int index) {
    // Switch Bottom Navigation branches without accumulating browser/router
    // back history entries so swiping back cannot jump between top-level tabs.
    Router.neglect(context, () {
      navigationShell.goBranch(
        index,
        initialLocation: index == navigationShell.currentIndex,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final layout = context.layoutSize;

    if (layout == PlanoraLayoutSize.compact) {
      return Scaffold(
        backgroundColor: PlanoraColors.canvas,
        body: SafeArea(bottom: false, child: navigationShell),
        bottomNavigationBar: _DockedBottomBar(
          currentIndex: navigationShell.currentIndex,
          onSelect: (index) => _onSelectIndex(context, index),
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
                onSelect: (index) => _onSelectIndex(context, index),
              ),
              const VerticalDivider(width: 1),
              Expanded(child: navigationShell),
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
            onSelect: (index) => _onSelectIndex(context, index),
          ),
          const VerticalDivider(width: 1),
          Expanded(child: navigationShell),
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

  static const Duration _indicatorDuration = Duration(milliseconds: 300);

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final safeIndex = currentIndex.clamp(0, planoraDestinations.length - 1);

    return Container(
      decoration: const BoxDecoration(
        color: PlanoraColors.surface,
        border: Border(
          top: BorderSide(
            color: PlanoraColors.border,
            width: PlanoraStrokes.hairline,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Color(0x0A1B2B3A),
            blurRadius: 14,
            offset: Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: SizedBox(
            height: 54,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final count = planoraDestinations.length;
                final tabWidth = constraints.maxWidth / count;

                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // 1. Sliding Active Indicator (rounded soft light-blue pill)
                    AnimatedPositioned(
                      key: const ValueKey('bottom-nav-sliding-indicator'),
                      duration: reduceMotion ? Duration.zero : _indicatorDuration,
                      curve: Curves.easeOutCubic,
                      left: safeIndex * tabWidth,
                      top: 0,
                      bottom: 0,
                      width: tabWidth,
                      child: IgnorePointer(
                        child: Container(
                          decoration: const BoxDecoration(
                            color: PlanoraColors.accentSoft,
                            borderRadius: PlanoraRadii.mdBorder,
                          ),
                        ),
                      ),
                    ),

                    // 2. Interactive Tabs (Icon Bounce, Tap Feedback & Animated Text)
                    Row(
                      children: List.generate(count, (index) {
                        final item = planoraDestinations[index];
                        final selected = index == safeIndex;

                        return Expanded(
                          child: _AnimatedBottomNavTab(
                            key: ValueKey('bottom-nav-tab-${item.shortLabel}'),
                            item: item,
                            selected: selected,
                            reduceMotion: reduceMotion,
                            onTap: () {
                              if (!kIsWeb) {
                                HapticFeedback.selectionClick();
                              }
                              onSelect(index);
                            },
                          ),
                        );
                      }),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _AnimatedBottomNavTab extends StatefulWidget {
  const _AnimatedBottomNavTab({
    super.key,
    required this.item,
    required this.selected,
    required this.reduceMotion,
    required this.onTap,
  });

  final PlanoraNavDestination item;
  final bool selected;
  final bool reduceMotion;
  final VoidCallback onTap;

  @override
  State<_AnimatedBottomNavTab> createState() => _AnimatedBottomNavTabState();
}

class _AnimatedBottomNavTabState extends State<_AnimatedBottomNavTab>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bounceController;
  late final Animation<double> _bounceScale;
  bool _isPressed = false;

  static const Duration _stateDuration = Duration(milliseconds: 260);
  static const Duration _pressDuration = Duration(milliseconds: 90);

  @override
  void initState() {
    super.initState();
    _bounceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    );
    _bounceScale = TweenSequence<double>([
      TweenSequenceItem<double>(
        tween: Tween<double>(begin: 1.0, end: 0.90)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 25,
      ),
      TweenSequenceItem<double>(
        tween: Tween<double>(begin: 0.90, end: 1.12)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 45,
      ),
      TweenSequenceItem<double>(
        tween: Tween<double>(begin: 1.12, end: 1.0)
            .chain(CurveTween(curve: Curves.easeInOut)),
        weight: 30,
      ),
    ]).animate(_bounceController);
  }

  @override
  void didUpdateWidget(covariant _AnimatedBottomNavTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.selected && widget.selected && !widget.reduceMotion) {
      _triggerBounce();
    }
  }

  void _triggerBounce() {
    if (!mounted || widget.reduceMotion) return;
    _bounceController.forward(from: 0.0);
  }

  @override
  void dispose() {
    _bounceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final reduce = widget.reduceMotion;
    final fg = selected ? PlanoraColors.accent : PlanoraColors.inkSecondary;

    // -3px vertical lift relative to the 26px icon height when active
    final targetSlide = selected && !reduce
        ? const Offset(0, -3.0 / 26.0)
        : Offset.zero;
    final targetActiveScale = selected && !reduce ? 1.1 : 1.0;

    return Semantics(
      button: true,
      selected: selected,
      label: widget.item.label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: PlanoraRadii.mdBorder,
          splashColor: PlanoraColors.accent.withValues(alpha: 0.08),
          highlightColor: Colors.transparent,
          onTapDown: (_) {
            if (!reduce && mounted) setState(() => _isPressed = true);
          },
          onTapUp: (_) {
            if (_isPressed && mounted) setState(() => _isPressed = false);
          },
          onTapCancel: () {
            if (_isPressed && mounted) setState(() => _isPressed = false);
          },
          onTap: () {
            if (_isPressed && mounted) setState(() => _isPressed = false);
            _triggerBounce();
            widget.onTap();
          },
          child: AnimatedScale(
            scale: _isPressed && !reduce ? 0.94 : 1.0,
            duration: reduce ? Duration.zero : _pressDuration,
            curve: Curves.easeOut,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSlide(
                    offset: targetSlide,
                    duration: reduce ? Duration.zero : _stateDuration,
                    curve: Curves.easeOutCubic,
                    child: AnimatedScale(
                      scale: targetActiveScale,
                      duration: reduce ? Duration.zero : _stateDuration,
                      curve: Curves.easeOutCubic,
                      child: ScaleTransition(
                        scale: _bounceScale,
                        child: AnimatedOpacity(
                          opacity: selected ? 1.0 : 0.85,
                          duration: reduce ? Duration.zero : _stateDuration,
                          curve: Curves.easeOutCubic,
                          child: Image.asset(
                            widget.item.assetPath,
                            width: 26,
                            height: 26,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  SizedBox(
                    height: 14,
                    child: Center(
                      child: AnimatedDefaultTextStyle(
                        duration: reduce ? Duration.zero : _stateDuration,
                        curve: Curves.easeOutCubic,
                        style: PlanoraTypography.monoTag.copyWith(
                          fontSize: 10,
                          height: 1.2,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                          color: fg,
                        ),
                        child: Text(
                          widget.item.shortLabel,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.fade,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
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
      width: 88,
      color: PlanoraColors.surface,
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        children: [
          Image.asset(
            PlanoraAssets.brandSymbol,
            width: 38,
            height: 38,
            fit: BoxFit.contain,
          ),
          const SizedBox(height: 24),
          ...List.generate(planoraDestinations.length, (index) {
            final item = planoraDestinations[index];
            final selected = index == currentIndex;
            final fg =
                selected ? PlanoraColors.accent : PlanoraColors.inkSecondary;

            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: InkWell(
                onTap: () => onSelect(index),
                borderRadius: PlanoraRadii.mdBorder,
                child: AnimatedContainer(
                  duration: PlanoraDurations.fast,
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    color: selected
                        ? PlanoraColors.accentSoft
                        : Colors.transparent,
                    borderRadius: PlanoraRadii.mdBorder,
                  ),
                  child: Column(
                    children: [
                      Opacity(
                        opacity: selected ? 1.0 : 0.85,
                        child: Image.asset(
                          item.assetPath,
                          width: 26,
                          height: 26,
                          fit: BoxFit.contain,
                        ),
                      ),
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
    required this.onSelect,
  });

  final int currentIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 248,
      color: PlanoraColors.surface,
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Image.asset(
              PlanoraAssets.planoraLogo,
              height: 36,
              fit: BoxFit.contain,
              alignment: Alignment.centerLeft,
            ),
          ),
          const SizedBox(height: 24),
          Text('WORKSPACE', style: PlanoraTypography.monoKicker),
          const SizedBox(height: 8),
          ...List.generate(planoraDestinations.length, (index) {
            final item = planoraDestinations[index];
            final selected = index == currentIndex;

            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: InkWell(
                onTap: () => onSelect(index),
                borderRadius: PlanoraRadii.mdBorder,
                child: AnimatedContainer(
                  duration: PlanoraDurations.fast,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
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
                      Image.asset(
                        item.assetPath,
                        width: 24,
                        height: 24,
                        fit: BoxFit.contain,
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Text(
                          item.label,
                          overflow: TextOverflow.ellipsis,
                          style: PlanoraTypography.labelLarge.copyWith(
                            color: selected
                                ? PlanoraColors.accentInk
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
          const Spacer(),
        ],
      ),
    );
  }
}
