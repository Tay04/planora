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
import '../../../core/widgets/loading_button.dart';
import '../../../core/widgets/planora_button.dart';
import '../../plan_hub/domain/trip_models.dart';

/// Full-screen Plan Trash page (`/profile/trash`):
/// - Sticky AppBar: Back | Plan Trash
/// - Multi-select trashed trip cards with left Checkbox, title, dates, days/nights,
///   stop count, and cover photo thumbnail (no per-card Restore/Delete buttons)
/// - Fixed bottom batch bar: Select All | Delete Permanently | Restore
/// - Owner-only enforcement with confirmation before permanent deletion
class PlanTrashScreen extends ConsumerStatefulWidget {
  const PlanTrashScreen({super.key});

  @override
  ConsumerState<PlanTrashScreen> createState() => _PlanTrashScreenState();
}

class _PlanTrashScreenState extends ConsumerState<PlanTrashScreen> {
  final Set<String> _selectedIds = {};
  bool _processing = false;
  bool _restoring = false;
  bool _restoreSuccess = false;

  static const List<Color> _cardTints = [
    PlanoraColors.accentSoft,
    PlanoraColors.sageSoft,
    PlanoraColors.ochreSoft,
    PlanoraColors.lavenderSoft,
  ];

  static const List<Color> _cardAccents = [
    PlanoraColors.accent,
    PlanoraColors.sage,
    PlanoraColors.ochre,
    PlanoraColors.lavender,
  ];

  void _toggleTrip(String tripId) {
    setState(() {
      _restoreSuccess = false;
      if (!_selectedIds.remove(tripId)) {
        _selectedIds.add(tripId);
      }
    });
  }

  void _toggleSelectAll(List<Trip> trashed) {
    setState(() {
      _restoreSuccess = false;
      final allIds = trashed.map((t) => t.id).toSet();
      if (_selectedIds.length == allIds.length && allIds.isNotEmpty) {
        _selectedIds.clear();
      } else {
        _selectedIds
          ..clear()
          ..addAll(allIds);
      }
    });
  }

