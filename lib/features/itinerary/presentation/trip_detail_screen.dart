import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../data/geo_weather_repository.dart';
import '../../../core/theme/planora_assets.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/utils/map_launcher.dart';
import '../../../core/utils/order_rank_utils.dart';
import '../../../core/widgets/animated_avatar_group.dart';
import '../../../core/widgets/animated_navigation_arrow.dart';
import '../../../core/widgets/planora_button.dart';
import '../../../core/widgets/planora_card.dart';
import '../../../core/widgets/planora_pricing_row.dart';
import '../../../core/widgets/planora_sliding_tabs.dart';
import '../../../core/widgets/planora_status_tag.dart';
import '../../ask_ai/presentation/widgets/ask_ai_preference_cards.dart';
import '../../expense_tracker/domain/expense_models.dart';
import '../../expense_tracker/presentation/widgets/linked_place_expenses_sheet.dart';
import '../../expense_tracker/presentation/widgets/log_expense_modal.dart';
import '../../plan_hub/domain/trip_models.dart';
import '../../plan_hub/presentation/widgets/edit_trip_budget_dialog.dart';
import 'itinerary_edit_screen.dart';
import 'widgets/itinerary_sheets.dart';
import 'widgets/planora_route_map.dart';

/// Interactive Full-Screen Map + 3-State Draggable Itinerary Bottom Sheet (`/plan/:tripId`):
/// - Floating Top Navigation Bar: Back | Plan Title (...) | Settings
/// - Full-Screen Map Background with numbered pins, route polylines, and floating Walk/Drive/Locate controls
/// - 3-State Draggable Bottom Sheet (Collapsed / Half / Expanded) with horizontal day tabs & vertical itinerary scroll
/// - Fixed Bottom Action Bar (Add Stop | Edit | Ask AI) that auto-hides when sheet is collapsed
/// - Swipe-left Activity Cards (Move to via Wheel Date Picker, Delete with confirmation) + Pencil Edit Activity Sheet
class TripDetailScreen extends ConsumerStatefulWidget {
  const TripDetailScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<TripDetailScreen> createState() => _TripDetailScreenState();
}

class _TripDetailScreenState extends ConsumerState<TripDetailScreen> {
  static const double _collapsedSize = 0.20;
  static const double _halfSize = 0.52;
  static const double _expandedSize = 0.86;

  final DraggableScrollableController _sheetCtrl =
      DraggableScrollableController();
  final Map<String, GlobalKey> _stopItemKeys = {};

  int _selectedTab = -1; // -1 = Overview, 1..N = Days, 0 = Unscheduled
  bool _routeExpanded = false;
  String? _selectedStopId;
  double _sheetExtent = _halfSize;

  @override
  void dispose() {
    _sheetCtrl.dispose();
    super.dispose();
  }

  GlobalKey _keyForStop(String stopId) =>
      _stopItemKeys.putIfAbsent(stopId, GlobalKey.new);

