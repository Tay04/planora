import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../../../core/theme/planora_assets.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/widgets/loading_button.dart';
import '../../../core/widgets/planora_button.dart';
import '../../../core/widgets/planora_card.dart';
import '../../../core/widgets/planora_sliding_tabs.dart';
import '../../plan_hub/domain/trip_models.dart';
import 'widgets/planora_route_map.dart';

/// Read-only Version Preview screen:
/// - Reuses [PlanoraRouteMap] (full-screen background) and a 3-state [DraggableScrollableSheet]
/// - Displays the exact historical cover photo, title, dates, stops, routes, times, and notes
/// - Strictly read-only: NO Add Stop, Edit, Invite, Ask AI, or swipe actions
/// - Pinned bottom "Restore This Version" button with secondary confirmation
class VersionPreviewScreen extends ConsumerStatefulWidget {
  const VersionPreviewScreen({
    super.key,
    required this.tripId,
    required this.version,
  });

  final String tripId;
  final TripVersionSnapshot version;

  @override
  ConsumerState<VersionPreviewScreen> createState() =>
      _VersionPreviewScreenState();
}

class _VersionPreviewScreenState extends ConsumerState<VersionPreviewScreen> {
  static const double _collapsedSize = 0.22;
  static const double _halfSize = 0.56;
  static const double _expandedSize = 0.86;

  final DraggableScrollableController _sheetController =
      DraggableScrollableController();
  double _sheetExtent = _halfSize;
  int _selectedTab = 1; // Default to Day 1 so stops & route preview immediately
  String? _selectedStopId;
  bool _restoring = false;
  bool _restoreSuccess = false;

  @override
  void initState() {
    super.initState();
    _sheetController.addListener(_onSheetChanged);
    if (widget.version.stops.isEmpty) {
      _selectedTab = -1; // Show Overview if version had 0 stops
    } else if (!widget.version.stops.any((s) => s.dayIndex == 1)) {
      _selectedTab = widget.version.stops.first.dayIndex;
    }
  }

  @override
  void dispose() {
    _sheetController.removeListener(_onSheetChanged);
    _sheetController.dispose();
    super.dispose();
  }

  void _onSheetChanged() {
    if (!_sheetController.isAttached) return;
    final next = _sheetController.size;
    if ((next - _sheetExtent).abs() > 0.01 && mounted) {
      setState(() => _sheetExtent = next);
    }
  }