  Future<void> _restoreSelected(List<Trip> trashed, String? currentUid) async {
    if (_processing || _selectedIds.isEmpty) return;
    final targets = trashed.where((t) => _selectedIds.contains(t.id)).toList();
    if (targets.isEmpty) return;

    setState(() {
      _processing = true;
      _restoring = true;
      _restoreSuccess = false;
    });
    try {
      final repo = ref.read(tripRepositoryProvider);
      for (final trip in targets) {
        await repo.restoreTripFromTrash(trip.id, ownerUid: currentUid);
      }
      if (!mounted) return;
      final count = targets.length;
      setState(() {
        _selectedIds.clear();
        _restoring = false;
        _restoreSuccess = true;
        _processing = false;
      });
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Restored $count ${count == 1 ? 'trip' : 'trips'} to My Trips',
          ),
        ),
      );
      await showBriefButtonSuccessBeat(context);
      if (mounted && _restoreSuccess) {
        setState(() => _restoreSuccess = false);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _processing = false;
        _restoring = false;
        _restoreSuccess = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: PlanoraColors.danger,
          content: Text('Unable to restore selected trips. Please try again.'),
        ),
      );
    }
  }

  Future<void> _confirmDeleteSelected(
    List<Trip> trashed,
    String? currentUid,
  ) async {
    if (_processing || _selectedIds.isEmpty) return;
    final targets = trashed.where((t) => _selectedIds.contains(t.id)).toList();
    if (targets.isEmpty) return;
    final count = targets.length;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PlanoraColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: PlanoraRadii.cardBorder,
        ),
        title: Text(
          'Delete permanently?',
          style: PlanoraTypography.headlineMedium,
        ),
        content: Text(
          'Permanently delete $count selected ${count == 1 ? 'trip' : 'trips'}? This action cannot be undone.',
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
            key: const ValueKey('plan-trash-confirm-delete-btn'),
            label: 'Delete Permanently',
            hasError: true,
            compact: true,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _processing = true);
    try {
      final repo = ref.read(tripRepositoryProvider);
      for (final trip in targets) {
        await repo.deleteTripPermanently(trip.id, ownerUid: currentUid);
      }
      if (!mounted) return;
      setState(() {
        _selectedIds.clear();
        _processing = false;
      });
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Permanently deleted $count ${count == 1 ? 'trip' : 'trips'}',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _processing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: PlanoraColors.danger,
          content: Text('Unable to delete selected trips. Please try again.'),
        ),
      );
    }
  }

  String _formatDateLine(Trip trip) {
    final daysStr = '${trip.totalDays} ${trip.totalDays == 1 ? 'Day' : 'Days'}';
    final nightsStr = trip.totalNights > 0
        ? ', ${trip.totalNights} ${trip.totalNights == 1 ? 'Night' : 'Nights'}'
        : '';
    if (trip.isFlexible || trip.startDate == null || trip.endDate == null) {
      return '$daysStr$nightsStr';
    }
    final startStr = DateFormat('MMM d').format(trip.startDate!);
    final endStr = DateFormat('MMM d, yyyy').format(trip.endDate!);
    return '$startStr – $endStr · $daysStr$nightsStr';
  }

  @override
  Widget build(BuildContext context) {
    final currentUid = ref.watch(authStateProvider).value?.uid;
    final trashedAsync = ref.watch(trashedTripsStreamProvider);
    final pad = context.horizontalPadding;

    final ownedTrashed = (trashedAsync.value ?? const <Trip>[])
        .where((t) => currentUid != null && t.createdBy == currentUid)
        .toList();

    // Keep selection pruned to existing trashed trip IDs
    final validIds = ownedTrashed.map((t) => t.id).toSet();
    final selectedCount =
        _selectedIds.where((id) => validIds.contains(id)).length;
    final allSelected =
        ownedTrashed.isNotEmpty && selectedCount == ownedTrashed.length;
    final hasSelection = selectedCount > 0;

    return Scaffold(
      backgroundColor: PlanoraColors.canvas,
      appBar: AppBar(
        backgroundColor: PlanoraColors.canvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        leading: IconButton(
          key: const ValueKey('plan-trash-back-btn'),
          tooltip: 'Back',
          icon: const Icon(LucideIcons.arrowLeft),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/profile');
            }
          },
        ),
        title: Text('Plan Trash', style: PlanoraTypography.headlineMedium),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1),
        ),
      ),
      body: trashedAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Unable to load trashed trips: $err',
              style: PlanoraTypography.bodySmall,
              textAlign: TextAlign.center,
            ),
          ),
        ),
        data: (_) {
          if (ownedTrashed.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset(
                      PlanoraAssets.emptyTrips,
                      width: 132,
                      height: 132,
                      fit: BoxFit.contain,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'No trashed trips',
                      style: PlanoraTypography.headlineMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Deleted trips stay here until you restore them or remove them permanently.',
                      textAlign: TextAlign.center,
                      style: PlanoraTypography.bodySmall,
                    ),
                  ],
                ),
              ),
            );
          }

          return Column(
            children: [
              Expanded(
                child: ListView.separated(
                  padding: EdgeInsets.fromLTRB(pad, 16, pad, 24),
                  itemCount: ownedTrashed.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, idx) {
                    final trip = ownedTrashed[idx];
                    final isSelected = _selectedIds.contains(trip.id);
                    final bg = _cardTints[idx % _cardTints.length];
                    final accent = _cardAccents[idx % _cardAccents.length];

                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            // Left circular selection checkbox
                            Checkbox(
                              key: ValueKey('plan-trash-checkbox-${trip.id}'),
                              value: isSelected,
                              activeColor: PlanoraColors.accent,
                              shape: const CircleBorder(),
                              onChanged: _processing
                                  ? null
                                  : (_) => _toggleTrip(trip.id),
                            ),
                            const SizedBox(width: 4),
                            // Trashed trip card
                            Expanded(
                              child: InkWell(
                                key: ValueKey('plan-trash-card-${trip.id}'),
                                borderRadius: PlanoraRadii.cardBorder,
                                onTap: _processing
                                    ? null
                                    : () => _toggleTrip(trip.id),
                                child: AnimatedContainer(
                                  duration: PlanoraDurations.fast,
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: bg,
                                    borderRadius: PlanoraRadii.cardBorder,
                                    border: Border.all(
                                      color: isSelected
                                          ? PlanoraColors.accent
                                          : PlanoraColors.border,
                                      width: isSelected ? 1.6 : 1,
                                    ),
                                  ),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              trip.title,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: PlanoraTypography
                                                  .titleMedium
                                                  .copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            const SizedBox(height: 10),
                                            Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Container(
                                                  width: 2.5,
                                                  height: 36,
                                                  decoration: BoxDecoration(
                                                    color: accent.withValues(
                                                      alpha: 0.45,
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(2),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment.start,
                                                    children: [
                                                      Text(
                                                        _formatDateLine(trip),
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: PlanoraTypography
                                                            .bodySmall
                                                            .copyWith(
                                                          color: PlanoraColors
                                                              .inkSecondary,
                                                        ),
                                                      ),
                                                      const SizedBox(height: 2),
                                                      Text(
                                                        '${trip.stopCount} ${trip.stopCount == 1 ? 'place' : 'places'}',
                                                        style: PlanoraTypography
                                                            .bodySmall
                                                            .copyWith(
                                                          color: PlanoraColors
                                                              .inkSecondary,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      _TrashedTripCover(trip: trip),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),

              // Fixed Bottom Action Bar: Select All | Delete Permanently | Restore
              Container(
                width: double.infinity,
                decoration: const BoxDecoration(
                  color: PlanoraColors.surface,
                  border: Border(top: BorderSide(color: PlanoraColors.border)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(pad, 8, pad, 12),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final selectAllControl = InkWell(
                              key: const ValueKey('plan-trash-select-all'),
                              borderRadius: PlanoraRadii.pillBorder,
                              onTap: _processing
                                  ? null
                                  : () => _toggleSelectAll(ownedTrashed),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 2,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Checkbox(
                                      value: allSelected,
                                      activeColor: PlanoraColors.accent,
                                      shape: const CircleBorder(),
                                      visualDensity: VisualDensity.compact,
                                      onChanged: _processing
                                          ? null
                                          : (_) =>
                                              _toggleSelectAll(ownedTrashed),
                                    ),
                                    Text(
                                      'Select All',
                                      style: PlanoraTypography.labelLarge
                                          .copyWith(fontSize: 13),
                                    ),
                                  ],
                                ),
                              ),
                            );

                            final deleteButton = OutlinedButton(
                              key: const ValueKey('plan-trash-delete-btn'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: hasSelection
                                    ? PlanoraColors.danger
                                    : PlanoraColors.inkMuted,
                                side: BorderSide(
                                  color: hasSelection
                                      ? PlanoraColors.danger
                                      : PlanoraColors.border,
                                ),
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                              ),
                              onPressed: (hasSelection && !_processing)
                                  ? () => _confirmDeleteSelected(
                                        ownedTrashed,
                                        currentUid,
                                      )
                                  : null,
                              child: Text(
                                'Delete Permanently',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PlanoraTypography.labelLarge.copyWith(
                                  fontSize: 12.5,
                                  color: hasSelection
                                      ? PlanoraColors.danger
                                      : PlanoraColors.inkMuted,
                                ),
                              ),
                            );

                            final restoreButton = LoadingButton(
                              key: const ValueKey('plan-trash-restore-btn'),
                              label: 'Restore',
                              loadingLabel: 'Restoring...',
                              successLabel: 'Restored!',
                              variant: PlanoraButtonVariant.primary,
                              compact: true,
                              height: 40,
                              borderRadius: PlanoraRadii.pillBorder,
                              disabledBackgroundColor:
                                  PlanoraColors.surfaceTertiary,
                              disabledForegroundColor: PlanoraColors.inkMuted,
                              state: _restoring
                                  ? LoadingButtonState.loading
                                  : (_restoreSuccess
                                      ? LoadingButtonState.success
                                      : LoadingButtonState.idle),
                              onPressed: (hasSelection && !_processing)
                                  ? () => _restoreSelected(
                                        ownedTrashed,
                                        currentUid,
                                      )
                                  : null,
                            );

                            if (constraints.maxWidth < 500) {
                              return Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      selectAllControl,
                                      const Spacer(),
                                      if (hasSelection)
                                        Text(
                                          '$selectedCount selected',
                                          style: PlanoraTypography.bodySmall
                                              .copyWith(
                                            color: PlanoraColors.accentInk,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    children: [
                                      Expanded(child: deleteButton),
                                      const SizedBox(width: 10),
                                      Expanded(child: restoreButton),
                                    ],
                                  ),
                                ],
                              );
                            }

                            return Row(
                              children: [
                                selectAllControl,
                                const Spacer(),
                                deleteButton,
                                const SizedBox(width: 8),
                                restoreButton,
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _TrashedTripCover extends StatelessWidget {
  const _TrashedTripCover({required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context) {
    final url = trip.coverPhotoUrl?.trim();
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 92,
        height: 68,
        color: PlanoraColors.surface.withValues(alpha: 0.72),
        child: (url != null && url.isNotEmpty)
            ? Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _placeholder(),
              )
            : _placeholder(),
      ),
    );
  }

  Widget _placeholder() {
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Image.asset(
        PlanoraAssets.tripThumbnailAsset(trip.title, trip.destination.city),
        fit: BoxFit.contain,
      ),
    );
  }
}
