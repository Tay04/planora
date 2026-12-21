import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../../../core/responsive/planora_breakpoints.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/utils/order_rank_utils.dart';
import '../../../core/widgets/loading_button.dart';
import '../../../core/widgets/planora_button.dart';
import '../../../core/widgets/planora_card.dart';
import '../../ask_ai/presentation/widgets/ask_ai_preference_cards.dart';
import '../../plan_hub/domain/trip_models.dart';
import 'widgets/itinerary_sheets.dart';

/// Dedicated Itinerary Edit Mode (Images 11–12):
/// - Groups all activities by trip day
/// - Shows ONLY title, category & photo (hides time & notes)
/// - Left Checkbox (single & multi-select) + Right Drag Handle (vertical reorder)
/// - Live header selection counter ("4 selected") + top-right Save CTA
/// - Bottom batch action bar ("Move to" & "Delete" — NO Copy button)
/// - Prompts before discarding unsaved edits on exit
class ItineraryEditScreen extends ConsumerStatefulWidget {
  const ItineraryEditScreen({
    super.key,
    required this.trip,
    required this.initialStops,
  });

  final Trip trip;
  final List<TripStop> initialStops;

  @override
  ConsumerState<ItineraryEditScreen> createState() =>
      _ItineraryEditScreenState();
}

class _ItineraryEditScreenState extends ConsumerState<ItineraryEditScreen> {
  final ScrollController _scrollController = ScrollController();
  late List<TripStop> _draftStops;
  late final Map<int, List<String>> _initialOrderByDay;
  late final Set<String> _initialStopIds;
  final Set<String> _selectedIds = {};
  final Set<String> _deletedIds = {};
  String? _draggingStopId;
  bool _saving = false;
  bool _saveSuccess = false;

  Map<int, List<String>> _computeOrderByDay(List<TripStop> stops) {
    final grouped = <int, List<TripStop>>{};
    for (final s in stops) {
      grouped.putIfAbsent(s.dayIndex, () => []).add(s);
    }
    final result = <int, List<String>>{};
    for (final entry in grouped.entries) {
      entry.value.sort((a, b) => a.orderRank.compareTo(b.orderRank));
      result[entry.key] = entry.value.map((s) => s.id).toList();
    }
    return result;
  }