  void _animateSheetTo(double target) {
    if (!mounted || !_sheetCtrl.isAttached) return;
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.detached) {
      return;
    }
    _sheetCtrl.animateTo(
      target.clamp(_collapsedSize, _expandedSize),
      duration: PlanoraDurations.normal,
      curve: Curves.easeOutCubic,
    );
  }

  void _cycleSheetState() {
    if (_sheetExtent < 0.34) {
      _animateSheetTo(_halfSize);
    } else if (_sheetExtent < 0.70) {
      _animateSheetTo(_expandedSize);
    } else {
      _animateSheetTo(_collapsedSize);
    }
  }

  void _snapNearestSheetState() {
    const snaps = [_collapsedSize, _halfSize, _expandedSize];
    double closest = snaps.first;
    double bestDist = (_sheetExtent - closest).abs();
    for (final s in snaps.skip(1)) {
      final d = (_sheetExtent - s).abs();
      if (d < bestDist) {
        bestDist = d;
        closest = s;
      }
    }
    _animateSheetTo(closest);
  }

  void _focusStopFromMap(TripStop stop) {
    setState(() {
      _selectedStopId = stop.id;
      if (_selectedTab != stop.dayIndex) {
        _selectedTab = stop.dayIndex;
      }
    });
    if (_sheetExtent < 0.42) {
      _animateSheetTo(_halfSize);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final ctx = _stopItemKeys[stop.id]?.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          duration: PlanoraDurations.normal,
          curve: Curves.easeOut,
          alignment: 0.2,
        );
      }
    });
  }

  Future<void> _navigateToStop(
    Trip trip,
    TripStop stop, {
    String travelMode = 'walking',
  }) async {
    double targetLat = stop.lat;
    double targetLng = stop.lng;
    String targetAddress = stop.address;

    final hasConsistentCoords =
        MapLauncher.areCoordinatesConsistentWithDestination(
      stopLat: targetLat,
      stopLng: targetLng,
      destLat: trip.destination.lat,
      destLng: trip.destination.lng,
    );

    if (!hasConsistentCoords) {
      targetLat = 0;
      targetLng = 0;

      final qualifiedQuery = MapLauncher.buildQualifiedQuery(
        title: stop.title,
        address: stop.address,
        city: trip.destination.city,
        country: trip.destination.country,
      );

      if (qualifiedQuery.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Location details are missing for this stop. Please edit the stop to add an address or select a place from search.',
            ),
          ),
        );
        return;
      }

      try {
        final candidates = await ref
            .read(geoWeatherRepositoryProvider)
            .searchPlaces(
              query: qualifiedQuery,
              lat: trip.destination.lat != 0 ? trip.destination.lat : null,
              lng: trip.destination.lng != 0 ? trip.destination.lng : null,
            )
            .timeout(const Duration(seconds: 4));

        for (final candidate in candidates) {
          if (MapLauncher.areCoordinatesConsistentWithDestination(
            stopLat: candidate.lat,
            stopLng: candidate.lng,
            destLat: trip.destination.lat,
            destLng: trip.destination.lng,
            maxDistanceKm: 150,
          )) {
            targetLat = candidate.lat;
            targetLng = candidate.lng;
            if (targetAddress.trim().isEmpty && candidate.address.isNotEmpty) {
              targetAddress = candidate.address;
            }
            if (stop.id.isNotEmpty) {
              unawaited(
                ref
                    .read(tripRepositoryProvider)
                    .updateStop(
                      trip.id,
                      stop.copyWith(
                        lat: targetLat,
                        lng: targetLng,
                        address: targetAddress,
                      ),
                    )
                    .catchError((_) {}),
              );
            }
            break;
          }
        }
      } catch (_) {
        // Fall back to qualified query below.
      }
    }

    final result = await MapLauncher.openDirections(
      lat: targetLat,
      lng: targetLng,
      label: stop.title,
      address: targetAddress,
      city: trip.destination.city,
      country: trip.destination.country,
      travelMode: travelMode,
    );

    if (!result.success && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.errorMessage ??
                'Unable to open maps navigation for "${stop.title}".',
          ),
          action: result.uri != null
              ? SnackBarAction(
                  label: 'Open Maps',
                  onPressed: () {
                    MapLauncher.openDirections(
                      lat: targetLat,
                      lng: targetLng,
                      label: stop.title,
                      address: targetAddress,
                      city: trip.destination.city,
                      country: trip.destination.country,
                      travelMode: travelMode,
                    );
                  },
                )
              : null,
        ),
      );
    }
  }

  void _showToast(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 84),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _openEditBudgetDialog(Trip trip, int spentMinor) async {
    final currentUid = ref.read(authStateProvider).value?.uid;
    if (!trip.isOwner(currentUid)) return;
    final updatedMinor = await showEditTripBudgetDialog(
      context,
      trip: trip,
      currentSpentMinor: spentMinor,
      entryMode: EditBudgetEntryMode.tripOverview,
    );
    if (updatedMinor != null && mounted) {
      final currency = trip.ledgerConfig.settlementCurrency;
      _showToast(
        'Trip budget updated to ${ExpenseMath.formatSymbolMinor(updatedMinor, currency)}',
      );
    }
  }

  void _openTripExpenseTracker(Trip trip) {
    ref.read(selectedExpenseTripIdProvider.notifier).setTripId(trip.id);
    context.go('/expense?tripId=${Uri.encodeQueryComponent(trip.id)}');
  }

  Future<void> _recordAutoVersionSilently({
    required Trip trip,
    required List<TripStop> stops,
    required Trip beforeTrip,
    required List<TripStop> beforeStops,
    required String summary,
  }) async {
    try {
      final actor = await resolveVersionActor(ref, trip);
      if (actor.uid.isEmpty) return;
      await ref.read(tripRepositoryProvider).recordAutoVersion(
            trip: trip.copyWith(stopCount: stops.length),
            stops: stops,
            beforeTrip: beforeTrip,
            beforeStops: beforeStops,
            summary: summary,
            savedByUid: actor.uid,
            savedByName: actor.name,
            savedByInitials: actor.initials,
            savedByPhotoUrl: actor.photoUrl,
          );
    } catch (_) {
      // Non-fatal: itinerary edit itself is already persisted in Firestore.
    }
  }

  Future<void> _refreshStopPricingSilently(Trip trip, TripStop stop) async {
    if (stop.id.isEmpty || stop.title.trim().isEmpty) return;
    try {
      String? travelDate;
      if (!trip.isFlexible && trip.startDate != null && stop.dayIndex >= 1) {
        final d = trip.startDate!.add(Duration(days: stop.dayIndex - 1));
        travelDate = DateFormat('yyyy-MM-dd').format(d);
      }
      final researched =
          await ref.read(askAiRepositoryProvider).researchPlacePricing(
        places: [
          {
            'placeId': stop.id,
            'placeName': stop.title.trim(),
            'city': trip.destination.city.trim(),
            'country': trip.destination.country.trim(),
            'category': stop.category.trim(),
            'travelDate': ?travelDate,
            'ticketType': 'adult',
          },
        ],
      );
      final pricing = researched[stop.id] ??
          researched[stop.title.trim().toLowerCase()];
      if (pricing != null) {
        await ref
            .read(tripRepositoryProvider)
            .updateStop(trip.id, stop.copyWith(pricing: pricing));
      }
    } catch (_) {
      // Non-fatal: stop remains persisted without blocking user interaction.
    }
  }

  Future<void> _openLogExpenseForStop(
    Trip trip,
    TripStop stop, {
    ExpenseItem? existing,
  }) async {
    final currentUid = ref.read(authStateProvider).value?.uid;
    if (currentUid == null || currentUid.isEmpty) return;

    final isCompact = MediaQuery.sizeOf(context).width < 600;
    final bool? saved;
    if (isCompact) {
      saved = await showModalBottomSheet<bool>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (modalCtx) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(modalCtx).bottom,
          ),
          child: SizedBox(
            height: MediaQuery.sizeOf(modalCtx).height * 0.90,
            child: LogExpenseModal(
              trip: trip,
              currentUid: currentUid,
              existing: existing,
              initialLinkedStop: existing == null ? stop : null,
            ),
          ),
        ),
      );
    } else {
      saved = await showDialog<bool>(
        context: context,
        useRootNavigator: true,
        builder: (_) => Dialog(
          backgroundColor: PlanoraColors.surface,
          shape: const RoundedRectangleBorder(
            borderRadius: PlanoraRadii.cardBorder,
            side: BorderSide(color: PlanoraColors.border),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460, maxHeight: 780),
            child: LogExpenseModal(
              trip: trip,
              currentUid: currentUid,
              existing: existing,
              initialLinkedStop: existing == null ? stop : null,
            ),
          ),
        ),
      );
    }
    if (saved == true && mounted) {
      _showToast(
        existing == null
            ? 'Expense saved for "${stop.title}"'
            : 'Expense updated for "${stop.title}"',
      );
    }
  }

  Future<void> _openAddStopSearch(Trip trip, List<TripStop> allStops) async {
    final currentUid = ref.read(authStateProvider).value?.uid;
    if (!trip.canEdit(currentUid)) return;
    final initialDay = _selectedTab < 0 ? 1 : _selectedTab;
    final added = await showPlaceSearchSheet(
      context,
      trip: trip,
      initialDayIndex: initialDay,
      allStops: allStops,
    );
    if (added != null && mounted) {
      setState(() {
        _selectedTab = added.dayIndex;
        _selectedStopId = added.id;
      });
      await _recordAutoVersionSilently(
        trip: trip,
        stops: [...allStops, added],
        beforeTrip: trip,
        beforeStops: allStops,
        summary:
            'Added 1 stop: ${added.title} to ${trip.shortDayLabel(added.dayIndex)}.',
      );
      unawaited(_refreshStopPricingSilently(trip, added));
      _showToast(
        'Added "${added.title}" to ${trip.dayTabLabel(added.dayIndex)}',
      );
    }
  }

  Future<void> _openItineraryEditMode(
    Trip trip,
    List<TripStop> allStops,
  ) async {
    final currentUid = ref.read(authStateProvider).value?.uid;
    if (!trip.canEdit(currentUid)) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ItineraryEditScreen(
          trip: trip,
          initialStops: allStops,
        ),
      ),
    );
    if (saved == true && mounted) {
      _showToast('Itinerary changes saved');
    }
  }

  Future<void> _openEditActivity(
    Trip trip,
    TripStop stop,
    List<TripStop> allStops,
  ) async {
    final currentUid = ref.read(authStateProvider).value?.uid;
    if (!trip.canEdit(currentUid)) return;
    final updated = await showEditActivitySheet(
      context,
      trip: trip,
      stop: stop,
    );
    if (updated != null && mounted) {
      final titleChanged = updated.title.trim() != stop.title.trim();
      final notesChanged = updated.note.trim() != stop.note.trim();
      final timeChanged =
          updated.startTime != stop.startTime || updated.endTime != stop.endTime;
      final labelName = updated.title.trim().isNotEmpty
          ? updated.title.trim()
          : stop.title.trim();
      final dayLabel = trip.shortDayLabel(updated.dayIndex);
      final changeParts = <String>[];
      if (titleChanged) {
        changeParts.add(
          'Renamed "${stop.title.trim()}" to "$labelName" on $dayLabel.',
        );
      }
      if (timeChanged) {
        final oldRange = stop.endTime.isEmpty
            ? stop.startTime
            : '${stop.startTime}–${stop.endTime}';
        final newRange = updated.endTime.isEmpty
            ? updated.startTime
            : '${updated.startTime}–${updated.endTime}';
        changeParts.add(
          "Updated $labelName's time from $oldRange to $newRange.",
        );
      }
      if (notesChanged) {
        changeParts.add('Updated the notes for $labelName on $dayLabel.');
      }
      final summary = changeParts.isEmpty
          ? 'Updated $labelName on $dayLabel.'
          : changeParts.join(' · ');

      final nextStops = allStops
          .map((s) => s.id == updated.id ? updated : s)
          .toList();
      await _recordAutoVersionSilently(
        trip: trip,
        stops: nextStops,
        beforeTrip: trip,
        beforeStops: allStops,
        summary: summary,
      );
      if (titleChanged) {
        unawaited(_refreshStopPricingSilently(trip, updated));
      }
      _showToast('Updated "${updated.title}"');
    }
  }

  Future<void> _moveSingleStop(
    Trip trip,
    TripStop stop,
    List<TripStop> allStops,
  ) async {
    final currentUid = ref.read(authStateProvider).value?.uid;
    if (!trip.canEdit(currentUid)) return;
    final targetDay = await showMoveStopDaySheet(
      context,
      trip: trip,
      currentDayIndex: stop.dayIndex,
      title: 'Move "${stop.title}" to which day?',
    );
    if (targetDay == null || targetDay == stop.dayIndex || !mounted) return;

    final targetRanks = allStops
        .where((s) => s.dayIndex == targetDay)
        .map((s) => s.orderRank)
        .toList();
    final nextRank = OrderRankUtils.computeAppendRank(targetRanks);
    final uid = currentUid ?? stop.updatedBy;
    final movedStop = stop.copyWith(
      dayIndex: targetDay,
      orderRank: nextRank,
      updatedBy: uid,
    );

    await ref.read(tripRepositoryProvider).updateStop(trip.id, movedStop);
    if (!mounted) return;
    setState(() {
      _selectedTab = targetDay;
      _selectedStopId = stop.id;
    });
    final nextStops = allStops
        .map((s) => s.id == movedStop.id ? movedStop : s)
        .toList();
    await _recordAutoVersionSilently(
      trip: trip,
      stops: nextStops,
      beforeTrip: trip,
      beforeStops: allStops,
      summary:
          'Moved ${stop.title} from ${trip.shortDayLabel(stop.dayIndex)} to ${trip.shortDayLabel(targetDay)}.',
    );
    _showToast('Moved "${stop.title}" to ${trip.dayTabLabel(targetDay)}');
  }

  Future<void> _confirmDeleteStop(
    Trip trip,
    TripStop stop,
    List<TripStop> allStops,
  ) async {
    final currentUid = ref.read(authStateProvider).value?.uid;
    if (!trip.canEdit(currentUid)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PlanoraColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: PlanoraRadii.cardBorder,
        ),
        title: Text('Delete Activity?', style: PlanoraTypography.headlineMedium),
        content: Text(
          'Remove "${stop.title}" from your itinerary?',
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
            key: const ValueKey('confirm-delete-stop-btn'),
            label: 'Delete',
            hasError: true,
            compact: true,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref.read(tripRepositoryProvider).deleteStop(trip.id, stop.id);
    final remaining = allStops.where((s) => s.id != stop.id).toList();
    await _recordAutoVersionSilently(
      trip: trip,
      stops: remaining,
      beforeTrip: trip,
      beforeStops: allStops,
      summary:
          'Deleted 1 stop: ${stop.title} from ${trip.shortDayLabel(stop.dayIndex)}.',
    );
    if (mounted) {
      _showToast('Removed "${stop.title}"');
    }
  }

  void _navigateBackToPlan() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/plan');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tripAsync = ref.watch(tripDetailProvider(widget.tripId));
    final stopsAsync = ref.watch(tripStopsProvider(widget.tripId));
    final canPopRoute = context.canPop();

    return PopScope(
      canPop: canPopRoute,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          context.go('/plan');
        }
      },
      child: Scaffold(
        backgroundColor: PlanoraColors.canvas,
        body: tripAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, _) => Center(child: Text('Error loading trip: $err')),
          data: (trip) {
            if (trip == null) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Trip not found',
                      style: PlanoraTypography.headlineMedium,
                    ),
                    const SizedBox(height: 12),
                    PlanoraButton(
                      label: 'Back to Plan',
                      onPressed: _navigateBackToPlan,
                    ),
                  ],
                ),
              );
            }

            final currentUid = ref.watch(authStateProvider).value?.uid;
            final canEdit = trip.canEdit(currentUid);
            final isViewer = trip.isViewer(currentUid);

            final allStops = stopsAsync.value ?? const <TripStop>[];
            final activeDayStops = _selectedTab == -1
                ? allStops.where((s) => s.dayIndex == 1).toList()
                : allStops.where((s) => s.dayIndex == _selectedTab).toList();
            final visibleMapStops =
                _selectedTab == -1 ? allStops : activeDayStops;
            final showBottomBar = _sheetExtent >= 0.30;

            return LayoutBuilder(
              builder: (context, constraints) {
                final viewportH = constraints.maxHeight;
                if (viewportH < 120 || constraints.maxWidth < 160) {
                  return const ColoredBox(color: PlanoraColors.canvas);
                }
                final floatingControlsBottom =
                    (_sheetExtent * viewportH).clamp(72.0, viewportH - 130.0) +
                        10.0;

                return Stack(
                  children: [
                    // Layer 1: Full-Screen Interactive Map Background
                    Positioned.fill(
                      child: PlanoraRouteMap(
                        trip: trip,
                        stops: visibleMapStops,
                        fullScreen: true,
                        selectedStopId: _selectedStopId,
                        floatingControlsBottom: floatingControlsBottom,
                        showFloatingControls: _sheetExtent <= 0.72,
                        onStopSelected: _focusStopFromMap,
                      ),
                    ),

                    // Layer 2: Floating Top Navigation Bar (Back | Plan Title | Invite | Settings)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: SafeArea(
                        bottom: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                          child: Row(
                            children: [
                              _TopNavCircleButton(
                                key: const ValueKey('trip-detail-back-btn'),
                                icon: LucideIcons.arrowLeft,
                                tooltip: 'Back to Plan',
                                onPressed: _navigateBackToPlan,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Container(
                                  height: 40,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                  decoration: BoxDecoration(
                                    color: PlanoraColors.surface
                                        .withValues(alpha: 0.94),
                                    borderRadius: PlanoraRadii.pillBorder,
                                    border: Border.all(
                                      color: PlanoraColors.borderStrong,
                                    ),
                                    boxShadow: PlanoraShadows.card,
                                  ),
                                  alignment: Alignment.centerLeft,
                                  child: Row(
                                    children: [
                                      const Icon(
                                        LucideIcons.mapPin,
                                        size: 14,
                                        color: PlanoraColors.accentInk,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          trip.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: PlanoraTypography.titleSmall,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              _TopNavCircleButton(
                                key: const ValueKey('trip-detail-settings-btn'),
                                icon: LucideIcons.settings,
                                tooltip: 'Plan settings',
                                onPressed: () =>
                                    context.push('/plan/${trip.id}/settings'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    // Layer 3: 3-State Draggable Itinerary Bottom Sheet
                    NotificationListener<DraggableScrollableNotification>(
                      onNotification: (notification) {
                        if ((notification.extent - _sheetExtent).abs() > 0.005) {
                          setState(() => _sheetExtent = notification.extent);
                        }
                        return false;
                      },
                      child: DraggableScrollableSheet(
                        key: const ValueKey('trip-itinerary-sheet'),
                        controller: _sheetCtrl,
                        initialChildSize: _halfSize,
                        minChildSize: _collapsedSize,
                        maxChildSize: _expandedSize,
                        snap: true,
                        snapSizes: const [
                          _collapsedSize,
                          _halfSize,
                          _expandedSize,
                        ],
                        builder: (context, scrollController) {
                          return Container(
                            decoration: BoxDecoration(
                              color: PlanoraColors.surface,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(24),
                              ),
                              border: const Border(
                                top: BorderSide(color: PlanoraColors.border),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: PlanoraColors.inkPrimary
                                      .withValues(alpha: 0.10),
                                  blurRadius: 20,
                                  offset: const Offset(0, -4),
                                ),
                              ],
                            ),
                            child: Column(
                              children: [
                                // Draggable Top Handle + Horizontal Date Tab Bar
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: _cycleSheetState,
                                  onVerticalDragUpdate: (details) {
                                    if (!_sheetCtrl.isAttached ||
                                        viewportH <= 0) {
                                      return;
                                    }
                                    final deltaFraction =
                                        -details.delta.dy / viewportH;
                                    final next = (_sheetExtent + deltaFraction)
                                        .clamp(_collapsedSize, _expandedSize);
                                    _sheetCtrl.jumpTo(next);
                                  },
                                  onVerticalDragEnd: (_) =>
                                      _snapNearestSheetState(),
                                  child: Column(
                                    children: [
                                      const SizedBox(height: 10),
                                      Center(
                                        child: Container(
                                          key: const ValueKey(
                                            'itinerary-sheet-drag-handle',
                                          ),
                                          width: 40,
                                          height: 4.5,
                                          decoration: BoxDecoration(
                                            color: PlanoraColors.borderStrong,
                                            borderRadius:
                                                PlanoraRadii.pillBorder,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                    ],
                                  ),
                                ),

                                // Horizontal Scrollable Sliding Date Tabs (auto-scrolls active tab into view)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Builder(
                                    builder: (context) {
                                      final tabValues = <int>[
                                        -1,
                                        for (int i = 1; i <= trip.totalDays; i++)
                                          i,
                                        0,
                                      ];
                                      final tabItems = <PlanoraSlidingTabItem>[
                                        const PlanoraSlidingTabItem(
                                          key: ValueKey('day-tab-overview'),
                                          label: 'Overview',
                                        ),
                                        for (int i = 1; i <= trip.totalDays; i++)
                                          PlanoraSlidingTabItem(
                                            key: ValueKey('day-tab-$i'),
                                            label: trip.dayTabLabel(i),
                                          ),
                                        const PlanoraSlidingTabItem(
                                          key: ValueKey('day-tab-0'),
                                          label: 'Unscheduled',
                                        ),
                                      ];
                                      final activeIdx =
                                          tabValues.indexOf(_selectedTab);
                                      return PlanoraSlidingTabs(
                                        key: const ValueKey(
                                          'trip-day-sliding-tabs',
                                        ),
                                        indicatorKey: const ValueKey(
                                          'trip-day-sliding-indicator',
                                        ),
                                        expand: false,
                                        scrollable: true,
                                        scrollPadding:
                                            const EdgeInsets.symmetric(
                                          horizontal: 16,
                                        ),
                                        trackColor:
                                            PlanoraColors.surfaceSecondary,
                                        trackBorderColor: PlanoraColors.border,
                                        trackPadding: const EdgeInsets.all(3),
                                        indicatorColor: PlanoraColors.accent,
                                        activeTextColor: Colors.white,
                                        inactiveTextColor:
                                            PlanoraColors.inkSecondary,
                                        tabPadding: const EdgeInsets.symmetric(
                                          horizontal: 13,
                                          vertical: 7,
                                        ),
                                        tabSpacing: 4,
                                        textStyle: PlanoraTypography.labelLarge
                                            .copyWith(fontSize: 12.5),
                                        items: tabItems,
                                        selectedIndex:
                                            activeIdx >= 0 ? activeIdx : 0,
                                        onSelected: (index) => setState(
                                          () => _selectedTab = tabValues[index],
                                        ),
                                      );
                                    },
                                  ),
                                ),
                                const SizedBox(height: 8),
                                const Divider(height: 1),

                                // Vertically Scrollable Itinerary Content
                                Expanded(
                                  child: ListView(
                                    controller: scrollController,
                                    padding: const EdgeInsets.fromLTRB(
                                      16,
                                      14,
                                      16,
                                      20,
                                    ),
                                    children: [
                                      Center(
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(
                                            maxWidth: 760,
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              // Trip Date Metadata & Members Row
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Text(
                                                          trip.formattedDateRange
                                                              .toUpperCase(),
                                                          style: PlanoraTypography
                                                              .monoTag
                                                              .copyWith(
                                                            color: PlanoraColors
                                                                .inkSecondary,
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          height: 2,
                                                        ),
                                                        Text(
                                                          '${trip.destination.city} · ${allStops.length} ${allStops.length == 1 ? 'place' : 'places'}',
                                                          style:
                                                              PlanoraTypography
                                                                  .bodySmall,
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  if (isViewer) ...[
                                                    const PlanoraStatusTag(
                                                      key: ValueKey(
                                                        'trip-detail-viewer-badge',
                                                      ),
                                                      label: 'VIEWER',
                                                      tone: PlanoraTagTone
                                                          .lavender,
                                                    ),
                                                    const SizedBox(width: 6),
                                                  ],
                                                  AnimatedAvatarGroup(
                                                    key: ValueKey(
                                                      'trip-detail-avatar-group-${trip.id}',
                                                    ),
                                                    members: trip.members.values
                                                        .toList(),
                                                    ownerUid: trip.createdBy,
                                                    maxVisible: 3,
                                                    avatarSize: 26,
                                                    backgroundColor:
                                                        PlanoraColors.accent,
                                                    textColor: Colors.white,
                                                    ringColor:
                                                        PlanoraColors.surface,
                                                    textStyle: PlanoraTypography
                                                        .monoTag
                                                        .copyWith(
                                                      color: Colors.white,
                                                      fontSize: 9.5,
                                                    ),
                                                    alignment:
                                                        Alignment.centerRight,
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 14),
                                              if (_selectedTab == -1)
                                                _buildOverviewBody(
                                                  trip,
                                                  allStops,
                                                  canEdit: canEdit,
                                                )
                                              else
                                                _buildDailyBody(
                                                  trip,
                                                  activeDayStops,
                                                  allStops,
                                                  canEdit: canEdit,
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),

                                // Fixed Bottom Action Bar (Add Stop | Edit | Ask AI)
                                // Auto-hides smoothly when sheet is collapsed
                                AnimatedCrossFade(
                                  duration: PlanoraDurations.fast,
                                  crossFadeState: showBottomBar
                                      ? CrossFadeState.showFirst
                                      : CrossFadeState.showSecond,
                                  firstChild: Container(
                                    key: const ValueKey(
                                      'trip-bottom-action-bar',
                                    ),
                                    width: double.infinity,
                                    padding: EdgeInsets.fromLTRB(
                                      16,
                                      10,
                                      16,
                                      12 + MediaQuery.paddingOf(context).bottom,
                                    ),
                                    decoration: const BoxDecoration(
                                      color: PlanoraColors.surface,
                                      border: Border(
                                        top: BorderSide(
                                          color: PlanoraColors.border,
                                        ),
                                      ),
                                    ),
                                    child: Center(
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 760,
                                        ),
                                        child: Row(
                                          children: [
                                            if (canEdit) ...[
                                              Expanded(
                                                child: PlanoraButton(
                                                  key: const ValueKey(
                                                    'bottom-add-stop-btn',
                                                  ),
                                                  label: 'Add Stop',
                                                  icon: LucideIcons.plus,
                                                  variant: PlanoraButtonVariant
                                                      .secondary,
                                                  compact: true,
                                                  fullWidth: true,
                                                  onPressed: () =>
                                                      _openAddStopSearch(
                                                    trip,
                                                    allStops,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: PlanoraButton(
                                                  key: const ValueKey(
                                                    'bottom-edit-itinerary-btn',
                                                  ),
                                                  label: 'Edit',
                                                  icon: LucideIcons.listChecks,
                                                  variant: PlanoraButtonVariant
                                                      .secondary,
                                                  compact: true,
                                                  fullWidth: true,
                                                  onPressed: () =>
                                                      _openItineraryEditMode(
                                                    trip,
                                                    allStops,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                            ],
                                            Expanded(
                                              child: PlanoraButton(
                                                key: const ValueKey(
                                                  'trip-detail-ask-ai-btn',
                                                ),
                                                label: 'Ask AI',
                                                icon: LucideIcons.sparkles,
                                                variant: PlanoraButtonVariant
                                                    .primary,
                                                compact: true,
                                                fullWidth: true,
                                                onPressed: () {
                                                  ref
                                                      .read(
                                                        pendingAiTripContextProvider
                                                            .notifier,
                                                      )
                                                      .setTrip(trip);
                                                  context.go('/ask-ai');
                                                },
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  secondChild: const SizedBox.shrink(),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildOverviewBody(
    Trip trip,
    List<TripStop> allStops, {
    required bool canEdit,
  }) {
    final currentUid = ref.watch(authStateProvider).value?.uid;
    final isOwner = trip.isOwner(currentUid);
    final currency = trip.ledgerConfig.settlementCurrency;
    final fxBundle = ref.watch(fxRatesProvider(currency)).value;
    final expensesAsync = ref.watch(tripExpensesProvider(trip.id));
    final liveExpenses = expensesAsync.value;
    final isSoloTrip = trip.isSoloTrip;
    final spentMinor = liveExpenses != null
        ? (isSoloTrip
            ? liveExpenses.fold<int>(
                0,
                (s, e) =>
                    s +
                    e.incurredMinorForUser(
                      currentUid ?? '',
                      currency,
                      rateToTarget: fxBundle?.strictRateToBase(e.currency),
                    ),
              )
            : liveExpenses.where((e) => !e.isPersonal).fold<int>(
                0,
                (s, e) =>
                    s +
                    e.settledMinorFor(
                      currency,
                      rateToTarget: fxBundle?.strictRateToBase(e.currency),
                    ),
              ))
        : trip.totalSpentMinor;
    final budgetBreakdown = trip.resolveBudgetBreakdown(
      fxRateToSettlement:
          fxBundle?.strictRateToBase(trip.effectiveBudgetCurrency),
      currentUid: currentUid,
    );
    final budgetMinor = isSoloTrip
        ? budgetBreakdown.personalBudgetMinor
        : budgetBreakdown.groupBudgetMinor;
    final remainingMinor = budgetMinor - spentMinor;
    final clampedLeftMinor = remainingMinor < 0 ? 0 : remainingMinor;
    final avgMinor = (spentMinor / trip.totalDays).round();
    final ratio = budgetMinor > 0
        ? (spentMinor / budgetMinor).clamp(0.0, 1.0)
        : (spentMinor > 0 ? 1.0 : 0.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (trip.coverPhotoUrl != null && trip.coverPhotoUrl!.isNotEmpty) ...[
          ClipRRect(
            borderRadius: PlanoraRadii.cardBorder,
            child: SizedBox(
              height: 140,
              width: double.infinity,
              child: Image.network(
                trip.coverPhotoUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        PlanoraCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'ITINERARY OVERVIEW',
                style: PlanoraTypography.monoKicker,
              ),
              const SizedBox(height: 10),
              if (allStops.isEmpty)
                Text(
                  'No stops scheduled yet. Tap Add Stop below to build your itinerary.',
                  style: PlanoraTypography.bodySmall,
                )
              else ...[
                ...List.generate(
                  _routeExpanded ? trip.totalDays : 1,
                  (idx) {
                    final dayNum = idx + 1;
                    final dayStops =
                        allStops.where((s) => s.dayIndex == dayNum).toList();
                    final chain = dayStops.isEmpty
                        ? 'No stops added yet'
                        : dayStops.map((s) => s.title).join(' → ');
                    return Padding(
                      padding: EdgeInsets.only(top: idx == 0 ? 0 : 12),
                      child: NavigationArrowInteraction(
                        child: InkWell(
                          onTap: () => setState(() => _selectedTab = dayNum),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      trip.dayHeadingLabel(dayNum),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PlanoraTypography.titleSmall,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const AnimatedNavigationArrow(
                                    icon: LucideIcons.chevronRight,
                                    size: 16,
                                    color: PlanoraColors.inkMuted,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(chain, style: PlanoraTypography.bodySmall),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
                if (trip.totalDays > 1) ...[
                  const SizedBox(height: 10),
                  InkWell(
                    onTap: () =>
                        setState(() => _routeExpanded = !_routeExpanded),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _routeExpanded
                              ? LucideIcons.chevronUp
                              : LucideIcons.chevronDown,
                          size: 15,
                          color: PlanoraColors.accentInk,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            _routeExpanded
                                ? 'Show less'
                                : 'Expand all ${trip.totalDays} days',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PlanoraTypography.bodySmall.copyWith(
                              color: PlanoraColors.accentInk,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 1. Created with Planora AI (Owner & Editor only; hidden for Viewer with zero extra gap)
        if (canEdit) ...[
          PlanoraCard(
            key: const ValueKey('overview-planora-ai-card'),
            backgroundColor: PlanoraColors.accentSoft,
            borderColor: PlanoraColors.accentBorder,
            onTap: () {
              ref.read(pendingAiTripContextProvider.notifier).setTrip(trip);
              context.go('/ask-ai');
            },
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Image.asset(
                  PlanoraAssets.mascotAi,
                  width: 34,
                  height: 34,
                  fit: BoxFit.contain,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Created with Planora AI',
                    style: PlanoraTypography.titleSmall,
                  ),
                ),
                const AnimatedNavigationArrow(
                  icon: LucideIcons.chevronRight,
                  size: 16,
                  color: PlanoraColors.accent,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        // 2. Trip Budget Section (tap opens Edit Budget Dialog for Owner only)
        PlanoraCard(
          key: const ValueKey('overview-budget-card'),
          backgroundColor: PlanoraColors.sageSoft,
          borderColor: const Color(0xFFC5E5D0),
          onTap: isOwner ? () => _openEditBudgetDialog(trip, spentMinor) : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _OverviewBudgetStat(
                      label: 'TRIP SPENT',
                      value: ExpenseMath.formatSymbolMinor(
                        spentMinor,
                        currency,
                        compact: true,
                      ),
                    ),
                  ),
                  Expanded(
                    child: _OverviewBudgetStat(
                      label: 'DAILY AVG',
                      value: ExpenseMath.formatSymbolMinor(
                        avgMinor,
                        currency,
                        compact: true,
                      ),
                    ),
                  ),
                  Expanded(
                    child: _OverviewBudgetStat(
                      label: 'REMAINING',
                      value: ExpenseMath.formatSymbolMinor(
                        clampedLeftMinor,
                        currency,
                        compact: true,
                      ),
                      color: remainingMinor >= 0
                          ? PlanoraColors.sageInk
                          : PlanoraColors.danger,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: PlanoraRadii.pillBorder,
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 4,
                  backgroundColor: PlanoraColors.surfaceSecondary,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    remainingMinor >= 0
                        ? PlanoraColors.sage
                        : PlanoraColors.danger,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            'Trip Budget ($currency)',
                            overflow: TextOverflow.ellipsis,
                            style: PlanoraTypography.bodySmall,
                          ),
                        ),
                        if (isOwner) ...[
                          const SizedBox(width: 6),
                          const Icon(
                            LucideIcons.pencil,
                            size: 13,
                            color: PlanoraColors.accentInk,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    remainingMinor >= 0
                        ? '${ExpenseMath.formatSymbolMinor(clampedLeftMinor, currency)} left'
                        : 'Over by ${ExpenseMath.formatSymbolMinor(remainingMinor.abs(), currency)}',
                    style: PlanoraTypography.monoData.copyWith(
                      color: remainingMinor >= 0
                          ? PlanoraColors.inkPrimary
                          : PlanoraColors.danger,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 3. Travel Expense Card
        PlanoraCard(
          key: const ValueKey('overview-travel-expense-card'),
          onTap: () => _openTripExpenseTracker(trip),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'TRAVEL EXPENSE',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PlanoraTypography.monoKicker,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const AnimatedNavigationArrow(
                    icon: LucideIcons.chevronRight,
                    size: 16,
                    color: PlanoraColors.inkMuted,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                ExpenseMath.formatSymbolMinor(spentMinor, currency),
                style: PlanoraTypography.displayHero.copyWith(fontSize: 30),
              ),
              Text(
                remainingMinor >= 0
                    ? '$currency · ${ExpenseMath.formatSymbolMinor(clampedLeftMinor, currency)} remaining of ${ExpenseMath.formatSymbolMinor(budgetMinor, currency, compact: true)} budget'
                    : '$currency · Over budget by ${ExpenseMath.formatSymbolMinor(remainingMinor.abs(), currency)}',
                style: PlanoraTypography.bodySmall,
              ),
              const SizedBox(height: 12),
              PlanoraButton(
                key: const ValueKey('open-expense-tracker-btn'),
                label: 'Open Expense Tracker',
                icon: LucideIcons.wallet,
                variant: PlanoraButtonVariant.softAccent,
                fullWidth: true,
                compact: true,
                onPressed: () => _openTripExpenseTracker(trip),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _openLegTransportPicker(
    Trip trip,
    TripStop fromStop,
    TripStop toStop,
    List<TripStop> allStops,
  ) async {
    final currentUid = ref.read(authStateProvider).value?.uid;
    if (!trip.canEdit(currentUid)) {
      _showToast('Viewers have read-only access and cannot change transport modes.');
      return;
    }
    final chosen = await showModalBottomSheet<TransitInfo>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: PlanoraColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _LegTransportModeSheet(
        fromStop: fromStop,
        toStop: toStop,
        currentTransit: fromStop.transitToNext,
      ),
    );
    if (chosen == null || !mounted) return;

    try {
      final updatedStop = fromStop.copyWith(
        transitToNext: chosen,
        updatedBy: currentUid ?? fromStop.updatedBy,
      );
      await ref.read(tripRepositoryProvider).updateStop(trip.id, updatedStop);
      if (!mounted) return;

      final afterStops = allStops
          .map((s) => s.id == fromStop.id ? updatedStop : s)
          .toList();
      final modeLabel = chosen.mode == 'drive' ? 'Drive' : 'Walk';
      await _recordAutoVersionSilently(
        trip: trip,
        stops: afterStops,
        beforeTrip: trip,
        beforeStops: allStops,
        summary:
            'Updated transport from ${fromStop.title} to ${toStop.title} to $modeLabel (${chosen.formatted}).',
      );
      _showToast('Updated route to ${chosen.formatted}');
    } catch (e) {
      if (!mounted) return;
      _showToast('Unable to update transport mode: $e');
    }
  }

  Widget _buildDailyBody(
    Trip trip,
    List<TripStop> dayStops,
    List<TripStop> allStops, {
    required bool canEdit,
  }) {
    final dayTitle = trip.dayHeadingLabel(_selectedTab);
    final currentUid = ref.watch(authStateProvider).value?.uid ?? '';
    final settlementCurrency = trip.ledgerConfig.settlementCurrency;
    final fxBundle = ref.watch(fxRatesProvider(settlementCurrency)).value;
    final visibleExpenses =
        ref.watch(tripExpensesProvider(trip.id)).value ?? const <ExpenseItem>[];
    final expensesByStopId = <String, List<ExpenseItem>>{};
    for (final exp in visibleExpenses) {
      final aid = exp.activityId?.trim();
      if (aid != null && aid.isNotEmpty) {
        expensesByStopId.putIfAbsent(aid, () => []).add(exp);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _selectedTab == 0
              ? 'BACKLOG · FLEXIBLE'
              : 'DAY ${_selectedTab.toString().padLeft(2, '0')} · ${dayStops.length} ${dayStops.length == 1 ? 'STOP' : 'STOPS'}',
          style: PlanoraTypography.monoKicker,
        ),
        const SizedBox(height: 2),
        Text(dayTitle, style: PlanoraTypography.headlineMedium),
        const SizedBox(height: 12),
        if (_selectedTab >= 1) ...[
          _WeatherAlertBanner(
            trip: trip,
            dayIndex: _selectedTab,
            dayStops: dayStops,
            onSetDates: () => context.push('/plan/${trip.id}/settings'),
          ),
          const SizedBox(height: 12),
        ],
        if (dayStops.isEmpty)
          PlanoraCard(
            padding: const EdgeInsets.all(PlanoraSpacing.lg),
            child: Center(
              child: Column(
                children: [
                  Image.asset(
                    PlanoraAssets.emptyTrips,
                    width: 100,
                    height: 100,
                    fit: BoxFit.contain,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'No stops planned yet',
                    style: PlanoraTypography.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Tap "Add Stop" below to search and add landmarks, cafes, or activities.',
                    textAlign: TextAlign.center,
                    style: PlanoraTypography.bodySmall,
                  ),
                ],
              ),
            ),
          )
        else
          Column(
            children: List.generate(dayStops.length, (i) {
              final stop = dayStops[i];
              final nextStop =
                  i + 1 < dayStops.length ? dayStops[i + 1] : null;
              final isSelected = _selectedStopId == stop.id;
              final linkedExpenses =
                  expensesByStopId[stop.id] ?? const <ExpenseItem>[];
              return Container(
                key: _keyForStop(stop.id),
                child: SwipeableActivityRow(
                  stopId: stop.id,
                  enabled: canEdit,
                  onMoveTo: () => _moveSingleStop(trip, stop, allStops),
                  onDelete: () => _confirmDeleteStop(trip, stop, allStops),
                  child: _TimelineStopRow(
                    index: i + 1,
                    stop: stop,
                    hasNextStop: nextStop != null,
                    isHighlighted: isSelected,
                    showEditButton: canEdit,
                    linkedExpenseCount: linkedExpenses.length,
                    onTap: () => setState(() => _selectedStopId = stop.id),
                    onNavigate: () => _navigateToStop(trip, stop),
                    onEdit: () => _openEditActivity(trip, stop, allStops),
                    onLogExpense: () => _openLogExpenseForStop(trip, stop),
                    onViewExpenses: linkedExpenses.isNotEmpty
                        ? () => showLinkedPlaceExpensesSheet(
                              context,
                              trip: trip,
                              stop: stop,
                              linkedExpenses: linkedExpenses,
                              currentUid: currentUid,
                              settlementCurrency: settlementCurrency,
                              fxBundle: fxBundle,
                              onLogAnother: () =>
                                  _openLogExpenseForStop(trip, stop),
                              onEditExpense: (item) => _openLogExpenseForStop(
                                trip,
                                stop,
                                existing: item,
                              ),
                              onDeleteExpense: (item) async {
                                await ref
                                    .read(expenseRepositoryProvider)
                                    .deleteExpense(trip.id, item);
                                if (mounted) {
                                  _showToast('Deleted "${item.title}"');
                                }
                              },
                            )
                        : null,
                    onTransitTap: (canEdit && nextStop != null)
                        ? () => _openLegTransportPicker(
                              trip,
                              stop,
                              nextStop,
                              allStops,
                            )
                        : null,
                  ),
                ),
              );
            }),
          ),
      ],
    );
  }
}

class _TopNavCircleButton extends StatelessWidget {
  const _TopNavCircleButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: PlanoraColors.surface.withValues(alpha: 0.94),
        shape: const CircleBorder(),
        elevation: 2,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: PlanoraColors.borderStrong),
            ),
            child: Icon(icon, size: 18, color: PlanoraColors.inkPrimary),
          ),
        ),
      ),
    );
  }
}

/// Activity card with photo, category, number & title, time, note, Navigate,
/// and Edit (pencil) button — Delete icon removed in favor of Swipe Left actions!
class _TimelineStopRow extends StatelessWidget {
  const _TimelineStopRow({
    required this.index,
    required this.stop,
    required this.isHighlighted,
    required this.onTap,
    required this.onNavigate,
    required this.onEdit,
    this.onLogExpense,
    this.linkedExpenseCount = 0,
    this.onViewExpenses,
    this.hasNextStop = false,
    this.showEditButton = true,
    this.onTransitTap,
  });

  final int index;
  final TripStop stop;
  final bool hasNextStop;
  final bool isHighlighted;
  final VoidCallback onTap;
  final VoidCallback onNavigate;
  final VoidCallback onEdit;
  final VoidCallback? onLogExpense;
  final int linkedExpenseCount;
  final VoidCallback? onViewExpenses;
  final bool showEditButton;
  final VoidCallback? onTransitTap;

  @override
  Widget build(BuildContext context) {
    final badgeTone = stop.statusBadge == 'BOOKED'
        ? PlanoraTagTone.sage
        : PlanoraTagTone.coral;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: PlanoraRadii.cardBorder,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Real location photo / unified Planora placeholder
              PlanoraStopThumbnail(
                key: ValueKey('trip-stop-thumb-${stop.id}'),
                imageUrl: stop.imageUrl,
                category: stop.category,
                size: 56,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          stop.category.toUpperCase(),
                          style: PlanoraTypography.monoTag.copyWith(
                            color: PlanoraColors.sageInk,
                          ),
                        ),
                        if (stop.statusBadge != null &&
                            stop.statusBadge!.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          PlanoraStatusTag(
                            label: stop.statusBadge!,
                            tone: badgeTone,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$index. ${stop.title}',
                      style: PlanoraTypography.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    PlanoraCard(
                      padding: const EdgeInsets.all(11),
                      backgroundColor: isHighlighted
                          ? PlanoraColors.accentSoft.withValues(alpha: 0.45)
                          : PlanoraColors.surfaceSecondary,
                      borderColor: isHighlighted
                          ? PlanoraColors.accent
                          : PlanoraColors.border,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Text(
                                  stop.timeRange.isNotEmpty
                                      ? stop.timeRange
                                      : 'Flexible time',
                                  style: PlanoraTypography.monoData.copyWith(
                                    fontSize: 11.5,
                                    color: PlanoraColors.inkSecondary,
                                  ),
                                ),
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Tooltip(
                                    message: 'Navigate in Maps',
                                    child: InkWell(
                                      key: ValueKey(
                                        'stop-navigate-btn-${stop.id}',
                                      ),
                                      onTap: onNavigate,
                                      borderRadius: PlanoraRadii.tagBorder,
                                      child: const Padding(
                                        padding: EdgeInsets.all(4),
                                        child: Icon(
                                          LucideIcons.navigation,
                                          size: 15,
                                          color: PlanoraColors.accentInk,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (showEditButton) ...[
                                    const SizedBox(width: 4),
                                    Tooltip(
                                      message: 'Edit activity',
                                      child: InkWell(
                                        key: ValueKey(
                                          'stop-edit-btn-${stop.id}',
                                        ),
                                        onTap: onEdit,
                                        borderRadius: PlanoraRadii.tagBorder,
                                        child: const Padding(
                                          padding: EdgeInsets.all(4),
                                          child: Icon(
                                            LucideIcons.pencil,
                                            size: 15,
                                            color: PlanoraColors.inkSecondary,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                          if (stop.note.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              stop.note,
                              style: PlanoraTypography.bodySmall,
                            ),
                          ],
                          if (stop.pricing != null || onLogExpense != null) ...[
                            const SizedBox(height: 8),
                            const Divider(height: 1),
                            const SizedBox(height: 8),
                            PlanoraPricingRow(
                              key: ValueKey('stop-pricing-row-${stop.id}'),
                              pricing: stop.pricing,
                              category: stop.category,
                              linkedExpenseCount: linkedExpenseCount,
                              onViewExpenses: onViewExpenses,
                              onLogExpense: onLogExpense,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (stop.transitToNext != null || hasNextStop)
          Padding(
            padding: const EdgeInsets.only(left: 68, top: 8, bottom: 12),
            child: InkWell(
              key: ValueKey('stop-transit-btn-${stop.id}'),
              borderRadius: PlanoraRadii.tagBorder,
              onTap: onTransitTap,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: PlanoraColors.surfaceSecondary,
                  borderRadius: PlanoraRadii.tagBorder,
                  border: Border.all(
                    color: onTransitTap != null
                        ? PlanoraColors.accentBorder
                        : PlanoraColors.borderStrong,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      stop.transitToNext?.mode == 'drive'
                          ? LucideIcons.car
                          : LucideIcons.footprints,
                      size: 13,
                      color: onTransitTap != null
                          ? PlanoraColors.accentInk
                          : PlanoraColors.inkMuted,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      stop.transitToNext?.formatted ?? 'Choose transport',
                      style: PlanoraTypography.monoTag.copyWith(
                        color: onTransitTap != null
                            ? PlanoraColors.inkPrimary
                            : PlanoraColors.inkMuted,
                      ),
                    ),
                    if (onTransitTap != null) ...[
                      const SizedBox(width: 4),
                      const Icon(
                        LucideIcons.chevronDown,
                        size: 12,
                        color: PlanoraColors.inkMuted,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          )
        else
          const SizedBox(height: 14),
      ],
    );
  }
}

/// Interactive Walk / Drive selector for a single stop-to-stop leg using the
/// live Geoapify Routing API (`geoWeatherRepositoryProvider.getDirections`).
class _LegTransportModeSheet extends ConsumerStatefulWidget {
  const _LegTransportModeSheet({
    required this.fromStop,
    required this.toStop,
    this.currentTransit,
  });

  final TripStop fromStop;
  final TripStop toStop;
  final TransitInfo? currentTransit;

  @override
  ConsumerState<_LegTransportModeSheet> createState() =>
      _LegTransportModeSheetState();
}

class _LegTransportModeSheetState
    extends ConsumerState<_LegTransportModeSheet> {
  late String _selectedMode;
  bool _loading = true;
  String? _error;
  RouteDirections? _walkRoute;
  RouteDirections? _driveRoute;

  @override
  void initState() {
    super.initState();
    _selectedMode =
        widget.currentTransit?.mode == 'drive' ? 'drive' : 'walk';
    _fetchRoutes();
  }

  Future<void> _fetchRoutes() async {
    final fromValid = widget.fromStop.lat != 0 || widget.fromStop.lng != 0;
    final toValid = widget.toStop.lat != 0 || widget.toStop.lng != 0;
    if (!fromValid || !toValid) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error =
            'Verified coordinates are missing for one of these stops, so live route distance cannot be calculated.';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final repo = ref.read(geoWeatherRepositoryProvider);
      final waypoints = [
        LatLng(widget.fromStop.lat, widget.fromStop.lng),
        LatLng(widget.toStop.lat, widget.toStop.lng),
      ];
      final results = await Future.wait([
        repo.getDirections(waypoints: waypoints, mode: 'walk'),
        repo.getDirections(waypoints: waypoints, mode: 'drive'),
      ]);
      if (!mounted) return;
      setState(() {
        _walkRoute = results[0];
        _driveRoute = results[1];
        _loading = false;
        if (_walkRoute == null && _driveRoute == null) {
          _error =
              'Unable to calculate route options right now. Please try again.';
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error =
            'Unable to calculate route options right now. Please try again.';
      });
    }
  }

  RouteDirections? get _activeRoute =>
      _selectedMode == 'drive' ? _driveRoute : _walkRoute;

  String _formatRoute(String mode, RouteDirections? route) {
    if (route == null) return 'Unavailable';
    final info = TransitInfo(
      mode: mode,
      distanceM: route.totalDistanceM,
      durationMin: route.totalDurationMin,
    );
    return info.formatted;
  }

  @override
  Widget build(BuildContext context) {
    final active = _activeRoute;
    return SafeArea(
      top: false,
      child: Padding(
        key: const ValueKey('leg-transport-mode-sheet'),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: PlanoraColors.borderStrong,
                  borderRadius: PlanoraRadii.pillBorder,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Select Transport Mode',
                    style: PlanoraTypography.headlineMedium,
                  ),
                ),
                /** 
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(LucideIcons.x, size: 18),
                  onPressed: () => Navigator.of(context).pop(null),
                ),
                */
              ],
            ),
            Text(
              '${widget.fromStop.title} → ${widget.toStop.title}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: PlanoraTypography.bodySmall,
            ),
            const SizedBox(height: 14),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 10),
                    Text('Calculating routes...'),
                  ],
                ),
              )
            else if (_error != null)
              PlanoraCard(
                backgroundColor: PlanoraColors.dangerSoft,
                borderColor: PlanoraColors.danger,
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _error!,
                      style: PlanoraTypography.bodySmall
                          .copyWith(color: PlanoraColors.danger),
                    ),
                    const SizedBox(height: 8),
                    PlanoraButton(
                      label: 'Retry',
                      icon: LucideIcons.refreshCw,
                      variant: PlanoraButtonVariant.secondary,
                      compact: true,
                      onPressed: _fetchRoutes,
                    ),
                  ],
                ),
              )
            else ...[
              _TransportOptionTile(
                key: const ValueKey('leg-mode-walk'),
                label: 'Walk',
                subtitle: _formatRoute('walk', _walkRoute),
                icon: LucideIcons.footprints,
                selected: _selectedMode == 'walk',
                enabled: _walkRoute != null,
                onTap: () => setState(() => _selectedMode = 'walk'),
              ),
              const SizedBox(height: 8),
              _TransportOptionTile(
                key: const ValueKey('leg-mode-drive'),
                label: 'Drive',
                subtitle: _formatRoute('drive', _driveRoute),
                icon: LucideIcons.car,
                selected: _selectedMode == 'drive',
                enabled: _driveRoute != null,
                onTap: () => setState(() => _selectedMode = 'drive'),
              ),
            ],
            const SizedBox(height: 16),
            PlanoraButton(
              key: const ValueKey('leg-mode-confirm-btn'),
              label: 'Confirm Transport Mode',
              icon: LucideIcons.check,
              variant: PlanoraButtonVariant.primary,
              fullWidth: true,
              onPressed: (_loading || active == null)
                  ? null
                  : () => Navigator.of(context).pop(
                        TransitInfo(
                          mode: _selectedMode,
                          distanceM: active.totalDistanceM,
                          durationMin: active.totalDurationMin,
                        ),
                      ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TransportOptionTile extends StatelessWidget {
  const _TransportOptionTile({
    super.key,
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: PlanoraRadii.mdBorder,
      onTap: enabled ? onTap : null,
      child: AnimatedContainer(
        duration: PlanoraDurations.fast,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? PlanoraColors.accentSoft : PlanoraColors.canvas,
          borderRadius: PlanoraRadii.mdBorder,
          border: Border.all(
            color: selected ? PlanoraColors.accent : PlanoraColors.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: selected
                    ? PlanoraColors.accent
                    : PlanoraColors.surfaceSecondary,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 17,
                color: selected ? Colors.white : PlanoraColors.inkSecondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: PlanoraTypography.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: PlanoraTypography.monoTag.copyWith(
                      color: selected
                          ? PlanoraColors.accentInk
                          : PlanoraColors.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              const Icon(
                LucideIcons.circleCheck,
                size: 18,
                color: PlanoraColors.accentInk,
              ),
          ],
        ),
      ),
    );
  }
}

class _WeatherAlertBanner extends ConsumerWidget {
  const _WeatherAlertBanner({
    required this.trip,
    required this.dayIndex,
    required this.dayStops,
    required this.onSetDates,
  });

  final Trip trip;
  final int dayIndex;
  final List<TripStop> dayStops;
  final VoidCallback onSetDates;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (trip.isFlexible || trip.startDate == null) {
      return PlanoraCard(
        backgroundColor: PlanoraColors.surfaceSecondary,
        borderColor: PlanoraColors.borderStrong,
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            const Icon(
              LucideIcons.calendarClock,
              size: 17,
              color: PlanoraColors.inkSecondary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'FLEXIBLE DURATION · NO FIXED DATES',
                    style: PlanoraTypography.monoKicker,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Weather forecasts and date-specific opening hours will activate once you add specific travel dates.',
                    style: PlanoraTypography.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            PlanoraButton(
              label: 'Set Dates',
              variant: PlanoraButtonVariant.secondary,
              compact: true,
              onPressed: onSetDates,
            ),
          ],
        ),
      );
    }

    final anchorStop = dayStops.firstWhere(
      (s) => s.lat != 0 || s.lng != 0,
      orElse: () => TripStop(
        id: '',
        dayIndex: dayIndex,
        orderRank: 0,
        title: trip.destination.city,
        category: '',
        startTime: '',
        endTime: '',
        note: '',
        lat: trip.destination.lat,
        lng: trip.destination.lng,
        updatedBy: '',
      ),
    );

    final lat = anchorStop.lat != 0 ? anchorStop.lat : trip.destination.lat;
    final lng = anchorStop.lng != 0 ? anchorStop.lng : trip.destination.lng;
    if (lat == 0 && lng == 0) return const SizedBox.shrink();

    final date = trip.startDate!.add(Duration(days: dayIndex - 1));
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final daysAhead = date.difference(today).inDays;

    if (daysAhead > 7 || daysAhead < -1) {
      return PlanoraCard(
        backgroundColor: PlanoraColors.surfaceSecondary,
        borderColor: PlanoraColors.border,
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Image.asset(
              PlanoraAssets.icWeather,
              width: 30,
              height: 30,
              fit: BoxFit.contain,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Weather forecast is temporarily unavailable for ${DateFormat('d MMM yyyy').format(date)} (outside the 7-day forecast window).',
                style: PlanoraTypography.bodySmall,
              ),
            ),
          ],
        ),
      );
    }

    final dateYmd = DateFormat('yyyy-MM-dd').format(date);

    final forecastAsync = ref.watch(
      dayWeatherProvider((lat: lat, lng: lng, dateYmd: dateYmd)),
    );

    return forecastAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (forecast) {
        if (forecast == null) return const SizedBox.shrink();
        final alert = forecast.rainAlert;
        final isRain = alert.hasRainRisk;

        return PlanoraCard(
          backgroundColor:
              isRain ? PlanoraColors.ochreSoft : PlanoraColors.sageSoft,
          borderColor: isRain ? PlanoraColors.ochre : PlanoraColors.sage,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    isRain ? LucideIcons.cloudRain : LucideIcons.sun,
                    size: 17,
                    color: isRain
                        ? PlanoraColors.ochreInk
                        : PlanoraColors.sageInk,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isRain ? 'WEATHER ALERT · OPEN-METEO' : 'WEATHER OUTLOOK',
                      overflow: TextOverflow.ellipsis,
                      style: PlanoraTypography.monoKicker.copyWith(
                        color: isRain
                            ? PlanoraColors.ochreInk
                            : PlanoraColors.sageInk,
                      ),
                    ),
                  ),
                  PlanoraStatusTag(
                    label:
                        '${forecast.minTempC.round()}°–${forecast.maxTempC.round()}°C',
                    tone: isRain ? PlanoraTagTone.ochre : PlanoraTagTone.sage,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(alert.summary, style: PlanoraTypography.titleSmall),
              const SizedBox(height: 2),
              Text(
                alert.suggestion,
                style: PlanoraTypography.bodySmall.copyWith(
                  color: PlanoraColors.inkPrimary,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _OverviewBudgetStat extends StatelessWidget {
  const _OverviewBudgetStat({
    required this.label,
    required this.value,
    this.color,
  });

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: PlanoraTypography.monoTag.copyWith(
            fontSize: 9.5,
            color: PlanoraColors.inkMuted,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: PlanoraTypography.headlineMedium.copyWith(
            color: color ?? PlanoraColors.inkPrimary,
          ),
        ),
      ],
    );
  }
}
