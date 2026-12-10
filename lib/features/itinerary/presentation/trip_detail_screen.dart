import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../../../core/responsive/planora_breakpoints.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/utils/map_launcher.dart';
import '../../../core/utils/order_rank_utils.dart';
import '../../../core/widgets/planora_button.dart';
import '../../../core/widgets/planora_card.dart';
import '../../../core/widgets/planora_segmented_bar.dart';
import '../../../core/widgets/planora_status_tag.dart';
import '../../../core/widgets/planora_text_field.dart';
import '../../ask_ai/presentation/widgets/phase4_ai_modals.dart';
import '../../expense_tracker/domain/expense_models.dart';
import '../../plan_hub/domain/trip_models.dart';
import '../../plan_hub/presentation/widgets/edit_trip_budget_dialog.dart';
import '../../plan_hub/presentation/widgets/edit_trip_title_dialog.dart';
import '../data/geo_weather_repository.dart';
import 'widgets/invite_companions_dialog.dart';
import 'widgets/planora_route_map.dart';

/// Unified Plan Overall + Plan Daily screen (`/plan/:tripId`).
/// - Day Tab -1 = Overview (Plan Overall)
/// - Day Tab 1..N = Scheduled Days (Plan Daily with left monospace timestamp rail)
/// - Day Tab 0 = Unscheduled ideas
/// - Desktop Web (>= 1024dp) uses a 50/50 split workspace (Itinerary left, Route Summary right).
class TripDetailScreen extends ConsumerStatefulWidget {
  const TripDetailScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<TripDetailScreen> createState() => _TripDetailScreenState();
}

class _TripDetailScreenState extends ConsumerState<TripDetailScreen> {
  int _selectedTab = -1; // -1 = Overview, 1..N = Days, 0 = Unscheduled
  bool _routeExpanded = false;
  bool _isReorderMode = false;
  bool _showMobileMap = false;
  String? _selectedStopId;

