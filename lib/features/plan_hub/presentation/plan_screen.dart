import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../../../core/responsive/planora_breakpoints.dart';
import '../../../core/theme/planora_assets.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/widgets/animated_avatar_group.dart';
import '../../../core/widgets/animated_navigation_arrow.dart';
import '../../../core/widgets/planora_button.dart';
import '../../../core/widgets/planora_card.dart';
import '../../../core/widgets/planora_section_header.dart';
import '../../../core/widgets/planora_sliding_tabs.dart';
import '../../../core/widgets/planora_status_tag.dart';
import '../domain/trip_models.dart';

/// Plan Hub Screen (`/plan`) aligned with Planora's Design System:
/// - Sticky Plan header + New Trip pill CTA
/// - Smart Top Trip Hero card (In Progress -> earliest Upcoming -> friendly empty state)
/// - Date-accurate status filters + My Trips cards with custom cover photo thumbnails
/// - Owner-only swipe-left Delete revealing a single red Trash/Delete action
class PlanScreen extends ConsumerStatefulWidget {
  const PlanScreen({super.key});

  @override
  ConsumerState<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends ConsumerState<PlanScreen> {
  TripStatus? _statusFilter;
  String? _openSwipeTripId;
  bool _dismissedEmptyAiCleanupBanner = false;
  bool _isCleaningEmptyAiTrips = false;

  /// Identifies duplicate 0-stop AI trips owned by [uid] that resulted from an
  /// earlier failed AI Save (requires 2+ identical empty AI trips with matching
  /// title, city, and dates — NEVER flags manually created blank trips or a
  /// single intentional empty trip).
  List<Trip> _findDuplicateEmptyAiTrips(List<Trip> trips, String uid) {
    if (uid.isEmpty) return const [];
    final buckets = <String, List<Trip>>{};
    for (final t in trips) {
      if (!t.createdWithAI ||
          t.stopCount > 0 ||
          t.createdBy != uid ||
          t.status == TripStatus.trashed) {
        continue;
      }
      final key =
          '${t.title.trim().toLowerCase()}|${t.destination.city.trim().toLowerCase()}|${t.startDate?.toIso8601String() ?? ''}|${t.endDate?.toIso8601String() ?? ''}|${t.totalDays}';
      buckets.putIfAbsent(key, () => <Trip>[]).add(t);
    }
    final duplicates = <Trip>[];
    for (final group in buckets.values) {
      if (group.length >= 2) {
        duplicates.addAll(group);
      }
    }
    return duplicates;
  }

  Future<void> _confirmCleanupDuplicateEmptyAiTrips(
    List<Trip> candidates,
    String currentUid,
  ) async {
    if (candidates.isEmpty || _isCleaningEmptyAiTrips) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PlanoraColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: PlanoraRadii.cardBorder,
        ),
        title: Text(
          'Clean up incomplete empty AI trips?',
          style: PlanoraTypography.headlineMedium,
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'The following ${candidates.length} duplicate empty AI trips (0 places) appear to be left over from an earlier interrupted save. Moving them to Plan Trash lets you restore them later if needed.',
              style: PlanoraTypography.bodySmall,
            ),
            const SizedBox(height: 10),
            for (final t in candidates.take(6))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '• ${t.title} (${t.formattedDateRange} · 0 places)',
                  style: PlanoraTypography.labelLarge.copyWith(fontSize: 12),
                ),
              ),
          ],
        ),
        actions: [
          PlanoraButton(
            label: 'Cancel',
            variant: PlanoraButtonVariant.ghost,
            compact: true,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          PlanoraButton(
            key: const ValueKey('confirm-clean-empty-ai-trips-btn'),
            label: 'Move to Plan Trash',
            hasError: true,
            compact: true,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _isCleaningEmptyAiTrips = true);
    try {
      final repo = ref.read(tripRepositoryProvider);
      for (final trip in candidates) {
        await repo.moveTripToTrash(trip.id, ownerUid: currentUid);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Moved ${candidates.length} incomplete AI trips to Plan Trash.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: PlanoraColors.danger,
            content: Text('Unable to move trips to trash: $e'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isCleaningEmptyAiTrips = false);
    }
  }

  void _openCreateTripDialog() {
    _closeOpenSwipe();
    context.push('/plan/new');
  }

  void _closeOpenSwipe() {
    if (_openSwipeTripId != null) {
      setState(() => _openSwipeTripId = null);
    }
  }

  Future<void> _confirmMoveTripToTrash(Trip trip, String currentUid) async {
    // Enforce Owner permission on frontend (also enforced in repository, backend, and Firestore Rules)
    if (trip.createdBy != currentUid) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PlanoraColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: PlanoraRadii.cardBorder,
        ),
        title: Text(
          'Move this trip to trash?',
          style: PlanoraTypography.headlineMedium,
        ),
        content: Text(
          'All invited members will be removed from this trip. You can restore the trip from Plan Trash.',
          style: PlanoraTypography.bodySmall,
        ),
        actions: [
          PlanoraButton(
            key: const ValueKey('trash-trip-cancel-btn'),
            label: 'Cancel',
            variant: PlanoraButtonVariant.ghost,
            compact: true,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          PlanoraButton(
            key: const ValueKey('trash-trip-confirm-btn'),
            label: 'Confirm',
            hasError: true,
            compact: true,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) {
      _closeOpenSwipe();
      return;
    }

    _closeOpenSwipe();

    // 1. Revoke existing invite links (backend verifies Owner permission)
    try {
      await ref.read(inviteRepositoryProvider).revokeTripInvites(trip.id);
    } catch (_) {
      // Backend also rejects invites for trashed trips as defense-in-depth.
    }

    // 2. Remove invited members & soft-delete to Owner's Plan Trash (preserving stops, budget & expenses)
    await ref.read(tripRepositoryProvider).moveTripToTrash(
          trip.id,
          ownerUid: currentUid,
        );

    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Moved "${trip.title}" to Plan Trash')),
    );
  }

  Widget _buildTripCard({
    required Trip trip,
    required String? currentUid,
  }) {
    final isOwner = currentUid != null && trip.createdBy == currentUid;
    return _SwipeableTripCard(
      key: ValueKey('swipeable-trip-${trip.id}'),
      tripId: trip.id,
      enabled: isOwner,
      isOpen: isOwner && _openSwipeTripId == trip.id,
      onOpenChanged: (open) {
        if (!isOwner) return;
        setState(() {
          _openSwipeTripId = open ? trip.id : (_openSwipeTripId == trip.id ? null : _openSwipeTripId);
        });
      },
      onDeleteTap: isOwner
          ? () => _confirmMoveTripToTrash(trip, currentUid)
          : null,
      child: _TripListCard(
        trip: trip,
        onTap: () {
          if (_openSwipeTripId != null) {
            _closeOpenSwipe();
            return;
          }
          context.push('/plan/${trip.id}');
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tripsAsync = ref.watch(tripsStreamProvider);
    final currentUid = ref.watch(authStateProvider).value?.uid;
    final pad = context.horizontalPadding;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: _openSwipeTripId != null ? _closeOpenSwipe : null,
      child: Column(
        children: [
          // Sticky Top Header Bar
          Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(pad, PlanoraSpacing.md, pad, 12),
            decoration: const BoxDecoration(
              color: PlanoraColors.canvas,
              border: Border(
                bottom: BorderSide(color: PlanoraColors.border, width: 1),
              ),
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          if (!context.isExpanded) ...[
                            Image.asset(
                              PlanoraAssets.brandSymbol,
                              width: 30,
                              height: 30,
                              fit: BoxFit.contain,
                            ),
                            const SizedBox(width: 9),
                          ],
                          Expanded(
                            child: Text(
                              'Plan',
                              overflow: TextOverflow.ellipsis,
                              style: PlanoraTypography.headlineLarge,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    PlanoraButton(
                      label: 'New Trip',
                      icon: LucideIcons.plus,
                      variant: PlanoraButtonVariant.primary,
                      compact: true,
                      onPressed: _openCreateTripDialog,
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Scrollable Plan Content
          Expanded(
            child: NotificationListener<ScrollStartNotification>(
              onNotification: (_) {
                if (_openSwipeTripId != null) _closeOpenSwipe();
                return false;
              },
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(pad, PlanoraSpacing.md, pad, 36),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1120),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        tripsAsync.when(
                          loading: () => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 64),
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const CircularProgressIndicator(),
                                  const SizedBox(height: 14),
                                  Text(
                                    'Loading your travel plans...',
                                    style: PlanoraTypography.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          error: (err, _) => PlanoraCard(
                            backgroundColor: PlanoraColors.dangerSoft,
                            borderColor:
                                PlanoraColors.danger.withValues(alpha: 0.4),
                            padding: const EdgeInsets.all(PlanoraSpacing.lg),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Image.asset(
                                  PlanoraAssets.stateError,
                                  width: 58,
                                  height: 58,
                                  fit: BoxFit.contain,
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Unable to load your trips',
                                        style: PlanoraTypography.titleMedium
                                            .copyWith(
                                          color: PlanoraColors.danger,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        '$err',
                                        style: PlanoraTypography.bodySmall
                                            .copyWith(
                                          color: PlanoraColors.inkPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      PlanoraButton(
                                        label: 'Retry',
                                        icon: LucideIcons.refreshCw,
                                        variant: PlanoraButtonVariant.secondary,
                                        compact: true,
                                        onPressed: () =>
                                            ref.invalidate(tripsStreamProvider),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          data: (trips) {
                            if (trips.isEmpty) {
                              return Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 20),
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 520),
                                    child: _EmptyTripsHero(
                                      onCreate: _openCreateTripDialog,
                                    ),
                                  ),
                                ),
                              );
                            }

                            final featuredTrip =
                                Trip.selectFeaturedHeroTrip(trips);
                            final filteredTrips = _statusFilter == null
                                ? trips
                                : trips
                                    .where(
                                      (t) =>
                                          t.effectiveStatus() == _statusFilter,
                                    )
                                    .toList();

                            final heroWidget = featuredTrip != null
                                ? _ActiveTripHeroCard(
                                    trip: featuredTrip,
                                    onTap: () {
                                      _closeOpenSwipe();
                                      context.push('/plan/${featuredTrip.id}');
                                    },
                                  )
                                : _NoUpcomingHeroCard(
                                    onCreate: _openCreateTripDialog,
                                  );

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                heroWidget,

                                PlanoraSectionHeader(
                                  title: 'My Trips (${filteredTrips.length})',
                                ),

                                // Filter Tabs (All / In Progress / Upcoming / Completed)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: PlanoraSlidingTabs(
                                    key: const ValueKey(
                                      'plan-status-sliding-tabs',
                                    ),
                                    indicatorKey: const ValueKey(
                                      'plan-status-sliding-indicator',
                                    ),
                                    expand: false,
                                    scrollable: true,
                                    trackColor: PlanoraColors.surface,
                                    trackBorderColor: PlanoraColors.border,
                                    trackPadding: const EdgeInsets.all(3),
                                    indicatorColor: PlanoraColors.accent,
                                    activeTextColor: Colors.white,
                                    inactiveTextColor:
                                        PlanoraColors.inkSecondary,
                                    tabPadding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 8,
                                    ),
                                    tabSpacing: 4,
                                    textStyle: PlanoraTypography.labelLarge
                                        .copyWith(fontSize: 12.5),
                                    items: const [
                                      PlanoraSlidingTabItem(label: 'All'),
                                      PlanoraSlidingTabItem(
                                        label: 'In Progress',
                                      ),
                                      PlanoraSlidingTabItem(label: 'Upcoming'),
                                      PlanoraSlidingTabItem(label: 'Completed'),
                                    ],
                                    selectedIndex: switch (_statusFilter) {
                                      null => 0,
                                      TripStatus.active => 1,
                                      TripStatus.upcoming => 2,
                                      TripStatus.completed => 3,
                                      TripStatus.trashed => 0,
                                    },
                                    onSelected: (index) => setState(() {
                                      _openSwipeTripId = null;
                                      _statusFilter = switch (index) {
                                        1 => TripStatus.active,
                                        2 => TripStatus.upcoming,
                                        3 => TripStatus.completed,
                                        _ => null,
                                      };
                                    }),
                                  ),
                                ),
                                const SizedBox(height: PlanoraSpacing.sm),

                                Builder(
                                  builder: (context) {
                                    final duplicateEmptyAi =
                                        _dismissedEmptyAiCleanupBanner
                                            ? const <Trip>[]
                                            : _findDuplicateEmptyAiTrips(
                                                trips,
                                                currentUid ?? '',
                                              );
                                    if (duplicateEmptyAi.isEmpty) {
                                      return const SizedBox.shrink();
                                    }
                                    return Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: PlanoraSpacing.sm,
                                      ),
                                      child: PlanoraCard(
                                        key: const ValueKey(
                                          'empty-ai-trips-cleanup-banner',
                                        ),
                                        backgroundColor:
                                            PlanoraColors.ochreSoft,
                                        borderColor: PlanoraColors.ochre
                                            .withValues(alpha: 0.35),
                                        padding: const EdgeInsets.all(12),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                const Padding(
                                                  padding:
                                                      EdgeInsets.only(top: 2),
                                                  child: Icon(
                                                    LucideIcons.triangleAlert,
                                                    size: 15,
                                                    color:
                                                        PlanoraColors.ochreInk,
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: Text(
                                                    'Found ${duplicateEmptyAi.length} duplicate empty AI trips (0 places) from an earlier interrupted save.',
                                                    style: PlanoraTypography
                                                        .bodySmall
                                                        .copyWith(
                                                      color: PlanoraColors
                                                          .ochreInk,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 8),
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 6,
                                              children: [
                                                PlanoraButton(
                                                  key: const ValueKey(
                                                    'review-clean-empty-ai-trips-btn',
                                                  ),
                                                  label: 'Review & Clean Up',
                                                  variant: PlanoraButtonVariant
                                                      .secondary,
                                                  compact: true,
                                                  isLoading:
                                                      _isCleaningEmptyAiTrips,
                                                  onPressed:
                                                      _isCleaningEmptyAiTrips
                                                          ? null
                                                          : () =>
                                                              _confirmCleanupDuplicateEmptyAiTrips(
                                                                duplicateEmptyAi,
                                                                currentUid ?? '',
                                                              ),
                                                ),
                                                PlanoraButton(
                                                  label: 'Keep Trips',
                                                  variant: PlanoraButtonVariant
                                                      .ghost,
                                                  compact: true,
                                                  onPressed: () => setState(
                                                    () =>
                                                        _dismissedEmptyAiCleanupBanner =
                                                            true,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),

                                if (filteredTrips.isEmpty)
                                  PlanoraCard(
                                    padding:
                                        const EdgeInsets.all(PlanoraSpacing.lg),
                                    child: Center(
                                      child: Column(
                                        children: [
                                          Image.asset(
                                            PlanoraAssets.emptyTrips,
                                            width: 88,
                                            height: 88,
                                            fit: BoxFit.contain,
                                          ),
                                          const SizedBox(height: 10),
                                          Text(
                                            'No trips in this view yet',
                                            style:
                                                PlanoraTypography.titleMedium,
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'Tap "New Trip" to create your next itinerary.',
                                            style: PlanoraTypography.bodySmall,
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                else if (context.isCompact)
                                  Column(
                                    children: filteredTrips
                                        .map(
                                          (trip) => Padding(
                                            padding: const EdgeInsets.only(
                                              bottom: 12,
                                            ),
                                            child: _buildTripCard(
                                              trip: trip,
                                              currentUid: currentUid,
                                            ),
                                          ),
                                        )
                                        .toList(),
                                  )
                                else
                                  LayoutBuilder(
                                    builder: (context, constraints) {
                                      final maxW = constraints.maxWidth;
                                      final cardWidth = maxW >= 760
                                          ? ((maxW - PlanoraSpacing.md) / 2)
                                              .clamp(320.0, 552.0)
                                          : maxW;
                                      return Wrap(
                                        spacing: PlanoraSpacing.md,
                                        runSpacing: PlanoraSpacing.md,
                                        children: filteredTrips.map((trip) {
                                          return SizedBox(
                                            width: cardWidth,
                                            child: _buildTripCard(
                                              trip: trip,
                                              currentUid: currentUid,
                                            ),
                                          );
                                        }).toList(),
                                      );
                                    },
                                  ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Owner-only swipe-left wrapper for My Trips cards.
/// Reveals ONLY a red circular trash icon + "Delete" label on the right.
/// Swiping never deletes directly; tapping Delete triggers confirmation.
class _SwipeableTripCard extends StatefulWidget {
  const _SwipeableTripCard({
    super.key,
    required this.tripId,
    required this.enabled,
    required this.isOpen,
    required this.onOpenChanged,
    required this.child,
    this.onDeleteTap,
  });

  final String tripId;
  final bool enabled;
  final bool isOpen;
  final ValueChanged<bool> onOpenChanged;
  final VoidCallback? onDeleteTap;
  final Widget child;

  @override
  State<_SwipeableTripCard> createState() => _SwipeableTripCardState();
}

class _SwipeableTripCardState extends State<_SwipeableTripCard> {
  static const double _actionWidth = 88.0;
  double _dragOffset = 0.0;
  bool _dragging = false;

  double get _effectiveOffset {
    if (!widget.enabled) return 0.0;
    if (_dragging) return _dragOffset;
    return widget.isOpen ? -_actionWidth : 0.0;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return widget.child;
    }

    final offset = _effectiveOffset;
    final revealOpacity = (-offset / _actionWidth).clamp(0.0, 1.0);

    return ClipRRect(
      borderRadius: PlanoraRadii.cardBorder,
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          // Revealed Delete Action behind the card on the right
          Positioned.fill(
            child: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 12),
              color: PlanoraColors.canvas,
              child: IgnorePointer(
                ignoring: !widget.isOpen && revealOpacity < 0.4,
                child: Opacity(
                  opacity: revealOpacity,
                  child: InkWell(
                    key: ValueKey('trip-swipe-delete-${widget.tripId}'),
                    borderRadius: PlanoraRadii.mdBorder,
                    onTap: widget.onDeleteTap,
                    child: SizedBox(
                      width: 68,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: const BoxDecoration(
                              color: PlanoraColors.dangerSoft,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              LucideIcons.trash2,
                              size: 20,
                              color: PlanoraColors.danger,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            'Delete',
                            style: PlanoraTypography.labelLarge.copyWith(
                              fontSize: 12,
                              color: PlanoraColors.danger,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Foreground draggable Trip card
          GestureDetector(
            onHorizontalDragStart: (_) {
              setState(() {
                _dragging = true;
                _dragOffset = widget.isOpen ? -_actionWidth : 0.0;
              });
            },
            onHorizontalDragUpdate: (details) {
              setState(() {
                _dragOffset =
                    (_dragOffset + details.delta.dx).clamp(-_actionWidth, 0.0);
              });
            },
            onHorizontalDragEnd: (details) {
              final velocity = details.primaryVelocity ?? 0;
              final shouldOpen =
                  velocity < -250 || _dragOffset < -(_actionWidth * 0.42);
              setState(() {
                _dragging = false;
                _dragOffset = shouldOpen ? -_actionWidth : 0.0;
              });
              widget.onOpenChanged(shouldOpen);
            },
            child: AnimatedContainer(
              duration:
                  _dragging ? Duration.zero : const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              transform: Matrix4.translationValues(offset, 0, 0),
              child: widget.child,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActiveTripHeroCard extends StatelessWidget {
  const _ActiveTripHeroCard({
    required this.trip,
    required this.onTap,
  });

  final Trip trip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final effStatus = trip.effectiveStatus();
    final safeDays = trip.totalDays < 1 ? 1 : trip.totalDays;
    final currentDay = trip.currentDayNumber();
    final daysUntil = trip.daysUntilStart();
    final progress = trip.progressFraction();

    final String pillText;
    final String headlineText;

    if (effStatus == TripStatus.active && currentDay != null) {
      final paddedDay = currentDay.toString().padLeft(2, '0');
      pillText = 'DAY $paddedDay · IN PROGRESS';
      headlineText = 'Day $currentDay of $safeDays';
    } else if (daysUntil != null) {
      pillText = 'UPCOMING';
      headlineText = daysUntil == 0
          ? 'Starts today'
          : daysUntil == 1
              ? 'Starts in 1 day'
              : 'Starts in $daysUntil days';
    } else {
      pillText = 'UPCOMING · FLEXIBLE';
      headlineText = '$safeDays ${safeDays == 1 ? 'Day' : 'Days'} Trip';
    }

    return NavigationArrowInteraction(
      child: Material(
        key: const ValueKey('plan-hero-trip-card'),
        color: PlanoraColors.accentSoft,
        borderRadius: PlanoraRadii.cardBorder,
        child: InkWell(
          onTap: onTap,
          borderRadius: PlanoraRadii.cardBorder,
          child: Container(
            padding: const EdgeInsets.fromLTRB(20, 18, 16, 18),
            decoration: BoxDecoration(
              borderRadius: PlanoraRadii.cardBorder,
              border: Border.all(color: PlanoraColors.accentBorder),
              boxShadow: PlanoraShadows.card,
            ),
            child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: const BoxDecoration(
                        color: PlanoraColors.surface,
                        borderRadius: PlanoraRadii.pillBorder,
                      ),
                      child: Text(
                        pillText,
                        overflow: TextOverflow.ellipsis,
                        style: PlanoraTypography.monoTag.copyWith(
                          color: PlanoraColors.accentInk,
                          fontSize: 10,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      headlineText,
                      style: PlanoraTypography.headlineLarge.copyWith(
                        fontSize: 25,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 140),
                      child: SizedBox(
                        width: double.infinity,
                        child: ClipRRect(
                          borderRadius: PlanoraRadii.pillBorder,
                          child: LinearProgressIndicator(
                            key: const ValueKey('plan-hero-progress-bar'),
                            value: progress,
                            minHeight: 6,
                            backgroundColor: const Color(0xFFC6DEF2),
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              PlanoraColors.accent,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      trip.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: PlanoraTypography.headlineMedium,
                    ),
                    const SizedBox(height: 4),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final isWide = constraints.maxWidth >= 360;
                        final placesText =
                            '${trip.stopCount} ${trip.stopCount == 1 ? 'place' : 'places'}';
                        final dateOnly = trip.isFlexible
                            ? (trip.preferredTravelPeriod?.trim().isNotEmpty ==
                                    true
                                ? 'Flexible · ${trip.preferredTravelPeriod!.trim()}'
                                : 'Flexible dates')
                            : (trip.totalDays == 1
                                ? DateFormat('MMM dd, yyyy')
                                    .format(trip.startDate!)
                                : '${DateFormat('MMM dd').format(trip.startDate!)} - ${DateFormat('MMM dd, yyyy').format(trip.endDate!)}');
                        final durationOnly = trip.totalDays == 1
                            ? '1 Day'
                            : '${trip.totalDays} Days, ${trip.totalNights} Nights';
                        final metaStyle = PlanoraTypography.bodySmall.copyWith(
                          color: PlanoraColors.inkSecondary,
                        );

                        if (isWide) {
                          return Text(
                            '$placesText · $dateOnly · $durationOnly',
                            key: const ValueKey('hero-trip-meta-wide'),
                            style: metaStyle,
                          );
                        }

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$placesText · $dateOnly',
                              key: const ValueKey('hero-trip-meta-line-1'),
                              style: metaStyle,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              durationOnly,
                              key: const ValueKey('hero-trip-meta-line-2'),
                              style: metaStyle,
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Image.asset(
                    PlanoraAssets.mascotExplorer,
                    width: 96,
                    height: 96,
                    fit: BoxFit.contain,
                  ),
                  const SizedBox(height: 8),
                  const AnimatedNavigationArrow(
                    icon: LucideIcons.chevronRight,
                    color: PlanoraColors.accent,
                    size: 20,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

class _NoUpcomingHeroCard extends StatelessWidget {
  const _NoUpcomingHeroCard({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('plan-hero-empty-card'),
      padding: const EdgeInsets.fromLTRB(20, 18, 16, 18),
      decoration: BoxDecoration(
        color: PlanoraColors.accentSoft,
        borderRadius: PlanoraRadii.cardBorder,
        border: Border.all(color: PlanoraColors.accentBorder),
        boxShadow: PlanoraShadows.card,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: const BoxDecoration(
                    color: PlanoraColors.surface,
                    borderRadius: PlanoraRadii.pillBorder,
                  ),
                  child: Text(
                    'NEXT ADVENTURE',
                    style: PlanoraTypography.monoTag.copyWith(
                      color: PlanoraColors.accentInk,
                      fontSize: 10,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'No upcoming trips yet',
                  style: PlanoraTypography.headlineMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Ready for your next journey? Start planning a new trip anytime.',
                  style: PlanoraTypography.bodySmall.copyWith(
                    color: PlanoraColors.inkSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                PlanoraButton(
                  key: const ValueKey('plan-hero-new-trip-btn'),
                  label: 'New Trip',
                  icon: LucideIcons.plus,
                  variant: PlanoraButtonVariant.primary,
                  compact: true,
                  onPressed: onCreate,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Image.asset(
            PlanoraAssets.mascotExplorer,
            width: 92,
            height: 92,
            fit: BoxFit.contain,
          ),
        ],
      ),
    );
  }
}

class _EmptyTripsHero extends StatelessWidget {
  const _EmptyTripsHero({required this.onCreate});

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: PlanoraSpacing.xl,
        vertical: 34,
      ),
      decoration: BoxDecoration(
        color: PlanoraColors.surface,
        borderRadius: PlanoraRadii.cardBorder,
        border: Border.all(color: PlanoraColors.border),
        boxShadow: PlanoraShadows.card,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(
            PlanoraAssets.emptyTrips,
            width: 164,
            height: 164,
            fit: BoxFit.contain,
          ),
          const SizedBox(height: 18),
          Text(
            'No plans yet? Let Planora do the planning.',
            textAlign: TextAlign.center,
            style: PlanoraTypography.headlineLarge.copyWith(
              fontSize: 21,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Already have an itinerary? Let Planora help you refine it.',
            textAlign: TextAlign.center,
            style: PlanoraTypography.bodyMedium.copyWith(
              color: PlanoraColors.inkSecondary,
            ),
          ),
          const SizedBox(height: 24),
          PlanoraButton(
            label: 'Enter Destination & Create Trip',
            variant: PlanoraButtonVariant.primary,
            fullWidth: true,
            onPressed: onCreate,
          ),
        ],
      ),
    );
  }
}

class _TripListCard extends StatelessWidget {
  const _TripListCard({
    required this.trip,
    required this.onTap,
  });

  final Trip trip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final effStatus = trip.effectiveStatus();
    final (tone, thumbBg, avatarBg, avatarFg) = switch (effStatus) {
      TripStatus.active => (
          PlanoraTagTone.ochre,
          PlanoraColors.coralSoft,
          PlanoraColors.coralSoft,
          PlanoraColors.coral,
        ),
      TripStatus.upcoming => (
          PlanoraTagTone.sage,
          PlanoraColors.sageSoft,
          PlanoraColors.sageSoft,
          PlanoraColors.sageInk,
        ),
      TripStatus.completed => (
          PlanoraTagTone.lavender,
          PlanoraColors.lavenderSoft,
          PlanoraColors.lavenderSoft,
          PlanoraColors.lavender,
        ),
      TripStatus.trashed => (
          PlanoraTagTone.danger,
          PlanoraColors.dangerSoft,
          PlanoraColors.dangerSoft,
          PlanoraColors.danger,
        ),
    };

    final memberList = trip.members.values.toList();
    final thumbAsset =
        PlanoraAssets.tripThumbnailAsset(trip.title, trip.destination.city);
    final customCover = trip.coverPhotoUrl?.trim();
    final hasCustomCover = customCover != null && customCover.isNotEmpty;

    return PlanoraCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PlanoraStatusTag(label: effStatus.label, tone: tone),
                const SizedBox(height: 8),
                Text(
                  trip.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: PlanoraTypography.titleMedium,
                ),
                const SizedBox(height: 5),
                Text(
                  trip.formattedDateRange,
                  style: PlanoraTypography.bodySmall.copyWith(
                    color: PlanoraColors.inkSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${trip.stopCount} places · ${trip.destination.city}',
                  style: PlanoraTypography.bodySmall.copyWith(
                    color: PlanoraColors.inkMuted,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AnimatedAvatarGroup(
                      key: ValueKey('trip-card-avatar-group-${trip.id}'),
                      members: memberList,
                      ownerUid: trip.createdBy,
                      maxVisible: 3,
                      avatarSize: 24,
                      backgroundColor: avatarBg,
                      textColor: avatarFg,
                      ringColor: PlanoraColors.surface,
                      textStyle: PlanoraTypography.monoTag.copyWith(
                        color: avatarFg,
                        fontSize: 10,
                      ),
                      alignment: Alignment.centerLeft,
                    ),
                    if (trip.createdWithAI)
                      const PlanoraStatusTag(
                        label: 'AI PLAN',
                        tone: PlanoraTagTone.lavender,
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ClipRRect(
            borderRadius: PlanoraRadii.mdBorder,
            child: Container(
              width: 68,
              height: 68,
              padding: hasCustomCover ? EdgeInsets.zero : const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: thumbBg,
                borderRadius: PlanoraRadii.mdBorder,
              ),
              child: hasCustomCover
                  ? Image.network(
                      customCover,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Padding(
                        padding: const EdgeInsets.all(10),
                        child: Image.asset(thumbAsset, fit: BoxFit.contain),
                      ),
                    )
                  : Image.asset(
                      thumbAsset,
                      fit: BoxFit.contain,
                    ),
            ),
          ),
          const SizedBox(width: 6),
          const AnimatedNavigationArrow(
            icon: LucideIcons.chevronRight,
            size: 18,
            color: PlanoraColors.accent,
          ),
        ],
      ),
    );
  }
}
