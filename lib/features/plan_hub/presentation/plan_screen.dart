import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../../../core/responsive/planora_breakpoints.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/widgets/planora_button.dart';
import '../../../core/widgets/planora_card.dart';
import '../../../core/widgets/planora_section_header.dart';
import '../../../core/widgets/planora_status_tag.dart';
import '../domain/trip_models.dart';

/// Phase 1 Plan Hub Screen (`/plan`) implementing Unified A+B+D layout:
/// - Active Trip Telemetry Hero (warm espresso surface)
/// - Saved Folder spotlight card
/// - Filterable My Trips list + interactive Create Trip modal/dialog
/// - Responsive 2-column desktop bento layout on Flutter Web (>= 1024dp)
class PlanScreen extends ConsumerStatefulWidget {
  const PlanScreen({super.key});

  @override
  ConsumerState<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends ConsumerState<PlanScreen> {
  TripStatus? _statusFilter;

  void _openCreateTripDialog() {
    context.push('/plan/new');
  }

  @override
  Widget build(BuildContext context) {
    final tripsAsync = ref.watch(tripsStreamProvider);
    final foldersAsync = ref.watch(savedFoldersStreamProvider);
    final pad = context.horizontalPadding;

    return Column(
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
                            context.isExpanded ? 'Plan' : 'Planora',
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
                  borderColor: PlanoraColors.danger,
                  padding: const EdgeInsets.all(PlanoraSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            LucideIcons.circleAlert,
                            size: 20,
                            color: PlanoraColors.danger,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Unable to load your trips',
                              style: PlanoraTypography.titleMedium.copyWith(
                                color: PlanoraColors.danger,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '$err',
                        style: PlanoraTypography.bodySmall.copyWith(
                          color: PlanoraColors.inkPrimary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      PlanoraButton(
                        label: 'Retry',
                        icon: LucideIcons.refreshCw,
                        variant: PlanoraButtonVariant.secondary,
                        compact: true,
                        onPressed: () => ref.invalidate(tripsStreamProvider),
                      ),
                    ],
                  ),
                ),
                data: (trips) {
                  if (trips.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: _EmptyTripsHero(
                            onCreate: _openCreateTripDialog,
                          ),
                        ),
                      ),
                    );
                  }

                  final activeTrip = trips.firstWhere(
                    (t) => t.status == TripStatus.active,
                    orElse: () => trips.first,
                  );
                  final filteredTrips = _statusFilter == null
                      ? trips
                      : trips.where((t) => t.status == _statusFilter).toList();
                  final topFolder = foldersAsync.value?.isNotEmpty == true
                      ? foldersAsync.value!.first
                      : null;

                  final heroWidget = _ActiveTripHeroCard(
                    trip: activeTrip,
                    onTap: () => context.push('/plan/${activeTrip.id}'),
                  );

                  final sideSummary = _SavedFolderSpotlight(
                    folder: topFolder,
                    onTap: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            topFolder != null
                                ? 'Saved Folder: ${topFolder.title} (${topFolder.spotCount} spots)'
                                : 'Save places to collections as you plan trips.',
                          ),
                        ),
                      );
                    },
                  );

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (context.isExpanded)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 6, child: heroWidget),
                            const SizedBox(width: PlanoraSpacing.md),
                            Expanded(flex: 5, child: sideSummary),
                          ],
                        )
                      else ...[
                        heroWidget,
                        const SizedBox(height: PlanoraSpacing.sm),
                        sideSummary,
                      ],

                      PlanoraSectionHeader(
                        title: 'My Trips (${filteredTrips.length})',
                      ),

                      // Filter Chips
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _FilterChip(
                              label: 'All',
                              selected: _statusFilter == null,
                              onTap: () => setState(() => _statusFilter = null),
                            ),
                            const SizedBox(width: 6),
                            _FilterChip(
                              label: 'In Progress',
                              selected: _statusFilter == TripStatus.active,
                              onTap: () => setState(
                                () => _statusFilter = TripStatus.active,
                              ),
                            ),
                            const SizedBox(width: 6),
                            _FilterChip(
                              label: 'Upcoming',
                              selected: _statusFilter == TripStatus.upcoming,
                              onTap: () => setState(
                                () => _statusFilter = TripStatus.upcoming,
                              ),
                            ),
                            const SizedBox(width: 6),
                            _FilterChip(
                              label: 'Completed',
                              selected: _statusFilter == TripStatus.completed,
                              onTap: () => setState(
                                () => _statusFilter = TripStatus.completed,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: PlanoraSpacing.sm),

                      if (filteredTrips.isEmpty)
                        PlanoraCard(
                          padding: const EdgeInsets.all(PlanoraSpacing.lg),
                          child: Column(
                            children: [
                              const Icon(
                                LucideIcons.map,
                                size: 28,
                                color: PlanoraColors.inkMuted,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'No trips in this view yet',
                                style: PlanoraTypography.titleMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Tap "New Trip" to create your next itinerary.',
                                style: PlanoraTypography.bodySmall,
                              ),
                            ],
                          ),
                        )
                      else if (context.isCompact)
                        Column(
                          children: filteredTrips
                              .map(
                                (trip) => Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: _TripListCard(
                                    trip: trip,
                                    onTap: () => context.push('/plan/${trip.id}'),
                                  ),
                                ),
                              )
                              .toList(),
                        )
                      else
                        Wrap(
                          spacing: PlanoraSpacing.md,
                          runSpacing: PlanoraSpacing.md,
                          children: filteredTrips.map((trip) {
                            return SizedBox(
                              width: 530,
                              child: _TripListCard(
                                trip: trip,
                                onTap: () => context.push('/plan/${trip.id}'),
                              ),
                            );
                          }).toList(),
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
      ],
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
    return Material(
      color: PlanoraColors.ctaDark,
      borderRadius: PlanoraRadii.cardBorder,
      child: InkWell(
        onTap: onTap,
        borderRadius: PlanoraRadii.cardBorder,
        child: Container(
          padding: const EdgeInsets.all(PlanoraSpacing.lg),
          decoration: BoxDecoration(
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
                          'DAY 01 · ${trip.status.label.toUpperCase()}',
                          overflow: TextOverflow.ellipsis,
                          style: PlanoraTypography.monoTag.copyWith(
                            color: PlanoraColors.ctaDarkInk
                                .withValues(alpha: 0.72),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '01',
                          style: PlanoraTypography.displayHero.copyWith(
                            color: PlanoraColors.ctaDarkInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
                          'PROGRESS  1 / ${trip.totalDays}',
                          style: PlanoraTypography.monoTag.copyWith(
                            color: PlanoraColors.ctaDarkInk,
                          ),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          width: 96,
                          child: ClipRRect(
                            borderRadius: PlanoraRadii.pillBorder,
                            child: LinearProgressIndicator(
                              value: 1 / trip.totalDays,
                              minHeight: 4,
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.18),
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                PlanoraColors.accent,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          trip.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PlanoraTypography.headlineMedium.copyWith(
                            color: PlanoraColors.ctaDarkInk,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${trip.stopCount} places · ${trip.formattedDateRange}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PlanoraTypography.monoData.copyWith(
                            fontSize: 11,
                            color: PlanoraColors.ctaDarkInk
                                .withValues(alpha: 0.72),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    LucideIcons.chevronRight,
                    color: PlanoraColors.ctaDarkInk,
                    size: 20,
                  ),
                ],
              ),
            ],
          ),
        ),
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
        vertical: 36,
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
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              color: PlanoraColors.accentSoft,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: PlanoraColors.accentBorder),
            ),
            child: const Icon(
              LucideIcons.compass,
              size: 28,
              color: PlanoraColors.accentInk,
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'No plans yet? Let Planora do the planning.',
            textAlign: TextAlign.center,
            style: PlanoraTypography.headlineLarge.copyWith(
              fontSize: 22,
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
            icon: LucideIcons.mapPinPlus,
            variant: PlanoraButtonVariant.primary,
            onPressed: onCreate,
          ),
        ],
      ),
    );
  }
}