  Future<void> _navigateToStop(
    Trip trip,
    TripStop stop, {
    String travelMode = 'walking',
  }) async {
    double targetLat = stop.lat;
    double targetLng = stop.lng;
    String targetAddress = stop.address;

    final hasConsistentCoords = MapLauncher.areCoordinatesConsistentWithDestination(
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

      // Attempt on-demand Geoapify resolution so we navigate to verified coordinates.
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
            // Persist resolved coordinates back to Firestore (best-effort) so future taps are instant.
            if (stop.id.isNotEmpty) {
              unawaited(
                ref.read(tripRepositoryProvider).updateStop(
                      trip.id,
                      stop.copyWith(
                        lat: targetLat,
                        lng: targetLng,
                        address: targetAddress,
                      ),
                    ).catchError((_) {}),
              );
            }
            break;
          }
        }
      } catch (_) {
        // Gracefully fall back to context-qualified destination query below.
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

  Future<void> _openEditBudgetDialog(Trip trip, int spentMinor) async {
    final updatedMinor = await showEditTripBudgetDialog(
      context,
      trip: trip,
      currentSpentMinor: spentMinor,
    );
    if (updatedMinor != null && mounted) {
      final currency = trip.ledgerConfig.baseCurrency;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Trip budget updated to ${ExpenseMath.formatSymbolMinor(updatedMinor, currency)}',
          ),
        ),
      );
    }
  }

  Future<void> _openAddOrEditStopDialog({
    required Trip trip,
    required List<TripStop> dayStops,
    TripStop? existing,
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _StopEditorDialog(
        trip: trip,
        dayIndex: _selectedTab == -1 ? 1 : _selectedTab,
        dayStops: dayStops,
        existing: existing,
      ),
    );

    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(existing == null ? 'Stop added' : 'Stop updated'),
        ),
      );
    }
  }

  Future<void> _openSetSpecificDatesDialog(
    Trip trip,
    List<TripStop> allStops,
  ) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final initialStart = trip.startDate ?? today.add(const Duration(days: 7));
    final initialEnd = trip.endDate ??
        initialStart.add(Duration(days: (trip.totalDays - 1).clamp(0, 29)));

    final range = await showDateRangePicker(
      context: context,
      firstDate: today,
      lastDate: today.add(const Duration(days: 730)),
      initialDateRange: DateTimeRange(
        start: initialStart.isBefore(today) ? today : initialStart,
        end: initialEnd.isBefore(today)
            ? today.add(Duration(days: (trip.totalDays - 1).clamp(0, 29)))
            : initialEnd,
      ),
    );
    if (range == null || !mounted) return;

    final newDays = range.end.difference(range.start).inDays + 1;
    if (newDays > 30) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Selected range is $newDays days. Trips support up to 30 days.',
          ),
        ),
      );
      return;
    }

    // If new range is shorter than existing scheduled stops, confirm before moving overflow stops to Unscheduled
    final overflowStops =
        allStops.where((s) => s.dayIndex > newDays).toList();
    if (overflowStops.isNotEmpty) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: PlanoraColors.surface,
          title: Text(
            'Adjust Trip Length?',
            style: PlanoraTypography.headlineMedium,
          ),
          content: Text(
            'Your new dates span $newDays ${newDays == 1 ? "day" : "days"}, while ${overflowStops.length} existing ${overflowStops.length == 1 ? "stop is" : "stops are"} scheduled on later days. Move those stops to Unscheduled so nothing is deleted?',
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
              label: 'Move to Unscheduled',
              variant: PlanoraButtonVariant.accent,
              compact: true,
              onPressed: () => Navigator.of(ctx).pop(true),
            ),
          ],
        ),
      );
      if (proceed != true || !mounted) return;

      final repo = ref.read(tripRepositoryProvider);
      for (final stop in overflowStops) {
        await repo.updateStop(trip.id, stop.copyWith(dayIndex: 0));
      }
    }

    final updatedTrip = trip.copyWith(
      travelDateMode: TravelDateMode.specificDates,
      startDate: range.start,
      endDate: range.end,
      tripDuration: newDays,
    );
    await ref.read(tripRepositoryProvider).updateTrip(updatedTrip);

    if (mounted) {
      setState(() {
        if (_selectedTab > newDays) _selectedTab = 1;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Updated dates to ${updatedTrip.formattedDateRange}',
          ),
        ),
      );
    }
  }

  void _navigateBackToPlan() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/plan');
    }
  }

  Future<void> _confirmMoveToTrash(Trip trip) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PlanoraColors.surface,
        title: Text('Move Trip to Trash?', style: PlanoraTypography.headlineMedium),
        content: Text(
          '"${trip.title}" will be moved to Plan Trash in your Profile. You can restore it anytime.',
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
            label: 'Move to Trash',
            hasError: true,
            compact: true,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await ref.read(tripRepositoryProvider).moveTripToTrash(trip.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Trip moved to Plan Trash')),
        );
        _navigateBackToPlan();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tripAsync = ref.watch(tripDetailProvider(widget.tripId));
    final stopsAsync = ref.watch(tripStopsProvider(widget.tripId));
    final pad = context.horizontalPadding;

    final screenWidth = MediaQuery.sizeOf(context).width;
    final useCompactActionsMenu = screenWidth < 340;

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
        appBar: AppBar(
          leading: IconButton(
            key: const ValueKey('trip-detail-back-btn'),
            tooltip: 'Back to Plan',
            icon: const Icon(LucideIcons.chevronLeft),
            onPressed: _navigateBackToPlan,
          ),
        title: Text(
          tripAsync.value?.title ?? 'Trip Details',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (tripAsync.value != null && useCompactActionsMenu)
            PopupMenuButton<String>(
              tooltip: 'Trip options',
              icon: const Icon(LucideIcons.ellipsisVertical, size: 19),
              onSelected: (value) {
                if (value == 'edit-title') {
                  showEditTripTitleDialog(context, tripAsync.value!);
                } else if (value == 'invite') {
                  showDialog<void>(
                    context: context,
                    builder: (_) =>
                        InviteCompanionsDialog(trip: tripAsync.value!),
                  );
                } else if (value == 'trash') {
                  _confirmMoveToTrash(tripAsync.value!);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'edit-title',
                  child: Text('Edit trip title'),
                ),
                PopupMenuItem(
                  value: 'invite',
                  child: Text('Invite companions'),
                ),
                PopupMenuItem(
                  value: 'trash',
                  child: Text('Move trip to trash'),
                ),
              ],
            )
          else if (tripAsync.value != null) ...[
            IconButton(
              tooltip: 'Edit trip title',
              visualDensity: VisualDensity.compact,
              icon: const Icon(LucideIcons.pencil, size: 18),
              onPressed: () =>
                  showEditTripTitleDialog(context, tripAsync.value!),
            ),
            IconButton(
              tooltip: 'Invite companions',
              visualDensity: VisualDensity.compact,
              icon: const Icon(LucideIcons.userPlus, size: 19),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => InviteCompanionsDialog(trip: tripAsync.value!),
              ),
            ),
            IconButton(
              tooltip: 'Move trip to trash',
              visualDensity: VisualDensity.compact,
              icon: const Icon(LucideIcons.trash2, size: 19),
              onPressed: () => _confirmMoveToTrash(tripAsync.value!),
            ),
          ],
          const SizedBox(width: 4),
        ],
      ),
      body: tripAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Error loading trip: $err')),
        data: (trip) {
          if (trip == null) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Trip not found', style: PlanoraTypography.headlineMedium),
                  const SizedBox(height: 12),
                  PlanoraButton(
                    label: 'Back to Plan',
                    onPressed: _navigateBackToPlan,
                  ),
                ],
              ),
            );
          }

          final allStops = stopsAsync.value ?? const <TripStop>[];
          final activeDayStops = _selectedTab == -1
              ? allStops.where((s) => s.dayIndex == 1).toList()
              : allStops.where((s) => s.dayIndex == _selectedTab).toList();

          final itineraryPane = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Trip subtitle & member stack
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          trip.formattedDateRange.toUpperCase(),
                          style: PlanoraTypography.monoTag.copyWith(
                            color: PlanoraColors.inkSecondary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '${trip.destination.city} · ${allStops.length} places',
                              style: PlanoraTypography.bodySmall,
                            ),
                            if (trip.isFlexible)
                              InkWell(
                                borderRadius: PlanoraRadii.tagBorder,
                                onTap: () =>
                                    _openSetSpecificDatesDialog(trip, allStops),
                                child: const PlanoraStatusTag(
                                  label: 'SET DATES',
                                  tone: PlanoraTagTone.coral,
                                  icon: LucideIcons.calendarPlus,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  ...trip.members.values.take(3).map(
                        (m) => Container(
                          width: 28,
                          height: 28,
                          margin: const EdgeInsets.only(left: 4),
                          decoration: const BoxDecoration(
                            color: PlanoraColors.accent,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            m.initials,
                            style: PlanoraTypography.monoTag.copyWith(
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                ],
              ),
              const SizedBox(height: 12),

              // Horizontal Day Tabs
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _DayTabChip(
                      label: 'Overview',
                      selected: _selectedTab == -1,
                      onTap: () => setState(() {
                        _selectedTab = -1;
                        _isReorderMode = false;
                      }),
                    ),
                    ...List.generate(trip.totalDays, (i) {
                      final dayNum = i + 1;
                      return Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: _DayTabChip(
                          key: ValueKey('day-tab-$dayNum'),
                          label: trip.dayTabLabel(dayNum),
                          selected: _selectedTab == dayNum,
                          onTap: () => setState(() {
                            _selectedTab = dayNum;
                            _isReorderMode = false;
                          }),
                        ),
                      );
                    }),
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: _DayTabChip(
                        label: 'Unscheduled',
                        selected: _selectedTab == 0,
                        onTap: () => setState(() {
                          _selectedTab = 0;
                          _isReorderMode = false;
                        }),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 12),

              if (_selectedTab == -1)
                _buildOverviewBody(trip, allStops)
              else
                _buildDailyBody(trip, activeDayStops, allStops),
            ],
          );

          final visibleStops = _selectedTab == -1 ? allStops : activeDayStops;
          final routeMapPanel = PlanoraRouteMap(
            trip: trip,
            stops: visibleStops,
            selectedStopId: _selectedStopId,
            onStopSelected: (stop) => setState(() => _selectedStopId = stop.id),
          );

          if (context.isExpanded) {
            return Padding(
              padding: EdgeInsets.fromLTRB(pad, PlanoraSpacing.sm, pad, 24),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 6,
                    child: SingleChildScrollView(child: itineraryPane),
                  ),
                  const SizedBox(width: PlanoraSpacing.lg),
                  Expanded(flex: 5, child: routeMapPanel),
                ],
              ),
            );
          }

          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(pad, PlanoraSpacing.sm, pad, 36),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Compact & Tablet collapsible interactive Route Map toggle
                Align(
                  alignment: Alignment.centerRight,
                  child: PlanoraButton(
                    label: _showMobileMap ? 'Hide Map' : 'Show Route Map',
                    icon: _showMobileMap ? LucideIcons.eyeOff : LucideIcons.map,
                    variant: _showMobileMap
                        ? PlanoraButtonVariant.softAccent
                        : PlanoraButtonVariant.secondary,
                    compact: true,
                    onPressed: () =>
                        setState(() => _showMobileMap = !_showMobileMap),
                  ),
                ),
                if (_showMobileMap) ...[
                  const SizedBox(height: 10),
                  PlanoraRouteMap(
                    trip: trip,
                    stops: visibleStops,
                    height: 240,
                    selectedStopId: _selectedStopId,
                    onStopSelected: (stop) =>
                        setState(() => _selectedStopId = stop.id),
                  ),
                  const SizedBox(height: 14),
                ] else
                  const SizedBox(height: 8),
                itineraryPane,
              ],
            ),
          );
        },
      ),
      ),
    );
  }

  Widget _buildOverviewBody(Trip trip, List<TripStop> allStops) {
    final expensesAsync = ref.watch(tripExpensesProvider(trip.id));
    final liveExpenses = expensesAsync.value;
    final spentMinor = liveExpenses != null
        ? liveExpenses
            .where((e) => !e.isPrivate)
            .fold<int>(0, (s, e) => s + e.baseAmountMinor)
        : trip.totalSpentMinor;
    final budgetMinor = trip.ledgerConfig.budgetMinor;
    final remainingMinor = (budgetMinor - spentMinor);
    final clampedLeftMinor = remainingMinor < 0 ? 0 : remainingMinor;
    final avgMinor = (spentMinor / trip.totalDays).round();
    final ratio = budgetMinor > 0
        ? (spentMinor / budgetMinor).clamp(0.0, 1.0)
        : (spentMinor > 0 ? 1.0 : 0.0);
    final currency = trip.ledgerConfig.baseCurrency;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const PlanoraSegmentedBar(completedSegments: 3, activeSegments: 1),
        const SizedBox(height: 14),
        PlanoraCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'ITINERARY OVERVIEW',
                    style: PlanoraTypography.monoKicker,
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      InkWell(
                        key: const ValueKey('trip-parse-link-btn'),
                        borderRadius: PlanoraRadii.tagBorder,
                        onTap: () async {
                          final added = await showParseLinkDialog(
                            context,
                            targetTrip: trip,
                            existingStops: allStops,
                          );
                          if (added != null && added > 0 && mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Added $added parsed ${added == 1 ? 'stop' : 'stops'} to ${trip.title}',
                                ),
                              ),
                            );
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                LucideIcons.link2,
                                size: 13,
                                color: PlanoraColors.accentInk,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Parse Link',
                                style: PlanoraTypography.labelLarge.copyWith(
                                  fontSize: 11.5,
                                  color: PlanoraColors.accentInk,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      InkWell(
                        key: const ValueKey('trip-judge-route-btn'),
                        borderRadius: PlanoraRadii.tagBorder,
                        onTap: () async {
                          final optimizePrompt = await showItineraryJudgeDialog(
                            context,
                            trip: trip,
                            stops: allStops,
                          );
                          if (optimizePrompt != null && mounted) {
                            ref
                                .read(pendingAiTripContextProvider.notifier)
                                .setTrip(trip);
                            ref
                                .read(pendingAiPromptProvider.notifier)
                                .setPrompt(optimizePrompt);
                            context.go('/ask-ai');
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: PlanoraColors.sageSoft,
                            borderRadius: PlanoraRadii.tagBorder,
                            border: Border.all(
                              color: PlanoraColors.sage.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                LucideIcons.gauge,
                                size: 13,
                                color: PlanoraColors.sageInk,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                'Judge Route',
                                style: PlanoraTypography.labelLarge.copyWith(
                                  fontSize: 11.5,
                                  color: PlanoraColors.sageInk,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (allStops.isEmpty)
                Text(
                  'No stops scheduled yet. Switch to Day 1 to add your first stop.',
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
                      child: InkWell(
                        onTap: () => setState(() => _selectedTab = dayNum),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                                const Icon(
                                  LucideIcons.chevronRight,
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

        // 1. Created with Planora AI (binds this existing Trip Plan into Ask AI)
        PlanoraCard(
          key: const ValueKey('overview-planora-ai-card'),
          onTap: () {
            ref.read(pendingAiTripContextProvider.notifier).setTrip(trip);
            context.go('/ask-ai');
          },
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              const Icon(
                LucideIcons.sparkles,
                size: 17,
                color: PlanoraColors.accentInk,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Created with Planora AI',
                  style: PlanoraTypography.titleSmall,
                ),
              ),
              const Icon(
                LucideIcons.chevronRight,
                size: 16,
                color: PlanoraColors.inkMuted,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 2. Trip Budget Section (tap to open Edit Budget Dialog — never navigates to Expense)
        PlanoraCard(
          key: const ValueKey('overview-budget-card'),
          onTap: () => _openEditBudgetDialog(trip, spentMinor),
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
                        const SizedBox(width: 6),
                        const Icon(
                          LucideIcons.pencil,
                          size: 13,
                          color: PlanoraColors.accentInk,
                        ),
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
          onTap: () => context.go('/expense'),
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
                  const Icon(
                    LucideIcons.chevronRight,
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
                label: 'Open Expense Tracker',
                icon: LucideIcons.wallet,
                variant: PlanoraButtonVariant.softAccent,
                fullWidth: true,
                compact: true,
                onPressed: () => context.go('/expense'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDailyBody(
    Trip trip,
    List<TripStop> dayStops,
    List<TripStop> allStops,
  ) {
    final dayTitle = trip.dayHeadingLabel(_selectedTab);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _selectedTab == 0
                      ? 'BACKLOG · FLEXIBLE'
                      : 'DAY 0$_selectedTab · ${dayStops.length} STOPS',
                  style: PlanoraTypography.monoKicker,
                ),
                const SizedBox(height: 2),
                Text(dayTitle, style: PlanoraTypography.headlineMedium),
              ],
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                PlanoraButton(
                  key: const ValueKey('trip-detail-ask-ai-btn'),
                  label: 'Ask AI',
                  icon: LucideIcons.sparkles,
                  variant: PlanoraButtonVariant.softAccent,
                  compact: true,
                  onPressed: () {
                    ref.read(pendingAiTripContextProvider.notifier).setTrip(trip);
                    context.go('/ask-ai');
                  },
                ),
                PlanoraButton(
                  label: _isReorderMode ? 'Done' : 'Reorder',
                  icon: _isReorderMode
                      ? LucideIcons.check
                      : LucideIcons.arrowUpDown,
                  variant: _isReorderMode
                      ? PlanoraButtonVariant.accent
                      : PlanoraButtonVariant.secondary,
                  compact: true,
                  onPressed: dayStops.length < 2
                      ? null
                      : () => setState(() => _isReorderMode = !_isReorderMode),
                ),
                PlanoraButton(
                  label: 'Add Stop',
                  icon: LucideIcons.plus,
                  variant: PlanoraButtonVariant.primary,
                  compact: true,
                  onPressed: () => _openAddOrEditStopDialog(
                    trip: trip,
                    dayStops: dayStops,
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_selectedTab >= 1) ...[
          _WeatherAlertBanner(
            trip: trip,
            dayIndex: _selectedTab,
            dayStops: dayStops,
            onSetDates: () => _openSetSpecificDatesDialog(trip, allStops),
          ),
          const SizedBox(height: 12),
        ],
        if (dayStops.isEmpty)
          PlanoraCard(
            padding: const EdgeInsets.all(PlanoraSpacing.lg),
            child: Column(
              children: [
                const Icon(
                  LucideIcons.mapPinPlus,
                  size: 28,
                  color: PlanoraColors.inkMuted,
                ),
                const SizedBox(height: 8),
                Text('No stops planned yet', style: PlanoraTypography.titleMedium),
                const SizedBox(height: 4),
                Text(
                  'Add landmarks, cafes, or transit stops to build this day\'s timeline.',
                  textAlign: TextAlign.center,
                  style: PlanoraTypography.bodySmall,
                ),
                const SizedBox(height: 12),
                PlanoraButton(
                  label: 'Add First Stop',
                  icon: LucideIcons.plus,
                  variant: PlanoraButtonVariant.accent,
                  compact: true,
                  onPressed: () => _openAddOrEditStopDialog(
                    trip: trip,
                    dayStops: dayStops,
                  ),
                ),
              ],
            ),
          )
        else if (_isReorderMode)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  'Drag handles to reorder stops — fractional orderRank updates only 1 document.',
                  style: PlanoraTypography.bodySmall,
                ),
              ),
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: dayStops.length,
                onReorderItem: (oldIndex, newIndex) async {
                  final moved = dayStops[oldIndex];
                  final newRank = OrderRankUtils.computeReorderedRank(
                    sortedRanks: dayStops.map((s) => s.orderRank).toList(),
                    oldIndex: oldIndex,
                    targetIndex: newIndex,
                  );
                  await ref
                      .read(tripRepositoryProvider)
                      .reorderStop(trip.id, moved.id, newRank);
                },
                itemBuilder: (context, index) {
                  final stop = dayStops[index];
                  return Padding(
                    key: ValueKey(stop.id),
                    padding: const EdgeInsets.only(bottom: 8),
                    child: PlanoraCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Text(
                            '0${index + 1}',
                            style: PlanoraTypography.monoData.copyWith(
                              color: PlanoraColors.inkMuted,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  stop.title,
                                  style: PlanoraTypography.titleSmall,
                                ),
                                Text(
                                  '${stop.category} · ${stop.timeRange}',
                                  style: PlanoraTypography.monoTag.copyWith(
                                    color: PlanoraColors.inkMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            LucideIcons.gripVertical,
                            size: 18,
                            color: PlanoraColors.inkMuted,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          )
        else
          Column(
            children: List.generate(dayStops.length, (i) {
              final stop = dayStops[i];
              return _TimelineStopRow(
                index: i + 1,
                stop: stop,
                onNavigate: () => _navigateToStop(trip, stop),
                onEdit: () => _openAddOrEditStopDialog(
                  trip: trip,
                  dayStops: dayStops,
                  existing: stop,
                ),
                onDelete: () async {
                  await ref
                      .read(tripRepositoryProvider)
                      .deleteStop(trip.id, stop.id);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Removed "${stop.title}"')),
                    );
                  }
                },
              );
            }),
          ),
      ],
    );
  }
}

class _StopEditorDialog extends ConsumerStatefulWidget {
  const _StopEditorDialog({
    required this.trip,
    required this.dayIndex,
    required this.dayStops,
    this.existing,
  });

  final Trip trip;
  final int dayIndex;
  final List<TripStop> dayStops;
  final TripStop? existing;

  @override
  ConsumerState<_StopEditorDialog> createState() => _StopEditorDialogState();
}

class _StopEditorDialogState extends ConsumerState<_StopEditorDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _startCtrl;
  late final TextEditingController _endCtrl;
  late final TextEditingController _noteCtrl;
  late String _category;
  double _lat = 0;
  double _lng = 0;
  Timer? _debounce;
  List<PlaceSuggestion> _suggestions = const [];
  bool _searchingPlaces = false;
  String? _error;

  static const _categories = [
    'District',
    'Landmark',
    'Heritage',
    'Dining',
    'Nature',
    'Cafe',
    'Museum',
    'Airport',
  ];

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.existing?.title ?? '');
    _addressCtrl = TextEditingController(text: widget.existing?.address ?? '');
    _startCtrl =
        TextEditingController(text: widget.existing?.startTime ?? '14:30');
    _endCtrl = TextEditingController(text: widget.existing?.endTime ?? '16:00');
    _noteCtrl = TextEditingController(text: widget.existing?.note ?? '');
    _category = widget.existing?.category ?? 'Landmark';
    _lat = widget.existing?.lat ?? 0;
    _lng = widget.existing?.lng ?? 0;
    _titleCtrl.addListener(_onPlaceQueryChanged);
  }

  void _onPlaceQueryChanged() {
    _debounce?.cancel();
    // Clear stale coordinates if the user manually edits the place title
    // so renaming a stop never keeps the previous place's pin.
    if (_lat != 0 || _lng != 0) {
      setState(() {
        _lat = 0;
        _lng = 0;
      });
    }
    final q = _titleCtrl.text.trim();
    if (q.length < 2) {
      if (_suggestions.isNotEmpty && mounted) {
        setState(() => _suggestions = const []);
      }
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      if (!mounted) return;
      setState(() => _searchingPlaces = true);
      final repo = ref.read(geoWeatherRepositoryProvider);
      final results = await repo.searchPlaces(
        query: q,
        lat: widget.trip.destination.lat,
        lng: widget.trip.destination.lng,
      );
      if (!mounted) return;
      setState(() {
        _suggestions = results;
        _searchingPlaces = false;
      });
    });
  }

  void _applySuggestion(PlaceSuggestion place) {
    _debounce?.cancel();
    _titleCtrl.removeListener(_onPlaceQueryChanged);
    _titleCtrl.text = place.title;
    _addressCtrl.text = place.address;
    _titleCtrl.addListener(_onPlaceQueryChanged);
    setState(() {
      _lat = place.lat;
      _lng = place.lng;
      if (_categories.contains(place.category)) {
        _category = place.category;
      }
      _suggestions = const [];
      _error = null;
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _titleCtrl.removeListener(_onPlaceQueryChanged);
    _titleCtrl.dispose();
    _addressCtrl.dispose();
    _startCtrl.dispose();
    _endCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    return AlertDialog(
      backgroundColor: PlanoraColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: PlanoraRadii.cardBorder,
        side: BorderSide(color: PlanoraColors.border),
      ),
      title: Text(
        isEdit ? 'Edit Stop' : 'Add Stop',
        style: PlanoraTypography.headlineMedium,
      ),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PlanoraTextField(
                label: 'Place Name (Search Geoapify)',
                controller: _titleCtrl,
                hintText: 'e.g., National Gallery Singapore',
                prefixIcon: LucideIcons.search,
                errorText: _error,
              ),
              if (_searchingPlaces)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: LinearProgressIndicator(minHeight: 2),
                ),
              if (_suggestions.isNotEmpty) ...[
                const SizedBox(height: 6),
                Container(
                  decoration: BoxDecoration(
                    color: PlanoraColors.surfaceSecondary,
                    borderRadius: PlanoraRadii.mdBorder,
                    border: Border.all(color: PlanoraColors.borderStrong),
                  ),
                  child: Column(
                    children: _suggestions.take(4).map((place) {
                      return InkWell(
                        onTap: () => _applySuggestion(place),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                LucideIcons.mapPin,
                                size: 14,
                                color: PlanoraColors.accentInk,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      place.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PlanoraTypography.titleSmall,
                                    ),
                                    if (place.address.isNotEmpty)
                                      Text(
                                        place.address,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PlanoraTypography.bodySmall,
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              PlanoraTextField(
                label: 'Address',
                controller: _addressCtrl,
                hintText: 'Auto-filled from search or enter manually',
                prefixIcon: LucideIcons.mapPin,
              ),
              if (_lat != 0 || _lng != 0) ...[
                const SizedBox(height: 4),
                Text(
                  'PIN LOCKED · ${_lat.toStringAsFixed(4)}, ${_lng.toStringAsFixed(4)}',
                  style: PlanoraTypography.monoTag.copyWith(
                    color: PlanoraColors.sageInk,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: PlanoraTextField(
                      label: 'Start Time',
                      controller: _startCtrl,
                      hintText: '09:30',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: PlanoraTextField(
                      label: 'End Time',
                      controller: _endCtrl,
                      hintText: '10:30',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text('CATEGORY', style: PlanoraTypography.monoKicker),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _categories.map((cat) {
                  return ChoiceChip(
                    label: Text(cat),
                    selected: _category == cat,
                    selectedColor: PlanoraColors.accentSoft,
                    backgroundColor: PlanoraColors.surfaceSecondary,
                    onSelected: (_) => setState(() => _category = cat),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              PlanoraTextField(
                label: 'Note',
                controller: _noteCtrl,
                hintText: 'Tips, reservation code, or must-try dishes',
              ),
            ],
          ),
        ),
      ),
      actions: [
        PlanoraButton(
          label: 'Cancel',
          variant: PlanoraButtonVariant.ghost,
          compact: true,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        PlanoraButton(
          label: isEdit ? 'Save Changes' : 'Add Stop',
          variant: PlanoraButtonVariant.accent,
          compact: true,
          onPressed: () async {
            if (_titleCtrl.text.trim().length < 2) {
              setState(() => _error = 'Please enter a place name.');
              return;
            }
            final uid = ref.read(authStateProvider).value?.uid ?? '';
            final repo = ref.read(tripRepositoryProvider);
            final cleanTitle = _titleCtrl.text.trim();
            var resolvedAddress = _addressCtrl.text.trim();
            var resolvedLat = _lat;
            var resolvedLng = _lng;

            // If user typed a place without picking from autocomplete, attempt
            // a quick Geoapify lookup so the saved stop has verified coordinates.
            if (!MapLauncher.hasValidCoordinates(resolvedLat, resolvedLng)) {
              final query = MapLauncher.buildQualifiedQuery(
                title: cleanTitle,
                address: resolvedAddress,
                city: widget.trip.destination.city,
                country: widget.trip.destination.country,
              );
              if (query.isNotEmpty) {
                try {
                  final matches = await ref
                      .read(geoWeatherRepositoryProvider)
                      .searchPlaces(
                        query: query,
                        lat: widget.trip.destination.lat != 0
                            ? widget.trip.destination.lat
                            : null,
                        lng: widget.trip.destination.lng != 0
                            ? widget.trip.destination.lng
                            : null,
                      )
                      .timeout(const Duration(seconds: 3));
                  for (final match in matches) {
                    if (MapLauncher.areCoordinatesConsistentWithDestination(
                      stopLat: match.lat,
                      stopLng: match.lng,
                      destLat: widget.trip.destination.lat,
                      destLng: widget.trip.destination.lng,
                      maxDistanceKm: 150,
                    )) {
                      resolvedLat = match.lat;
                      resolvedLng = match.lng;
                      if (resolvedAddress.isEmpty && match.address.isNotEmpty) {
                        resolvedAddress = match.address;
                      }
                      break;
                    }
                  }
                } catch (_) {
                  // Keep saving stop even if offline; navigation will fall back cleanly.
                }
              }
            }

            if (!isEdit) {
              final rank = OrderRankUtils.computeAppendRank(
                widget.dayStops.map((s) => s.orderRank).toList(),
              );
              await repo.addStop(
                widget.trip.id,
                TripStop(
                  id: '',
                  dayIndex: widget.dayIndex,
                  orderRank: rank,
                  title: cleanTitle,
                  category: _category,
                  startTime: _startCtrl.text.trim().isEmpty
                      ? '09:00'
                      : _startCtrl.text.trim(),
                  endTime: _endCtrl.text.trim(),
                  note: _noteCtrl.text.trim(),
                  address: resolvedAddress,
                  lat: resolvedLat,
                  lng: resolvedLng,
                  updatedBy: uid,
                ),
              );
            } else {
              await repo.updateStop(
                widget.trip.id,
                widget.existing!.copyWith(
                  title: cleanTitle,
                  category: _category,
                  startTime: _startCtrl.text.trim(),
                  endTime: _endCtrl.text.trim(),
                  note: _noteCtrl.text.trim(),
                  address: resolvedAddress,
                  lat: resolvedLat,
                  lng: resolvedLng,
                  updatedBy: uid,
                ),
              );
            }
            if (context.mounted) Navigator.of(context).pop(true);
          },
        ),
      ],
    );
  }
}

/// Structure A Left Monospace Timestamp Rail + Warm Paper Stop Card.
class _TimelineStopRow extends StatelessWidget {
  const _TimelineStopRow({
    required this.index,
    required this.stop,
    required this.onNavigate,
    required this.onEdit,
    required this.onDelete,
  });

  final int index;
  final TripStop stop;
  final VoidCallback onNavigate;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final badgeTone = stop.statusBadge == 'BOOKED'
        ? PlanoraTagTone.sage
        : PlanoraTagTone.coral;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 54,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 4),
                  Text(
                    stop.startTime,
                    style: PlanoraTypography.monoData.copyWith(
                      fontSize: 11.5,
                      color: PlanoraColors.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: 7,
                    height: 7,
                    margin: const EdgeInsets.only(left: 2),
                    decoration: BoxDecoration(
                      color: badgeTone == PlanoraTagTone.sage
                          ? PlanoraColors.sage
                          : PlanoraColors.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ),
            ),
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
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '$index. ${stop.title}',
                          style: PlanoraTypography.titleMedium,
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
                  const SizedBox(height: 7),
                  PlanoraCard(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              stop.timeRange,
                              style: PlanoraTypography.monoData.copyWith(
                                fontSize: 11,
                                color: PlanoraColors.inkSecondary,
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Tooltip(
                                  message: 'Navigate in Maps',
                                  child: InkWell(
                                    key: ValueKey('stop-navigate-btn-${stop.id}'),
                                    onTap: onNavigate,
                                    borderRadius: PlanoraRadii.tagBorder,
                                    child: const Padding(
                                      padding: EdgeInsets.all(4),
                                      child: Icon(
                                        LucideIcons.navigation,
                                        size: 14,
                                        color: PlanoraColors.accentInk,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                InkWell(
                                  onTap: onEdit,
                                  borderRadius: PlanoraRadii.tagBorder,
                                  child: const Padding(
                                    padding: EdgeInsets.all(4),
                                    child: Icon(
                                      LucideIcons.pencil,
                                      size: 14,
                                      color: PlanoraColors.inkMuted,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                InkWell(
                                  onTap: onDelete,
                                  borderRadius: PlanoraRadii.tagBorder,
                                  child: const Padding(
                                    padding: EdgeInsets.all(4),
                                    child: Icon(
                                      LucideIcons.trash2,
                                      size: 14,
                                      color: PlanoraColors.inkMuted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        if (stop.note.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Text(stop.note, style: PlanoraTypography.bodySmall),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (stop.transitToNext != null)
          Padding(
            padding: const EdgeInsets.only(left: 54, top: 8, bottom: 12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: PlanoraColors.surfaceSecondary,
                borderRadius: PlanoraRadii.tagBorder,
                border: Border.all(color: PlanoraColors.borderStrong),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    LucideIcons.footprints,
                    size: 13,
                    color: PlanoraColors.inkMuted,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    stop.transitToNext!.formatted,
                    style: PlanoraTypography.monoTag.copyWith(
                      color: PlanoraColors.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          const SizedBox(height: 14),
      ],
    );
  }
}

class _DayTabChip extends StatelessWidget {
  const _DayTabChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: PlanoraRadii.smBorder,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? PlanoraColors.accentSoft : Colors.transparent,
          borderRadius: PlanoraRadii.smBorder,
          border: Border.all(
            color: selected
                ? PlanoraColors.accentBorder
                : PlanoraColors.border,
          ),
        ),
        child: Text(
          label,
          style: PlanoraTypography.labelLarge.copyWith(
            fontSize: 12,
            color: selected
                ? PlanoraColors.accentInk
                : PlanoraColors.inkSecondary,
          ),
        ),
      ),
    );
  }
}

/// Open-Meteo Hourly Weather Alert Card shown inside Plan Daily.
/// - For Flexible Duration trips (no specific dates): NEVER fabricates weather;
///   invites user to set specific dates whenever ready.
/// - For Specific Dates beyond 7 days (live mode): clearly notes forecast unavailability.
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
    final isDemo = ref.watch(offlineDemoModeProvider);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final daysAhead = date.difference(today).inDays;

    if (!isDemo && (daysAhead > 7 || daysAhead < -1)) {
      return PlanoraCard(
        backgroundColor: PlanoraColors.surfaceSecondary,
        borderColor: PlanoraColors.border,
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            const Icon(
              LucideIcons.cloudOff,
              size: 16,
              color: PlanoraColors.inkMuted,
            ),
            const SizedBox(width: 8),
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
          borderColor:
              isRain ? PlanoraColors.ochre : PlanoraColors.sage,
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
              Text(
                alert.summary,
                style: PlanoraTypography.titleSmall,
              ),
              const SizedBox(height: 2),
              Text(
                alert.suggestion,
                style: PlanoraTypography.bodySmall.copyWith(
                  color: PlanoraColors.inkPrimary,
                ),
              ),
              if (isRain) ...[
                const SizedBox(height: 10),
                PlanoraButton(
                  label: 'Ask AI for Rain-Safe Swap',
                  icon: LucideIcons.sparkles,
                  variant: PlanoraButtonVariant.primary,
                  compact: true,
                  onPressed: () {
                    ref.read(pendingAiPromptProvider.notifier).setPrompt(
                          'Rain is forecast (${alert.peakProbability}% between ${alert.windowStart} and ${alert.windowEnd}) during my ${trip.destination.city} trip. Suggest rain-safe indoor alternatives.',
                        );
                    context.go('/ask-ai');
                  },
                ),
              ],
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