  /// True ONLY when actual itinerary modifications exist (reordering, moving
  /// across days, or deleting stops). Checkbox toggles alone never mark dirty,
  /// and reverting stops back to their original day & order returns false.
  bool get _hasActualChanges {
    if (_deletedIds.isNotEmpty) return true;
    if (_draftStops.length != _initialStopIds.length) return true;
    final currentOrder = _computeOrderByDay(_draftStops);
    final allDays = <int>{..._initialOrderByDay.keys, ...currentOrder.keys};
    for (final day in allDays) {
      final before = _initialOrderByDay[day] ?? const <String>[];
      final after = currentOrder[day] ?? const <String>[];
      if (before.length != after.length) return true;
      for (int i = 0; i < before.length; i++) {
        if (before[i] != after[i]) return true;
      }
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _draftStops = List<TripStop>.from(widget.initialStops)
      ..sort((a, b) {
        final d = a.dayIndex.compareTo(b.dayIndex);
        return d != 0 ? d : a.orderRank.compareTo(b.orderRank);
      });
    _initialStopIds = widget.initialStops.map((s) => s.id).toSet();
    _initialOrderByDay = _computeOrderByDay(widget.initialStops);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  List<int> get _dayGroups {
    final days = [
      for (int d = 1; d <= widget.trip.totalDays; d++) d,
      0,
    ];
    return days;
  }

  List<TripStop> _stopsForDay(int dayIndex) {
    final list = _draftStops.where((s) => s.dayIndex == dayIndex).toList()
      ..sort((a, b) => a.orderRank.compareTo(b.orderRank));
    return list;
  }

  void _toggleSelect(String stopId) {
    setState(() {
      if (!_selectedIds.remove(stopId)) {
        _selectedIds.add(stopId);
      }
    });
  }

  void _reorderWithinDay(int dayIndex, int oldIndex, int newIndex) {
    final dayStops = _stopsForDay(dayIndex);
    if (oldIndex < 0 || oldIndex >= dayStops.length) return;
    if (newIndex < 0 || newIndex >= dayStops.length || newIndex == oldIndex) {
      return;
    }

    final moved = dayStops.removeAt(oldIndex);
    dayStops.insert(newIndex, moved);

    // Reassign clean sequential orderRanks for this day
    final updatedById = <String, TripStop>{};
    for (int i = 0; i < dayStops.length; i++) {
      updatedById[dayStops[i].id] =
          dayStops[i].copyWith(orderRank: (i + 1) * 1000.0);
    }

    setState(() {
      _draftStops = _draftStops
          .map((s) => updatedById[s.id] ?? s)
          .toList();
    });
  }

  Future<void> _batchMoveSelected() async {
    if (_selectedIds.isEmpty) return;
    final firstSelected = _draftStops.firstWhere(
      (s) => _selectedIds.contains(s.id),
      orElse: () => _draftStops.first,
    );

    final targetDay = await showMoveStopDaySheet(
      context,
      trip: widget.trip,
      currentDayIndex: firstSelected.dayIndex,
      title:
          'Move ${_selectedIds.length} ${_selectedIds.length == 1 ? 'stop' : 'stops'} to which day?',
    );
    if (targetDay == null || !mounted) return;

    final existingTargetRanks = _stopsForDay(targetDay)
        .where((s) => !_selectedIds.contains(s.id))
        .map((s) => s.orderRank)
        .toList();
    double nextRank = OrderRankUtils.computeAppendRank(existingTargetRanks);

    final movedById = <String, TripStop>{};
    for (final s in _draftStops) {
      if (_selectedIds.contains(s.id)) {
        movedById[s.id] = s.copyWith(
          dayIndex: targetDay,
          orderRank: nextRank,
        );
        nextRank += 1000.0;
      }
    }

    setState(() {
      _draftStops = _draftStops.map((s) => movedById[s.id] ?? s).toList();
      _selectedIds.clear();
    });
  }

  Future<void> _batchDeleteSelected() async {
    if (_selectedIds.isEmpty) return;
    final count = _selectedIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PlanoraColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: PlanoraRadii.cardBorder,
        ),
        title: Text(
          'Delete $count ${count == 1 ? 'Stop' : 'Stops'}?',
          style: PlanoraTypography.headlineMedium,
        ),
        content: Text(
          'Remove the selected $count ${count == 1 ? 'activity' : 'activities'} from this itinerary? Changes apply when you tap Save.',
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
            label: 'Delete',
            hasError: true,
            compact: true,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _deletedIds.addAll(_selectedIds);
      _draftStops.removeWhere((s) => _selectedIds.contains(s.id));
      _selectedIds.clear();
    });
  }