  void _cycleSheetState() {
    if (!_sheetController.isAttached) return;
    final target = _sheetExtent < 0.35
        ? _halfSize
        : _sheetExtent < 0.72
            ? _expandedSize
            : _collapsedSize;
    _sheetController.animateTo(
      target,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _confirmAndRestore(
    Trip currentTrip,
    List<TripStop> currentStops,
  ) async {
    if (_restoring) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PlanoraColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: PlanoraRadii.cardBorder,
        ),
        title: Text(
          'Restore this version?',
          style: PlanoraTypography.headlineMedium,
        ),
        content: Text(
          'Your current itinerary will be saved automatically in Version History first. Expenses, member permissions, and invite links will remain unchanged.',
          style: PlanoraTypography.bodySmall,
        ),
        actions: [
          PlanoraButton(
            label: 'Cancel',
            variant: PlanoraButtonVariant.ghost,
            compact: true,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          PlanoraButton(
            key: const ValueKey('confirm-restore-version-btn'),
            label: 'Restore',
            variant: PlanoraButtonVariant.primary,
            compact: true,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _restoring = true);
    try {
      final actor = await resolveVersionActor(ref, currentTrip);
      await ref.read(tripRepositoryProvider).restoreVersionSnapshot(
            currentTrip: currentTrip,
            currentStops: currentStops,
            version: widget.version,
            restoredByUid: actor.uid,
            restoredByName: actor.name,
            restoredByInitials: actor.initials,
            restoredByPhotoUrl: actor.photoUrl,
          );
      if (!mounted) return;
      setState(() {
        _restoring = false;
        _restoreSuccess = true;
      });
      await showBriefButtonSuccessBeat(context);
      if (!mounted) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Restored previous version')),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _restoring = false;
        _restoreSuccess = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to restore version: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tripAsync = ref.watch(tripDetailProvider(widget.tripId));
    final currentStops =
        ref.watch(tripStopsProvider(widget.tripId)).value ?? const <TripStop>[];
    final currentUid = ref.watch(authStateProvider).value?.uid;
    final liveTrip = tripAsync.value;

    if (liveTrip == null) {
      return const Scaffold(
        backgroundColor: PlanoraColors.canvas,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final previewTrip = widget.version.toPreviewTrip(liveTrip);
    final snapshotStops = [...widget.version.stops]
      ..sort((a, b) {
        final d = a.dayIndex.compareTo(b.dayIndex);
        if (d != 0) return d;
        return a.orderRank.compareTo(b.orderRank);
      });

    final isOwner = liveTrip.isOwner(currentUid);

    final dayStops = _selectedTab == -1
        ? snapshotStops
        : snapshotStops.where((s) => s.dayIndex == _selectedTab).toList();
    final safeHeight = MediaQuery.sizeOf(context).height;
    final topInset = MediaQuery.paddingOf(context).top;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final floatingControlsBottom =
        (safeHeight * _sheetExtent).clamp(130.0, safeHeight * 0.72) + 12;

    return Scaffold(
      backgroundColor: PlanoraColors.canvas,
      body: Stack(
        children: [
          // 1. Full-Screen Route Map showing the historical version's stops & routes
          Positioned.fill(
            child: PlanoraRouteMap(
              trip: previewTrip,
              stops: dayStops,
              selectedStopId: _selectedStopId,
              fullScreen: true,
              floatingControlsBottom: floatingControlsBottom,
              showFloatingControls: _sheetExtent < 0.76,
              onStopSelected: (stop) {
                setState(() => _selectedStopId = stop.id);
              },
            ),
          ),

          // 2. Floating Read-Only Top Bar (Back + Read-Only Badge — NO Edit/Invite/Settings)
          Positioned(
            top: topInset + 8,
            left: 12,
            right: 12,
            child: Row(
              children: [
                Material(
                  color: PlanoraColors.surface.withValues(alpha: 0.94),
                  shape: const CircleBorder(),
                  elevation: 2,
                  child: IconButton(
                    key: const ValueKey('version-preview-back-btn'),
                    tooltip: 'Back',
                    icon: const Icon(LucideIcons.chevronLeft, size: 20),
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: PlanoraColors.surface.withValues(alpha: 0.94),
                      borderRadius: PlanoraRadii.pillBorder,
                      border: Border.all(color: PlanoraColors.border),
                      boxShadow: PlanoraShadows.card,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          LucideIcons.history,
                          size: 15,
                          color: PlanoraColors.accentInk,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Version · ${DateFormat('MMM d, HH:mm').format(widget.version.createdAt)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PlanoraTypography.labelLarge.copyWith(
                              fontSize: 12.5,
                              color: PlanoraColors.inkPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 3. Draggable Read-Only Itinerary Sheet
          DraggableScrollableSheet(
            controller: _sheetController,
            initialChildSize: _halfSize,
            minChildSize: _collapsedSize,
            maxChildSize: _expandedSize,
            snap: true,
            snapSizes: const [_collapsedSize, _halfSize, _expandedSize],
            builder: (context, scrollController) {
              return Container(
                decoration: const BoxDecoration(
                  color: PlanoraColors.surface,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                  boxShadow: [
                    BoxShadow(
                      color: Color(0x1F0F172A),
                      blurRadius: 20,
                      offset: Offset(0, -4),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    // Drag Handle
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _cycleSheetState,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                        child: Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: PlanoraColors.borderStrong,
                              borderRadius: PlanoraRadii.pillBorder,
                            ),
                          ),
                        ),
                      ),
                    ),

                    // Horizontal Scrollable Sliding Day Tabs
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Builder(
                          builder: (context) {
                            final hasUnscheduled =
                                snapshotStops.any((s) => s.dayIndex == 0);
                            final tabValues = <int>[
                              -1,
                              for (int d = 1; d <= previewTrip.totalDays; d++) d,
                              if (hasUnscheduled) 0,
                            ];
                            final tabItems = <PlanoraSlidingTabItem>[
                              const PlanoraSlidingTabItem(label: 'Overview'),
                              for (int d = 1; d <= previewTrip.totalDays; d++)
                                PlanoraSlidingTabItem(
                                  label: previewTrip.dayTabLabel(d),
                                ),
                              if (hasUnscheduled)
                                const PlanoraSlidingTabItem(
                                  label: 'Unscheduled',
                                ),
                            ];
                            final activeIdx = tabValues.indexOf(_selectedTab);
                            return PlanoraSlidingTabs(
                              key: const ValueKey(
                                'version-preview-day-sliding-tabs',
                              ),
                              expand: false,
                              scrollable: true,
                              scrollPadding:
                                  const EdgeInsets.symmetric(horizontal: 16),
                              trackColor: PlanoraColors.surfaceSecondary,
                              trackBorderColor: PlanoraColors.border,
                              trackPadding: const EdgeInsets.all(3),
                              indicatorColor: PlanoraColors.accent,
                              activeTextColor: Colors.white,
                              inactiveTextColor: PlanoraColors.inkSecondary,
                              tabPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              tabSpacing: 4,
                              textStyle: PlanoraTypography.labelLarge
                                  .copyWith(fontSize: 12),
                              items: tabItems,
                              selectedIndex: activeIdx >= 0 ? activeIdx : 0,
                              onSelected: (index) => setState(
                                () => _selectedTab = tabValues[index],
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    const Divider(height: 1),

                    // Scrollable Read-Only Content
                    Expanded(
                      child: ListView(
                        controller: scrollController,
                        padding: EdgeInsets.fromLTRB(
                          16,
                          14,
                          16,
                          (isOwner ? 92 : 24) + bottomInset,
                        ),
                        children: _selectedTab == -1
                            ? _buildOverviewContent(previewTrip)
                            : _buildDayStopsContent(previewTrip, dayStops),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),

          // 4. Fixed Bottom "Restore This Version" Bar (Owner ONLY — hidden for Editors & Viewers)
          if (isOwner)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: EdgeInsets.fromLTRB(16, 10, 16, 14 + bottomInset),
                decoration: BoxDecoration(
                  color: PlanoraColors.surface.withValues(alpha: 0.96),
                  border: const Border(
                    top: BorderSide(color: PlanoraColors.border),
                  ),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: LoadingButton(
                      key: const ValueKey('version-preview-restore-btn'),
                      label: 'Restore This Version',
                      loadingLabel: 'Restoring...',
                      successLabel: 'Restored!',
                      icon: LucideIcons.rotateCcw,
                      variant: PlanoraButtonVariant.primary,
                      fullWidth: true,
                      state: _restoring
                          ? LoadingButtonState.loading
                          : (_restoreSuccess
                              ? LoadingButtonState.success
                              : LoadingButtonState.idle),
                      onPressed: !_restoring
                          ? () => _confirmAndRestore(liveTrip, currentStops)
                          : null,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _buildOverviewContent(Trip previewTrip) {
    final cover = previewTrip.coverPhotoUrl?.trim();
    final fallbackAsset = PlanoraAssets.tripThumbnailAsset(
      previewTrip.title,
      previewTrip.destination.city,
    );

    return [
      PlanoraCard(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: PlanoraRadii.mdBorder,
              child: Container(
                width: 64,
                height: 64,
                color: PlanoraColors.accentSoft,
                child: cover != null && cover.isNotEmpty
                    ? Image.network(
                        cover,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Padding(
                          padding: const EdgeInsets.all(8),
                          child: Image.asset(fallbackAsset, fit: BoxFit.contain),
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsets.all(8),
                        child: Image.asset(fallbackAsset, fit: BoxFit.contain),
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    previewTrip.title,
                    style: PlanoraTypography.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    previewTrip.formattedDateRange,
                    style: PlanoraTypography.bodySmall,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${widget.version.stops.length} ${widget.version.stops.length == 1 ? 'stop' : 'stops'} · Saved by ${widget.version.savedByName}',
                    style: PlanoraTypography.bodySmall.copyWith(
                      color: PlanoraColors.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      PlanoraCard(
        backgroundColor: PlanoraColors.surfaceSecondary,
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            const Icon(
              LucideIcons.info,
              size: 16,
              color: PlanoraColors.accentInk,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Change summary: ${widget.version.summary}',
                style: PlanoraTypography.bodySmall.copyWith(
                  color: PlanoraColors.inkPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildDayStopsContent(
    Trip previewTrip,
    List<TripStop> dayStops,
  ) {
    final widgets = <Widget>[
      Text(
        previewTrip.dayHeadingLabel(_selectedTab),
        style: PlanoraTypography.headlineMedium,
      ),
      const SizedBox(height: 12),
    ];

    if (dayStops.isEmpty) {
      widgets.add(
        PlanoraCard(
          padding: const EdgeInsets.all(PlanoraSpacing.lg),
          child: Center(
            child: Text(
              'No activities scheduled for this day in this version.',
              style: PlanoraTypography.bodySmall,
            ),
          ),
        ),
      );
      return widgets;
    }

    for (int i = 0; i < dayStops.length; i++) {
      final stop = dayStops[i];
      final fallbackIcon = PlanoraAssets.stopCategoryAsset(stop.category);
      final img = stop.imageUrl?.trim();
      final isSelected = _selectedStopId == stop.id;

      widgets.add(
        PlanoraCard(
          onTap: () => setState(() => _selectedStopId = stop.id),
          borderColor: isSelected ? PlanoraColors.accent : PlanoraColors.border,
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: PlanoraRadii.mdBorder,
                child: Container(
                  width: 58,
                  height: 58,
                  color: PlanoraColors.surfaceSecondary,
                  child: img != null && img.isNotEmpty
                      ? Image.network(
                          img,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Padding(
                            padding: const EdgeInsets.all(10),
                            child: Image.asset(fallbackIcon, fit: BoxFit.contain),
                          ),
                        )
                      : Padding(
                          padding: const EdgeInsets.all(10),
                          child: Image.asset(fallbackIcon, fit: BoxFit.contain),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      stop.category.toUpperCase(),
                      style: PlanoraTypography.monoTag.copyWith(
                        color: PlanoraColors.sageInk,
                        fontSize: 10,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${i + 1}. ${stop.title}',
                      style: PlanoraTypography.titleSmall,
                    ),
                    if (stop.timeRange.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        stop.timeRange,
                        style: PlanoraTypography.monoTag.copyWith(
                          color: PlanoraColors.inkSecondary,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                    if (stop.note.trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        stop.note,
                        style: PlanoraTypography.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );

      if (i < dayStops.length - 1 && stop.transitToNext != null) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
            child: Row(
              children: [
                const Icon(
                  LucideIcons.footprints,
                  size: 13,
                  color: PlanoraColors.inkMuted,
                ),
                const SizedBox(width: 6),
                Text(
                  stop.transitToNext!.formatted,
                  style: PlanoraTypography.bodySmall.copyWith(
                    color: PlanoraColors.inkMuted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        );
      } else {
        widgets.add(const SizedBox(height: 10));
      }
    }

    return widgets;
  }
}
