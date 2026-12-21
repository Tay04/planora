import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../app/app_providers.dart';
import '../../features/plan_hub/domain/trip_models.dart';
import '../theme/planora_colors.dart';
import '../theme/planora_tokens.dart';
import '../theme/planora_typography.dart';
import 'planora_user_avatar.dart';

/// Reusable animated overlapping member avatar group inspired by the
/// Avatar Group Hover Transition:
///
/// - **Default**: Slight circular overlap with crisp ring borders separating
///   members; Solo Trips show a single avatar; extra members beyond
///   [maxVisible] collapse into a `+N` badge.
/// - **Desktop Hover**: Hovering the group smoothly spreads avatars apart over
///   240ms (`Curves.easeOutCubic`); hovering an individual avatar scales it
///   `1.0 -> 1.12`, lifts it vertically by 4px, brings it to the top layer,
///   and shows a concise tooltip (`Name · Role`).
/// - **Mobile Tap**: Tapping the group expands the avatars without triggering
///   enclosing card navigation; tapping an individual avatar highlights it and
///   displays its `Name · Role` tooltip; tapping anywhere outside collapses
///   the group back to its default overlapped stack.
/// - **Layout Stability**: Pre-reserves the full expanded width & vertical
///   lift room so surrounding elements (Trip Title, AI PLAN badge, dates)
///   never shift or overflow.
/// - **Accessibility**: Respects system Reduce Motion
///   (`MediaQuery.disableAnimationsOf`).
class AnimatedAvatarGroup extends ConsumerStatefulWidget {
  const AnimatedAvatarGroup({
    super.key,
    required this.members,
    this.ownerUid,
    this.maxVisible = 3,
    this.avatarSize = 24,
    this.backgroundColor = PlanoraColors.accentSoft,
    this.textColor = PlanoraColors.accentInk,
    this.ringColor = PlanoraColors.surface,
    this.textStyle,
    this.alignment = Alignment.centerLeft,
  });

  final List<TripMember> members;
  final String? ownerUid;
  final int maxVisible;
  final double avatarSize;
  final Color backgroundColor;
  final Color textColor;
  final Color ringColor;
  final TextStyle? textStyle;

  /// Controls whether the collapsed stack anchors on the left (e.g., My Trips
  /// card bottom-left) or on the right (e.g., Trip Details top-right).
  final Alignment alignment;

  @override
  ConsumerState<AnimatedAvatarGroup> createState() =>
      _AnimatedAvatarGroupState();
}

class _AnimatedAvatarGroupState extends ConsumerState<AnimatedAvatarGroup> {
  static const Duration _animDuration = Duration(milliseconds: 240);
  static const Curve _animCurve = Curves.easeOutCubic;
  static const double _hoverScale = 1.12;
  static const double _hoverLiftPx = 4.0;
  static const double _expandedGapPx = 4.0;

  bool _groupHovered = false;
  bool _tapExpanded = false;
  int? _hoveredIndex;
  int? _selectedIndex;

  final Map<int, GlobalKey<TooltipState>> _tooltipKeys = {};

  bool get _isExpanded => _groupHovered || _tapExpanded;

  int? get _activeIndex => _hoveredIndex ?? _selectedIndex;

  GlobalKey<TooltipState> _tooltipKeyFor(int index) {
    return _tooltipKeys.putIfAbsent(index, () => GlobalKey<TooltipState>());
  }