  Future<bool> _confirmDiscardIfDirty() async {
    if (!_hasActualChanges) return true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PlanoraColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: PlanoraRadii.cardBorder,
        ),
        title: Text('Discard Unsaved Changes?',
            style: PlanoraTypography.headlineMedium),
        content: Text(
          'You have unsaved itinerary edits. Discard them and exit Edit Mode?',
          style: PlanoraTypography.bodySmall,
        ),
        actions: [
          PlanoraButton(
            label: 'Keep Editing',
            variant: PlanoraButtonVariant.ghost,
            compact: true,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          PlanoraButton(
            key: const ValueKey('edit-mode-discard-btn'),
            label: 'Discard',
            hasError: true,
            compact: true,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    return discard == true;
  }

  Future<void> _saveEdits() async {
    if (_saving || !_hasActualChanges) return;
    setState(() => _saving = true);

    try {
      final repo = ref.read(tripRepositoryProvider);
      final actor = await resolveVersionActor(ref, widget.trip);
      if (!widget.trip.canEdit(actor.uid)) {
        if (mounted) {
          setState(() => _saving = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Viewers have read-only access and cannot edit this itinerary.'),
            ),
          );
        }
        return;
      }

      if (_hasActualChanges) {
        await repo.batchCommitItineraryEdits(
          tripId: widget.trip.id,
          updatedStops: _draftStops,
          deletedStopIds: _deletedIds.toList(),
        );

        // Build detailed change summary listing actual stop names and trip dates
        final initialById = {for (final s in widget.initialStops) s.id: s};
        final parts = <String>[];

        if (_deletedIds.isNotEmpty) {
          final deletedByDay = <int, List<String>>{};
          for (final id in _deletedIds) {
            final prev = initialById[id];
            if (prev != null) {
              deletedByDay.putIfAbsent(prev.dayIndex, () => []).add(prev.title);
            }
          }
          for (final entry in deletedByDay.entries) {
            final names = entry.value;
            final dayLabel = widget.trip.shortDayLabel(entry.key);
            parts.add(
              'Deleted ${names.length} ${names.length == 1 ? 'stop' : 'stops'}: ${names.join(', ')} from $dayLabel.',
            );
          }
        }

        final movedGroups = <(int, int), List<String>>{};
        final candidateDays = <int>{};
        for (final s in _draftStops) {
          final prev = initialById[s.id];
          if (prev != null) {
            if (prev.dayIndex != s.dayIndex) {
              movedGroups
                  .putIfAbsent((prev.dayIndex, s.dayIndex), () => [])
                  .add(s.title);
            } else {
              candidateDays.add(s.dayIndex);
            }
          }
        }
        for (final entry in movedGroups.entries) {
          final fromLabel = widget.trip.shortDayLabel(entry.key.$1);
          final toLabel = widget.trip.shortDayLabel(entry.key.$2);
          parts.add(
            'Moved ${entry.value.join(', ')} from $fromLabel to $toLabel.',
          );
        }
        for (final dayIdx in candidateDays.toList()..sort()) {
          final beforeDay = widget.initialStops
              .where((s) => s.dayIndex == dayIdx)
              .toList()
            ..sort((a, b) => a.orderRank.compareTo(b.orderRank));
          final afterDay = _draftStops
              .where((s) => s.dayIndex == dayIdx)
              .toList()
            ..sort((a, b) => a.orderRank.compareTo(b.orderRank));
          final reorderSummary = describeDayReorderChange(
            beforeDayStops: beforeDay,
            afterDayStops: afterDay,
            dayLabel: widget.trip.shortDayLabel(dayIdx),
          );
          if (reorderSummary != null) {
            parts.add(reorderSummary);
          }
        }

        // Only record a new Version History entry when an actual change occurred.
        if (parts.isNotEmpty) {
          final summary = parts.join(' · ');

          await repo.recordAutoVersion(
            trip: widget.trip.copyWith(stopCount: _draftStops.length),
            stops: _draftStops,
            beforeTrip: widget.trip,
            beforeStops: widget.initialStops,
            summary: summary,
            savedByUid: actor.uid,
            savedByName: actor.name,
            savedByInitials: actor.initials,
            savedByPhotoUrl: actor.photoUrl,
          );
        }
      }

      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveSuccess = true;
      });
      await showBriefButtonSuccessBeat(context);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveSuccess = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to save itinerary changes: $e')),
      );
    }
  }

  Widget _buildDragProxy(
    BuildContext context,
    Widget child,
    int index,
    Animation<double> animation,
    bool reduceMotion,
  ) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, proxyChild) {
        final t = reduceMotion
            ? 1.0
            : Curves.easeOutCubic.transform(animation.value);
        final liftY = reduceMotion ? 0.0 : (-2.0 * t);
        final shadowBlur = 6.0 + (18.0 * t);
        final shadowOffsetY = 2.0 + (8.0 * t);
        final shadowAlpha = 0.06 + (0.12 * t);

        return Transform.translate(
          offset: Offset(0, liftY),
          child: Material(
            color: Colors.transparent,
            borderRadius: PlanoraRadii.cardBorder,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: PlanoraRadii.cardBorder,
                boxShadow: [
                  BoxShadow(
                    color: PlanoraColors.inkPrimary.withValues(
                      alpha: shadowAlpha,
                    ),
                    blurRadius: shadowBlur,
                    offset: Offset(0, shadowOffsetY),
                  ),
                  BoxShadow(
                    color: PlanoraColors.accent.withValues(alpha: 0.10 * t),
                    blurRadius: 12.0 * t,
                    spreadRadius: 1.0 * t,
                  ),
                ],
              ),
              child: proxyChild,
            ),
          ),
        );
      },
      child: child,
    );
  }

  Widget _buildEditableStopRow({
    required TripStop stop,
    required int index,
    required bool selected,
    required bool isDragging,
    required bool canEdit,
    required bool reduceMotion,
  }) {
    final bgColor = selected
        ? PlanoraColors.accentSoft
        : PlanoraColors.surface;
    final borderColor = isDragging
        ? PlanoraColors.accent
        : (selected ? PlanoraColors.accent : PlanoraColors.border);

    return Padding(
      key: ValueKey('edit-row-${stop.id}'),
      padding: const EdgeInsets.only(bottom: 8),
      child: AnimatedContainer(
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: PlanoraRadii.cardBorder,
          border: Border.all(
            color: borderColor,
            width: isDragging || selected
                ? PlanoraStrokes.emphasis
                : PlanoraStrokes.hairline,
          ),
          boxShadow: isDragging ? const [] : PlanoraShadows.card,
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: PlanoraRadii.cardBorder,
          child: Row(
            children: [
              // Selection area (Checkbox + photo + category + numbered title).
              // Kept strictly separate from the right drag handle so tapping
              // checkboxes or scrolling never triggers drag-and-drop.
              Expanded(
                child: InkWell(
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(PlanoraRadii.card),
                  ),
                  onTap: canEdit ? () => _toggleSelect(stop.id) : null,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
                    child: Row(
                      children: [
                        Checkbox(
                          key: ValueKey('edit-checkbox-${stop.id}'),
                          value: selected,
                          activeColor: PlanoraColors.accent,
                          shape: const CircleBorder(),
                          onChanged:
                              canEdit ? (_) => _toggleSelect(stop.id) : null,
                        ),
                        PlanoraStopThumbnail(
                          imageUrl: stop.imageUrl,
                          category: stop.category,
                          size: 46,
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
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${index + 1}. ${stop.title}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PlanoraTypography.titleSmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Dedicated immediate-activation (0ms) Drag Handle (>= 48x48px)
              _InstantReorderDragStartListener(
                key: ValueKey('edit-drag-handle-${stop.id}'),
                index: index,
                enabled: canEdit && !_saving,
                child: Semantics(
                  label: 'Reorder ${stop.title}',
                  hint: 'Drag up or down to reorder activity',
                  child: MouseRegion(
                    cursor: !canEdit || _saving
                        ? SystemMouseCursors.basic
                        : (isDragging
                            ? SystemMouseCursors.grabbing
                            : SystemMouseCursors.grab),
                    child: Container(
                      width: 48,
                      height: 48,
                      margin: const EdgeInsets.only(right: 4),
                      color: Colors.transparent,
                      alignment: Alignment.center,
                      child: AnimatedContainer(
                        duration: reduceMotion
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: isDragging
                              ? PlanoraColors.accentSoft
                              : PlanoraColors.surfaceSecondary,
                          borderRadius: PlanoraRadii.smBorder,
                          border: Border.all(
                            color: isDragging
                                ? PlanoraColors.accentBorder
                                : PlanoraColors.border,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          LucideIcons.chevronsUpDown,
                          size: 18,
                          color: isDragging
                              ? PlanoraColors.accent
                              : PlanoraColors.inkMuted,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pad = context.horizontalPadding;
    final currentUid = ref.watch(authStateProvider).value?.uid ?? '';
    final canEdit = widget.trip.canEdit(currentUid);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final headerTitle = _selectedIds.isEmpty
        ? 'Edit Itinerary'
        : '${_selectedIds.length} selected';

    final hasChanges = _hasActualChanges;

    final showBatchActionBar = _selectedIds.isNotEmpty && canEdit;

    return PopScope(
      canPop: !hasChanges,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final shouldDiscard = await _confirmDiscardIfDirty();
        if (shouldDiscard && context.mounted) {
          Navigator.of(context).pop(false);
        }
      },
      child: Scaffold(
        backgroundColor: PlanoraColors.canvas,
        appBar: AppBar(
          leading: IconButton(
            key: const ValueKey('edit-mode-close-btn'),
            tooltip: 'Back',
            icon: const Icon(LucideIcons.arrowLeft),
            onPressed: () async {
              final ok = await _confirmDiscardIfDirty();
              if (ok && context.mounted) Navigator.of(context).pop(false);
            },
          ),
          title: Text(
            headerTitle,
            key: const ValueKey('edit-mode-selection-title'),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: LoadingButton(
                  key: const ValueKey('edit-mode-save-btn'),
                  label: 'Save',
                  loadingLabel: 'Saving...',
                  successLabel: 'Saved!',
                  variant: PlanoraButtonVariant.primary,
                  compact: true,
                  state: _saving
                      ? LoadingButtonState.loading
                      : (_saveSuccess
                          ? LoadingButtonState.success
                          : LoadingButtonState.idle),
                  onPressed: (_saving || !canEdit || !hasChanges)
                      ? null
                      : _saveEdits,
                ),
              ),
            ),
          ],
        ),
        body: SelectionContainer.disabled(
          child: LayoutBuilder(
                builder: (context, constraints) {
                  final availableWidth = constraints.maxWidth;
                  final contentWidth = availableWidth > 720 + (pad * 2)
                      ? 720.0
                      : (availableWidth - pad * 2).clamp(0.0, 720.0);
                  final horizontalInset = ((availableWidth - contentWidth) / 2)
                      .clamp(pad, double.infinity);

                  final slivers = <Widget>[
                    const SliverToBoxAdapter(
                      child: SizedBox(height: PlanoraSpacing.md),
                    ),
                  ];

                  for (final dayIndex in _dayGroups) {
                    final dayStops = _stopsForDay(dayIndex);
                    if (dayIndex == 0 && dayStops.isEmpty) {
                      continue;
                    }

                    final indexByKey = <Key, int>{
                      for (int i = 0; i < dayStops.length; i++)
                        ValueKey('edit-row-${dayStops[i].id}'): i,
                    };

                    // Day section header
                    slivers.add(
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          horizontalInset,
                          0,
                          horizontalInset,
                          8,
                        ),
                        sliver: SliverToBoxAdapter(
                          child: Text(
                            widget.trip.dayHeadingLabel(dayIndex),
                            style: PlanoraTypography.headlineMedium,
                          ),
                        ),
                      ),
                    );

                    if (dayStops.isEmpty) {
                      slivers.add(
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            horizontalInset,
                            0,
                            horizontalInset,
                            20,
                          ),
                          sliver: SliverToBoxAdapter(
                            child: PlanoraCard(
                              padding: const EdgeInsets.all(14),
                              child: Text(
                                'No stops scheduled for this day.',
                                style: PlanoraTypography.bodySmall,
                              ),
                            ),
                          ),
                        ),
                      );
                    } else {
                      // Single-Scrollable SliverReorderableList per day:
                      // - Zero nested scrollview conflict
                      // - Native top/bottom edge auto-scrolling
                      // - Immediate 0ms drag via _InstantReorderDragStartListener
                      slivers.add(
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            horizontalInset,
                            0,
                            horizontalInset,
                            12,
                          ),
                          sliver: SliverReorderableList(
                            key: ValueKey('edit-day-sliver-$dayIndex'),
                            itemCount: dayStops.length,
                            findChildIndexCallback: (key) => indexByKey[key],
                            autoScrollerVelocityScalar: 50,
                            onReorderStart: (idx) {
                              if (idx < 0 || idx >= dayStops.length) return;
                              HapticFeedback.selectionClick();
                              setState(() => _draggingStopId = dayStops[idx].id);
                            },
                            onReorderEnd: (_) {
                              HapticFeedback.selectionClick();
                              if (_draggingStopId != null) {
                                setState(() => _draggingStopId = null);
                              }
                            },
                            onReorderItem: (oldIdx, newIdx) =>
                                _reorderWithinDay(dayIndex, oldIdx, newIdx),
                            proxyDecorator: (child, idx, animation) =>
                                _buildDragProxy(
                              context,
                              child,
                              idx,
                              animation,
                              reduceMotion,
                            ),
                            itemBuilder: (context, idx) {
                              final stop = dayStops[idx];
                              return _buildEditableStopRow(
                                stop: stop,
                                index: idx,
                                selected: _selectedIds.contains(stop.id),
                                isDragging: _draggingStopId == stop.id,
                                canEdit: canEdit,
                                reduceMotion: reduceMotion,
                              );
                            },
                          ),
                        ),
                      );
                    }
                  }

                  slivers.add(
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: showBatchActionBar
                            ? 24
                            : 36 + MediaQuery.paddingOf(context).bottom,
                      ),
                    ),
                  );

                  return CustomScrollView(
                    key: const ValueKey('edit-itinerary-scroll-view'),
                    controller: _scrollController,
                    slivers: slivers,
                  );
                },
          ),
        ),
        // Opaque bottom bar anchored flush to the screen bottom (covering Safe Area)
        // so scrolled itinerary rows never bleed underneath Move to / Delete.
        bottomNavigationBar: showBatchActionBar
            ? Container(
                key: const ValueKey('edit-mode-bottom-action-bar'),
                decoration: const BoxDecoration(
                  color: PlanoraColors.surface,
                  border: Border(
                    top: BorderSide(color: PlanoraColors.border),
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(pad, 12, pad, 14),
                    child: Center(
                      heightFactor: 1.0,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: Row(
                          children: [
                            Expanded(
                              child: PlanoraButton(
                                key: const ValueKey('edit-mode-move-btn'),
                                label: 'Move to',
                                icon: LucideIcons.arrowRightCircle,
                                variant: PlanoraButtonVariant.primary,
                                fullWidth: true,
                                onPressed: _batchMoveSelected,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: PlanoraButton(
                                key: const ValueKey('edit-mode-delete-btn'),
                                label: 'Delete',
                                icon: LucideIcons.trash2,
                                hasError: true,
                                fullWidth: true,
                                onPressed: _batchDeleteSelected,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              )
            : null,
      ),
    );
  }
}

/// Immediate (0ms) drag handle listener for [SliverReorderableList].
///
/// Unlike [ReorderableDelayedDragStartListener] (which imposes a long-press
/// delay) or default [ImmediateMultiDragGestureRecognizer] (which waits for
/// `kTouchSlop` and competes with the outer scroll view on touch screens), this
/// listener claims the gesture arena immediately on pointer down over the drag
/// handle so reordering starts at 0ms with zero gesture conflict.
class _InstantReorderDragStartListener extends ReorderableDragStartListener {
  const _InstantReorderDragStartListener({
    super.key,
    required super.child,
    required super.index,
    super.enabled,
  });

  @override
  MultiDragGestureRecognizer createRecognizer() {
    return _InstantMultiDragGestureRecognizer(debugOwner: this);
  }
}

class _InstantPointerState extends MultiDragPointerState {
  _InstantPointerState(
    super.initialPosition,
    super.kind,
    super.gestureSettings,
  );

  void acceptImmediately() => resolve(GestureDisposition.accepted);

  @override
  void accepted(GestureMultiDragStartCallback starter) {
    starter(initialPosition);
  }
}

class _InstantMultiDragGestureRecognizer extends MultiDragGestureRecognizer {
  _InstantMultiDragGestureRecognizer({super.debugOwner});

  _InstantPointerState? _pendingState;

  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) {
    final state = _InstantPointerState(
      event.position,
      event.kind,
      gestureSettings,
    );
    _pendingState = state;
    return state;
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    final state = _pendingState;
    _pendingState = null;
    state?.acceptImmediately();
  }

  @override
  String get debugDescription => 'instant reorder multidrag';
}

/// Computes an accurate, human-readable Version History reorder summary by
/// comparing the before/after 1-based positions of stops that remained on the
/// same day. Returns `null` when no stop actually changed position.
String? describeDayReorderChange({
  required List<TripStop> beforeDayStops,
  required List<TripStop> afterDayStops,
  required String dayLabel,
}) {
  final afterIds = {for (final s in afterDayStops) s.id};
  final beforeIds = {for (final s in beforeDayStops) s.id};

  final beforeCommon =
      beforeDayStops.where((s) => afterIds.contains(s.id)).toList();
  final afterCommon =
      afterDayStops.where((s) => beforeIds.contains(s.id)).toList();

  if (beforeCommon.length < 2 || beforeCommon.length != afterCommon.length) {
    return null;
  }

  final beforePosById = <String, int>{
    for (int i = 0; i < beforeCommon.length; i++) beforeCommon[i].id: i + 1,
  };

  final changed = <({TripStop stop, int from, int to})>[];
  for (int i = 0; i < afterCommon.length; i++) {
    final stop = afterCommon[i];
    final oldPos = beforePosById[stop.id]!;
    final newPos = i + 1;
    if (oldPos != newPos) {
      changed.add((stop: stop, from: oldPos, to: newPos));
    }
  }

  if (changed.isEmpty) return null;

  // Case 1: Direct 2-stop swap (e.g., swapped position 4 and position 5)
  if (changed.length == 2 &&
      changed[0].from == changed[1].to &&
      changed[0].to == changed[1].from) {
    final movedUp = changed[0].to < changed[0].from ? changed[0] : changed[1];
    final movedDown = identical(movedUp, changed[0]) ? changed[1] : changed[0];
    return 'Swapped ${movedUp.stop.title} and ${movedDown.stop.title} on $dayLabel.';
  }

  // Case 2: Single item dragged from position A to position B (shifting neighbors by 1)
  final beforeOrderIds = beforeCommon.map((s) => s.id).toList();
  final afterOrderIds = afterCommon.map((s) => s.id).toList();
  for (final candidate in changed) {
    final simulated = List<String>.from(beforeOrderIds);
    final removed = simulated.removeAt(candidate.from - 1);
    simulated.insert(candidate.to - 1, removed);
    var matches = true;
    for (int i = 0; i < simulated.length; i++) {
      if (simulated[i] != afterOrderIds[i]) {
        matches = false;
        break;
      }
    }
    if (matches) {
      return 'Moved ${candidate.stop.title} from position ${candidate.from} to ${candidate.to} on $dayLabel.';
    }
  }

  // Case 3: Multiple independent position changes — list only the stops that actually moved
  final details = changed
      .map((c) => '${c.stop.title} (${c.from} → ${c.to})')
      .join(', ');
  return 'Reordered ${changed.length} stops on $dayLabel: $details.';
}