class _SavedFolderSpotlight extends StatelessWidget {
  const _SavedFolderSpotlight({required this.folder, required this.onTap});

  final SavedFolder? folder;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PlanoraCard(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(
              color: PlanoraColors.accentSoft,
              borderRadius: PlanoraRadii.mdBorder,
            ),
            child: const Icon(
              LucideIcons.bookmark,
              size: 20,
              color: PlanoraColors.accentInk,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'SAVED FOLDER',
                  style: PlanoraTypography.monoTag.copyWith(
                    color: PlanoraColors.inkMuted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  folder?.title ?? 'Create your first Saved Folder',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PlanoraTypography.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  folder != null
                      ? '${folder!.spotCount} saved spots · ${folder!.city}'
                      : 'Collect restaurants, landmarks & cafes',
                  style: PlanoraTypography.bodySmall.copyWith(
                    color: PlanoraColors.accentInk,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const Icon(
            LucideIcons.chevronRight,
            size: 18,
            color: PlanoraColors.inkMuted,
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
    final (tone, barColor) = switch (trip.status) {
      TripStatus.active => (PlanoraTagTone.coral, PlanoraColors.accent),
      TripStatus.upcoming => (PlanoraTagTone.sage, PlanoraColors.sage),
      TripStatus.completed => (PlanoraTagTone.neutral, PlanoraColors.lavender),
      TripStatus.trashed => (PlanoraTagTone.danger, PlanoraColors.danger),
    };

    final memberList = trip.members.values.toList();

    return PlanoraCard(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PlanoraStatusTag(label: trip.status.label, tone: tone),
                const SizedBox(height: 8),
                Text(
                  trip.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: PlanoraTypography.titleMedium,
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.only(left: 10),
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(color: barColor, width: 2.5),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trip.formattedDateRange,
                        style: PlanoraTypography.monoData.copyWith(
                          fontSize: 11,
                          color: PlanoraColors.inkSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${trip.stopCount} places · ${trip.destination.city}',
                        style: PlanoraTypography.monoData.copyWith(
                          fontSize: 11,
                          color: PlanoraColors.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    ...memberList.take(3).map(
                          (m) => Container(
                            width: 24,
                            height: 24,
                            margin: const EdgeInsets.only(right: 4),
                            decoration: BoxDecoration(
                              color: barColor,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              m.initials,
                              style: PlanoraTypography.monoTag.copyWith(
                                color: Colors.white,
                                fontSize: 9.5,
                              ),
                            ),
                          ),
                        ),
                    if (trip.createdWithAI) ...[
                      const SizedBox(width: 4),
                      const PlanoraStatusTag(
                        label: 'AI PLAN',
                        tone: PlanoraTagTone.neutral,
                        icon: LucideIcons.sparkles,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: PlanoraColors.surfaceSecondary,
              borderRadius: PlanoraRadii.mdBorder,
              border: Border.all(color: PlanoraColors.border),
            ),
            child: Icon(
              LucideIcons.mapPin,
              size: 24,
              color: barColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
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
          color: selected ? PlanoraColors.ctaDark : PlanoraColors.surface,
          borderRadius: PlanoraRadii.smBorder,
          border: Border.all(
            color: selected ? PlanoraColors.ctaDark : PlanoraColors.border,
          ),
        ),
        child: Text(
          label,
          style: PlanoraTypography.labelLarge.copyWith(
            fontSize: 12,
            color: selected
                ? PlanoraColors.ctaDarkInk
                : PlanoraColors.inkSecondary,
          ),
        ),
      ),
    );
  }
}