  List<TripMember> _sortedMembers() {
    final list = List<TripMember>.from(widget.members);
    int roleOrder(TripMember m) {
      final isOwner =
          (widget.ownerUid != null && m.uid == widget.ownerUid) ||
          m.role.trim().toLowerCase() == 'owner';
      if (isOwner) return 0;
      if (m.role.trim().toLowerCase() == 'viewer') return 2;
      return 1;
    }

    list.sort((a, b) {
      final r = roleOrder(a).compareTo(roleOrder(b));
      if (r != 0) return r;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return list;
  }

  String _roleLabelFor(TripMember member) {
    final isOwner =
        (widget.ownerUid != null && member.uid == widget.ownerUid) ||
        member.role.trim().toLowerCase() == 'owner';
    if (isOwner) return 'Owner';
    if (member.role.trim().toLowerCase() == 'viewer') return 'Viewer';
    return 'Editor';
  }

  String _displayNameFor(TripMember member, String? currentUid) {
    if (currentUid != null && member.uid == currentUid) {
      final liveName = ref.watch(userProfileProvider).value?.displayName.trim();
      if (liveName != null && liveName.isNotEmpty) return liveName;
    }
    final name = member.name.trim();
    return name.isNotEmpty ? name : 'Member';
  }

  void _collapseAll() {
    if (!_tapExpanded && _selectedIndex == null) return;
    Tooltip.dismissAllToolTips();
    setState(() {
      _tapExpanded = false;
      _selectedIndex = null;
    });
  }

  void _handleGroupBackgroundTap(int totalSlots) {
    if (totalSlots <= 1) {
      _handleAvatarTap(0, totalSlots);
      return;
    }
    if (!_tapExpanded) {
      setState(() => _tapExpanded = true);
    } else {
      _collapseAll();
    }
  }

  void _handleAvatarTap(int index, int totalSlots) {
    // First tap on a collapsed multi-member stack spreads the avatars smoothly.
    if (totalSlots > 1 && !_isExpanded) {
      setState(() {
        _tapExpanded = true;
        _selectedIndex = null;
      });
      return;
    }

    // Tapping an already-selected avatar collapses back; otherwise highlight &
    // show this member's Name · Role tooltip.
    if (_selectedIndex == index) {
      _collapseAll();
      return;
    }

    Tooltip.dismissAllToolTips();
    setState(() {
      _tapExpanded = true;
      _selectedIndex = index;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _tooltipKeyFor(index).currentState?.ensureTooltipVisible();
    });
  }

  @override
  Widget build(BuildContext context) {
    final sorted = _sortedMembers();
    if (sorted.isEmpty) return const SizedBox.shrink();

    final currentUid = ref.watch(authStateProvider).value?.uid;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final duration = reduceMotion ? Duration.zero : _animDuration;

    final visible = sorted.take(widget.maxVisible).toList();
    final overflowMembers = sorted.length > widget.maxVisible
        ? sorted.sublist(widget.maxVisible)
        : const <TripMember>[];
    final hasOverflow = overflowMembers.isNotEmpty;
    final totalSlots = visible.length + (hasOverflow ? 1 : 0);

    final size = widget.avatarSize;
    final overlapStep = size * 0.68;
    final expandedStep = size + _expandedGapPx;
    final scalePad = ((size * (_hoverScale - 1.0)) / 2).ceilToDouble() + 1.0;

    final collapsedSpan =
        totalSlots == 1 ? size : ((totalSlots - 1) * overlapStep) + size;
    final expandedSpan =
        totalSlots == 1 ? size : ((totalSlots - 1) * expandedStep) + size;

    // Pre-reserve full expanded width and vertical lift room so surrounding
    // Trip Title, AI PLAN label, or Trip Dates never move or overflow.
    final reservedWidth = expandedSpan + (scalePad * 2);
    final reservedHeight = size + _hoverLiftPx + (scalePad * 2);
    final baseTop = _hoverLiftPx + scalePad;
    final anchorRight = widget.alignment.x > 0;

    double leftForIndex(int index) {
      if (_isExpanded) {
        return scalePad + (index * expandedStep);
      }
      if (anchorRight) {
        final startX = reservedWidth - scalePad - collapsedSpan;
        return startX + (index * overlapStep);
      }
      return scalePad + (index * overlapStep);
    }

    final activeIdx = _activeIndex;

    // Paint the hovered/selected slot last so it cleanly floats above neighbors.
    final paintOrder = <int>[
      for (int i = 0; i < totalSlots; i++)
        if (i != activeIdx) i,
      if (activeIdx != null && activeIdx >= 0 && activeIdx < totalSlots)
        activeIdx,
    ];

    Widget buildSlot(int index) {
      final isOverflowSlot = hasOverflow && index == visible.length;
      final isActive = activeIdx == index;
      final lift = (isActive && !reduceMotion) ? _hoverLiftPx : 0.0;
      final scale = (isActive && !reduceMotion) ? _hoverScale : 1.0;

      final String tooltipMessage;
      final Key slotKey;
      final Widget circleWidget;

      if (isOverflowSlot) {
        final names = overflowMembers
            .map((m) => '${_displayNameFor(m, currentUid)} · ${_roleLabelFor(m)}')
            .join(', ');
        tooltipMessage = names;
        slotKey = const ValueKey('avatar-group-overflow-slot');
        circleWidget = Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: PlanoraColors.surfaceSecondary,
            shape: BoxShape.circle,
            border: Border.all(
              color: isActive ? PlanoraColors.accent : widget.ringColor,
              width: 1.5,
            ),
            boxShadow: isActive ? PlanoraShadows.card : null,
          ),
          alignment: Alignment.center,
          child: Text(
            '+${overflowMembers.length}',
            maxLines: 1,
            style: PlanoraTypography.monoTag.copyWith(
              color: PlanoraColors.inkPrimary,
              fontSize: (size * 0.36).clamp(9.0, 11.5),
              fontWeight: FontWeight.w700,
            ),
          ),
        );
      } else {
        final member = visible[index];
        final name = _displayNameFor(member, currentUid);
        final role = _roleLabelFor(member);
        tooltipMessage = '$name · $role';
        slotKey = ValueKey('avatar-group-slot-${member.uid}');
        circleWidget = DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: isActive ? PlanoraShadows.card : null,
          ),
          child: PlanoraUserAvatar(
            uid: member.uid,
            initials: member.initials,
            fallbackPhotoUrl: member.photoUrl,
            size: size,
            backgroundColor: widget.backgroundColor,
            textColor: widget.textColor,
            borderColor: isActive ? PlanoraColors.accent : widget.ringColor,
            borderWidth: 1.5,
            textStyle: widget.textStyle,
          ),
        );
      }

      return AnimatedPositioned(
        key: slotKey,
        duration: duration,
        curve: _animCurve,
        left: leftForIndex(index),
        top: baseTop - lift,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hoveredIndex = index),
          onExit: (_) {
            if (_hoveredIndex == index) {
              setState(() => _hoveredIndex = null);
            }
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _handleAvatarTap(index, totalSlots),
            child: Tooltip(
              key: _tooltipKeyFor(index),
              message: tooltipMessage,
              waitDuration: const Duration(milliseconds: 120),
              preferBelow: false,
              verticalOffset: (size / 2) + 8,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: PlanoraColors.surface,
                borderRadius: PlanoraRadii.smBorder,
                border: Border.all(color: PlanoraColors.borderStrong),
                boxShadow: PlanoraShadows.floating,
              ),
              textStyle: PlanoraTypography.labelLarge.copyWith(
                fontSize: 11.5,
                color: PlanoraColors.inkPrimary,
              ),
              child: AnimatedScale(
                scale: scale,
                duration: duration,
                curve: _animCurve,
                child: circleWidget,
              ),
            ),
          ),
        ),
      );
    }

    return TapRegion(
      onTapOutside: (_) => _collapseAll(),
      child: MouseRegion(
        onEnter: (_) => setState(() => _groupHovered = true),
        onExit: (_) {
          setState(() {
            _groupHovered = false;
            _hoveredIndex = null;
          });
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _handleGroupBackgroundTap(totalSlots),
          child: SizedBox(
            width: reservedWidth,
            height: reservedHeight,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (final i in paintOrder) buildSlot(i),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
