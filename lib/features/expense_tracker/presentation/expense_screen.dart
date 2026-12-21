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
import '../../../core/widgets/animated_navigation_arrow.dart';
import '../../../core/widgets/animated_number_pop_in.dart';
import '../../../core/widgets/planora_button.dart';
import '../../../core/widgets/planora_card.dart';
import '../../../core/widgets/planora_pricing_row.dart';
import '../../../core/widgets/planora_sliding_tabs.dart';
import '../../../core/widgets/planora_status_tag.dart';
import '../../../core/widgets/planora_trip_cover_thumb.dart';
import '../../ask_ai/presentation/widgets/ask_ai_preference_cards.dart';
import '../../plan_hub/domain/trip_models.dart';
import '../data/fx_invite_repository.dart';
import '../domain/expense_models.dart';
import 'widgets/linked_place_expenses_sheet.dart';
import 'widgets/log_expense_modal.dart';

/// Phase 3 Expense Screen (`/expense`):
/// - Adaptive 2-pane dashboard on Tablet & Desktop Flutter Web (Transactions left,
///   Spending Overview + fl_chart Donut/Bar + Minimum-Cash-Flow Settlement right).
/// - Centered 460px dialog for `+ Log Expense` on Web/Tablet; bottom sheet on Mobile.
/// - Strict integer minor-unit math and private vs. group expense visibility isolation.
class ExpenseScreen extends ConsumerStatefulWidget {
  const ExpenseScreen({super.key, this.initialTripId});

  final String? initialTripId;

  @override
  ConsumerState<ExpenseScreen> createState() => _ExpenseScreenState();
}

class _ExpenseScreenState extends ConsumerState<ExpenseScreen> {
  String? _selectedTripId;
  String _categoryFilter = 'All';
  String _visibilityFilter = 'All'; // 'All' | 'Group' | 'Private'
  bool _showFilters = false;
  int _activeTab = 0; // 0 = Transactions (default), 1 = Planned Costs
  bool _isTripSelectorOpen = false;
  String? _expandedDaysTripId;
  final Set<int> _expandedPlannedDays = <int>{};
  int _mySpendingPopInToken = 0;
  String? _lastTrackedTripId;
  int? _lastRenderedMySpendingMinor;
  String? _pendingPopInTripId;
  int? _pendingPopInBaselineMinor;
  DateTime? _pendingPopInExpiresAt;

  void _clearPendingSpendingPopIn() {
    _pendingPopInTripId = null;
    _pendingPopInBaselineMinor = null;
    _pendingPopInExpiresAt = null;
  }

  bool _isPlannedDayExpanded(String tripId, int dayIdx) {
    return _expandedDaysTripId == tripId &&
        _expandedPlannedDays.contains(dayIdx);
  }

  void _togglePlannedDay(String tripId, int dayIdx) {
    setState(() {
      if (_expandedDaysTripId != tripId) {
        _expandedDaysTripId = tripId;
        _expandedPlannedDays
          ..clear()
          ..add(dayIdx);
      } else if (_expandedPlannedDays.contains(dayIdx)) {
        _expandedPlannedDays.remove(dayIdx);
      } else {
        _expandedPlannedDays.add(dayIdx);
      }
    });
  }

  void _resetExpandedPlannedDays() {
    _expandedDaysTripId = null;
    _expandedPlannedDays.clear();
  }

  @override
  void initState() {
    super.initState();
    final incoming = widget.initialTripId?.trim();
    if (incoming != null && incoming.isNotEmpty) {
      _selectedTripId = incoming;
      Future.microtask(() {
        if (mounted) {
          ref.read(selectedExpenseTripIdProvider.notifier).setTripId(incoming);
        }
      });
    } else {
      _selectedTripId = ref.read(selectedExpenseTripIdProvider);
    }
  }

  @override
  void didUpdateWidget(covariant ExpenseScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final incoming = widget.initialTripId?.trim();
    if (incoming != null &&
        incoming.isNotEmpty &&
        incoming != oldWidget.initialTripId?.trim() &&
        incoming != _selectedTripId) {
      _selectedTripId = incoming;
      _categoryFilter = 'All';
      _visibilityFilter = 'All';
      _showFilters = false;
      _resetExpandedPlannedDays();
      _clearPendingSpendingPopIn();
      Future.microtask(() {
        if (mounted) {
          ref.read(selectedExpenseTripIdProvider.notifier).setTripId(incoming);
        }
      });
    }
  }

  String _friendlyExpenseLoadError(Object? error) {
    final lower = (error ?? '').toString().toLowerCase();
    if (lower.contains('permission-denied') ||
        lower.contains('insufficient permissions')) {
      return 'Unable to load expenses for this trip. Please retry or check your trip access.';
    }
    if (lower.contains('unavailable') ||
        lower.contains('network') ||
        lower.contains('failed host lookup') ||
        lower.contains('socketexception')) {
      return 'Connection issue while loading expenses. Please check your internet and try again.';
    }
    return 'Unable to load expenses right now. Please try again.';
  }

  Future<void> _openLogExpenseModal(
    Trip trip,
    String uid, {
    ExpenseItem? existing,
    TripStop? initialLinkedStop,
    String? initialTitle,
    String? initialAmountInput,
    String? initialCurrency,
    String? initialCategory,
    DateTime? initialSpentAt,
    String? initialReceiptUrl,
  }) async {
    final baselineTripId = _lastTrackedTripId == trip.id ? trip.id : null;
    final baselineSpendingMinor =
        baselineTripId != null ? _lastRenderedMySpendingMinor : null;
    _clearPendingSpendingPopIn();

    final bool? saved;
    if (context.isCompact) {
      saved = await showModalBottomSheet<bool>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (modalCtx) {
          final mq = MediaQuery.of(modalCtx);
          final availableHeight =
              (mq.size.height - mq.viewInsets.bottom - mq.padding.top - 12)
                  .clamp(280.0, mq.size.height * 0.90);
          return Padding(
            padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
            child: SizedBox(
              height: availableHeight,
              child: LogExpenseModal(
                trip: trip,
                currentUid: uid,
                existing: existing,
                initialLinkedStop: initialLinkedStop,
                initialTitle: initialTitle,
                initialAmountInput: initialAmountInput,
                initialCurrency: initialCurrency,
                initialCategory: initialCategory,
                initialSpentAt: initialSpentAt,
                initialReceiptUrl: initialReceiptUrl,
              ),
            ),
          );
        },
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
              currentUid: uid,
              existing: existing,
              initialLinkedStop: initialLinkedStop,
              initialTitle: initialTitle,
              initialAmountInput: initialAmountInput,
              initialCurrency: initialCurrency,
              initialCategory: initialCategory,
              initialSpentAt: initialSpentAt,
              initialReceiptUrl: initialReceiptUrl,
            ),
          ),
        ),
      );
    }

    if (saved == true && mounted) {
      if (baselineSpendingMinor != null && _lastTrackedTripId == trip.id) {
        if (_lastRenderedMySpendingMinor != null &&
            _lastRenderedMySpendingMinor != baselineSpendingMinor) {
          setState(() => _mySpendingPopInToken++);
        } else {
          _pendingPopInTripId = trip.id;
          _pendingPopInBaselineMinor = baselineSpendingMinor;
          _pendingPopInExpiresAt =
              DateTime.now().add(const Duration(seconds: 3));
        }
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            existing == null ? 'Expense saved' : 'Expense updated',
          ),
        ),
      );
    }
  }

  void _showReadOnlyReceiptDialog(
    BuildContext context, {
    required String title,
    required String receiptUrl,
  }) {
    showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (dialogCtx) => Dialog(
        backgroundColor: PlanoraColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: PlanoraRadii.cardBorder,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520, maxHeight: 680),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PlanoraTypography.headlineMedium.copyWith(
                          fontSize: 17,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      icon: const Icon(LucideIcons.x, size: 18),
                      onPressed: () => Navigator.of(dialogCtx).pop(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 4.0,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Image.network(
                      receiptUrl,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Padding(
                        padding: EdgeInsets.all(32),
                        child: Icon(
                          LucideIcons.receiptText,
                          size: 40,
                          color: PlanoraColors.inkMuted,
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

  Future<void> _openTripSelector(List<Trip> orderedTrips, Trip activeTrip) async {
    if (_isTripSelectorOpen) return;
    _isTripSelectorOpen = true;

    String? chosenId;
    try {
      if (context.isCompact) {
        chosenId = await showModalBottomSheet<String>(
          context: context,
          useRootNavigator: true,
          isScrollControlled: true,
          backgroundColor: PlanoraColors.surface,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          builder: (modalCtx) {
            // Guard against rapid double-taps popping twice during dismiss.
            var hasPopped = false;
            return ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(modalCtx).height * 0.72,
              ),
              child: _TripPickerList(
                trips: orderedTrips,
                selectedTripId: activeTrip.id,
                onSelected: (tripId) {
                  if (hasPopped) return;
                  hasPopped = true;
                  Navigator.of(modalCtx).pop(tripId);
                },
              ),
            );
          },
        );
      } else {
        chosenId = await showDialog<String>(
          context: context,
          useRootNavigator: true,
          builder: (dialogCtx) {
            // IMPORTANT: Always pop via `dialogCtx` (root Navigator) — never
            // outer ExpenseScreen `context` (inner StatefulShellBranch Navigator).
            var hasPopped = false;
            return Dialog(
              backgroundColor: PlanoraColors.surface,
              shape: const RoundedRectangleBorder(
                borderRadius: PlanoraRadii.cardBorder,
                side: BorderSide(color: PlanoraColors.border),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460, maxHeight: 560),
                child: _TripPickerList(
                  trips: orderedTrips,
                  selectedTripId: activeTrip.id,
                  onSelected: (tripId) {
                    if (hasPopped) return;
                    hasPopped = true;
                    Navigator.of(dialogCtx).pop(tripId);
                  },
                ),
              ),
            );
          },
        );
      }
    } finally {
      _isTripSelectorOpen = false;
    }

    if (chosenId != null && chosenId != _selectedTripId && mounted) {
      ref.read(selectedExpenseTripIdProvider.notifier).setTripId(chosenId);
      setState(() {
        _selectedTripId = chosenId;
        // Reset per-trip filters so previous trip filters never hide the new trip's data.
        _categoryFilter = 'All';
        _visibilityFilter = 'All';
        _showFilters = false;
        _resetExpandedPlannedDays();
      });
    }
  }

  Widget _buildStickyHeader(
    BuildContext context, {
    required double pad,
    Trip? activeTrip,
    String uid = '',
  }) {
    return Container(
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
          constraints: const BoxConstraints(maxWidth: 780),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Expense', style: PlanoraTypography.headlineLarge),
                    /*
                    if (!context.isCompact) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Multi-currency spending, shared splits & budget tracking.',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PlanoraTypography.bodySmall,
                      ),
                    ],
                    */
                  ],
                ),
              ),
              if (activeTrip != null && !context.isCompact) ...[
                const SizedBox(width: 10),
                PlanoraButton(
                  label: 'Log Expense',
                  icon: LucideIcons.plus,
                  variant: PlanoraButtonVariant.primary,
                  compact: true,
                  onPressed: () => _openLogExpenseModal(activeTrip, uid),
                ),
              ],
              if (activeTrip != null) ...[
                const SizedBox(width: 8),
                Tooltip(
                  message: 'Record Book Settings',
                  child: InkWell(
                    key: const ValueKey('expense-settings-btn'),
                    borderRadius: PlanoraRadii.smBorder,
                    onTap: () =>
                        context.push('/expense/${activeTrip.id}/settings'),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: PlanoraColors.surface,
                        borderRadius: PlanoraRadii.smBorder,
                        border: Border.all(color: PlanoraColors.border),
                      ),
                      child: const Icon(
                        LucideIcons.settings,
                        size: 18,
                        color: PlanoraColors.inkPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(selectedExpenseTripIdProvider, (previous, next) {
      if (next != null && next.isNotEmpty && next != _selectedTripId && mounted) {
        setState(() {
          _selectedTripId = next;
          _categoryFilter = 'All';
          _visibilityFilter = 'All';
          _showFilters = false;
          _resetExpandedPlannedDays();
        });
      }
    });

    final tripsAsync = ref.watch(tripsStreamProvider);
    final boundTripId = ref.watch(selectedExpenseTripIdProvider);
    final user = ref.watch(authStateProvider).value;
    final pad = context.horizontalPadding;

    return tripsAsync.when(
      loading: () => Column(
        children: [
          _buildStickyHeader(context, pad: pad),
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 14),
                  Text(
                    'Loading your travel expenses...',
                    style: PlanoraTypography.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      error: (err, _) => Column(
        children: [
          _buildStickyHeader(context, pad: pad),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(pad, PlanoraSpacing.md, pad, 36),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: PlanoraCard(
                    backgroundColor: PlanoraColors.dangerSoft,
                    borderColor: PlanoraColors.danger,
                    padding: const EdgeInsets.all(PlanoraSpacing.lg),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Image.asset(
                          PlanoraAssets.stateError,
                          width: 56,
                          height: 56,
                          fit: BoxFit.contain,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Unable to load your trips',
                                style: PlanoraTypography.titleMedium.copyWith(
                                  color: PlanoraColors.danger,
                                ),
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
                                onPressed: () =>
                                    ref.invalidate(tripsStreamProvider),
                              ),
                            ],
                          ),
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
      data: (trips) {
        if (trips.isEmpty) {
          return Column(
            children: [
              _buildStickyHeader(context, pad: pad),
              Expanded(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(pad, 36, pad, 36),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 540),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: PlanoraSpacing.xl,
                          vertical: 38,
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
                              PlanoraAssets.emptyExpenses,
                              width: 158,
                              height: 158,
                              fit: BoxFit.contain,
                            ),
                            const SizedBox(height: 18),
                            Text(
                              'Every great journey starts with a plan.',
                              textAlign: TextAlign.center,
                              style: PlanoraTypography.headlineLarge.copyWith(
                                fontSize: 22,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Create your first trip to start managing your travel budget and tracking expenses.',
                              textAlign: TextAlign.center,
                              style: PlanoraTypography.bodyMedium.copyWith(
                                color: PlanoraColors.inkSecondary,
                              ),
                            ),
                            const SizedBox(height: 24),
                            PlanoraButton(
                              label: 'Create My First Trip',
                              variant: PlanoraButtonVariant.primary,
                              fullWidth: true,
                              onPressed: () => context.push('/plan/new'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        }

        // Always prioritize newest created/updated trip first when no trip is bound
        final orderedTrips = List<Trip>.from(trips)
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

        final effectiveTripId =
            _selectedTripId ?? boundTripId ?? widget.initialTripId;
        final activeTrip = orderedTrips.firstWhere(
          (t) => t.id == effectiveTripId,
          orElse: () => orderedTrips.first,
        );

        final uid = user?.uid ?? '';
        final expensesAsync = ref.watch(tripExpensesProvider(activeTrip.id));
        final isInitialTripLoading =
            expensesAsync.isLoading && !expensesAsync.hasValue;
        final allExpenses = isInitialTripLoading
            ? const <ExpenseItem>[]
            : (expensesAsync.value ?? const <ExpenseItem>[]);
        final recordingCurrency = activeTrip.ledgerConfig.baseCurrency;
        final settlementCurrency = activeTrip.ledgerConfig.settlementCurrency;
        final fxBundle = ref.watch(fxRatesProvider(settlementCurrency)).value;
        final currencyLabel = recordingCurrency.toUpperCase() ==
                settlementCurrency.toUpperCase()
            ? settlementCurrency
            : '$recordingCurrency → $settlementCurrency';

        final isSoloTrip = activeTrip.isSoloTrip;
        final effectiveVisFilter =
            isSoloTrip && _visibilityFilter == 'Group' ? 'All' : _visibilityFilter;
        final filtered = allExpenses.where((e) {
          if (_categoryFilter != 'All' && e.category != _categoryFilter) {
            return false;
          }
          if (effectiveVisFilter == 'Group' && e.isPersonal) return false;
          if (effectiveVisFilter == 'Private' && !e.isPersonal) return false;
          return true;
        }).toList();

        final hasExpensesError = expensesAsync.hasError;
        final mySpendingMinor = hasExpensesError
            ? 0
            : allExpenses.fold<int>(0, (sum, e) {
                final rate = fxBundle?.strictRateToBase(e.currency);
                return sum +
                    e.incurredMinorForUser(
                      uid,
                      settlementCurrency,
                      rateToTarget: rate,
                    );
              });
        final budgetBreakdown = activeTrip.resolveBudgetBreakdown(
          fxRateToSettlement:
              fxBundle?.strictRateToBase(activeTrip.effectiveBudgetCurrency),
          currentUid: uid,
        );
        final myBudgetMinor = budgetBreakdown.personalBudgetMinor;
        final myRemainingMinor = myBudgetMinor - mySpendingMinor;
        final myBudgetRatio = myBudgetMinor > 0
            ? (mySpendingMinor / myBudgetMinor).clamp(0.0, 1.0)
            : (mySpendingMinor > 0 ? 1.0 : 0.0);

        if (!isInitialTripLoading && !hasExpensesError) {
          _lastTrackedTripId = activeTrip.id;
          _lastRenderedMySpendingMinor = mySpendingMinor;
          if (_pendingPopInTripId == activeTrip.id &&
              _pendingPopInBaselineMinor != null) {
            final expired = _pendingPopInExpiresAt != null &&
                DateTime.now().isAfter(_pendingPopInExpiresAt!);
            if (expired) {
              _clearPendingSpendingPopIn();
            } else if (mySpendingMinor != _pendingPopInBaselineMinor) {
              _clearPendingSpendingPopIn();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  setState(() => _mySpendingPopInToken++);
                }
              });
            }
          }
        }
        final mySpendingParts = ExpenseMath.formatSymbolMinorParts(
          mySpendingMinor,
          settlementCurrency,
        );

        final stopsAsync = ref.watch(tripStopsProvider(activeTrip.id));
        final allTripStops = stopsAsync.value ?? const <TripStop>[];
        final expensesByActivityId = <String, List<ExpenseItem>>{};
        for (final exp in allExpenses) {
          final aid = exp.activityId?.trim();
          if (aid != null && aid.isNotEmpty) {
            expensesByActivityId.putIfAbsent(aid, () => []).add(exp);
          }
        }

        final hasActiveFilter =
            _categoryFilter != 'All' || effectiveVisFilter != 'All';

        final transactionsPane = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Clickable "My Spending" card -> navigates to Overall Spending Screen
            NavigationArrowInteraction(
              child: InkWell(
                key: const ValueKey('my-spending-card'),
                borderRadius: PlanoraRadii.cardBorder,
                onTap: () =>
                    context.push('/expense/${activeTrip.id}/overview'),
                child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 16,
                ),
                decoration: BoxDecoration(
                  color: PlanoraColors.accentSoft,
                  borderRadius: PlanoraRadii.cardBorder,
                  border: Border.all(color: PlanoraColors.accentBorder),
                  boxShadow: PlanoraShadows.card,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'My Spending',
                                style: PlanoraTypography.labelLarge.copyWith(
                                  fontSize: 13,
                                  color: PlanoraColors.accentInk,
                                ),
                              ),
                              const SizedBox(height: 6),
                              if (isInitialTripLoading)
                                Row(
                                  key: ValueKey(
                                    'my-spending-loading-${activeTrip.id}',
                                  ),
                                  children: [
                                    const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: PlanoraColors.accentInk,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      'Loading...',
                                      style: PlanoraTypography.titleMedium
                                          .copyWith(
                                        color: PlanoraColors.inkMuted,
                                      ),
                                    ),
                                  ],
                                )
                              else if (hasExpensesError)
                                Text(
                                  'Unavailable',
                                  key: ValueKey(
                                    'my-spending-error-${activeTrip.id}',
                                  ),
                                  style: PlanoraTypography.headlineLarge
                                      .copyWith(
                                    fontSize: 24,
                                    color: PlanoraColors.danger,
                                  ),
                                )
                              else
                                Row(
                                  key: const ValueKey('my-spending-amount-row'),
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.baseline,
                                  textBaseline: TextBaseline.alphabetic,
                                  children: [
                                    Text(
                                      mySpendingParts.prefix,
                                      key: const ValueKey(
                                        'my-spending-currency-symbol',
                                      ),
                                      style: PlanoraTypography.displayHero
                                          .copyWith(
                                        fontSize: 30,
                                        color: PlanoraColors.inkPrimary,
                                      ),
                                    ),
                                    Flexible(
                                      child: AnimatedNumberPopIn(
                                        key: const ValueKey(
                                          'my-spending-amount-number',
                                        ),
                                        value: mySpendingParts.number,
                                        triggerToken: _mySpendingPopInToken,
                                        alignment: Alignment.centerLeft,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PlanoraTypography.displayHero
                                            .copyWith(
                                          fontSize: 30,
                                          color: PlanoraColors.inkPrimary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Image.asset(
                          PlanoraAssets.mascotBudget,
                          width: 72,
                          height: 72,
                          fit: BoxFit.contain,
                        ),
                      ],
                    ),
                    if (!isInitialTripLoading && !hasExpensesError) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'My Budget',
                                  style: PlanoraTypography.monoTag.copyWith(
                                    fontSize: 10,
                                    color: PlanoraColors.inkMuted,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  budgetBreakdown.fxConversionMissing
                                      ? 'Unavailable'
                                      : ExpenseMath.formatSymbolMinor(
                                          myBudgetMinor,
                                          settlementCurrency,
                                        ),
                                  style: PlanoraTypography.titleSmall.copyWith(
                                    fontSize: 13.5,
                                    color: PlanoraColors.inkPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  myRemainingMinor >= 0
                                      ? 'Remaining Budget'
                                      : 'Over Budget',
                                  style: PlanoraTypography.monoTag.copyWith(
                                    fontSize: 10,
                                    color: PlanoraColors.inkMuted,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  budgetBreakdown.fxConversionMissing
                                      ? 'Unavailable'
                                      : ExpenseMath.formatSymbolMinor(
                                          myRemainingMinor.abs(),
                                          settlementCurrency,
                                        ),
                                  style: PlanoraTypography.titleSmall.copyWith(
                                    fontSize: 13.5,
                                    color: myRemainingMinor >= 0
                                        ? PlanoraColors.sageInk
                                        : PlanoraColors.danger,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            myBudgetMinor == 0 && mySpendingMinor > 0
                                ? 'No budget'
                                : '${ExpenseMath.formatBudgetUsagePercent(mySpendingMinor, myBudgetMinor)} used',
                            style: PlanoraTypography.monoTag.copyWith(
                              fontSize: 10.5,
                              color: myRemainingMinor >= 0
                                  ? PlanoraColors.sageInk
                                  : PlanoraColors.danger,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: PlanoraRadii.pillBorder,
                        child: TweenAnimationBuilder<double>(
                          tween: Tween<double>(end: myBudgetRatio),
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : AnimatedNumberPopIn.duration,
                          curve: Curves.easeOutCubic,
                          builder: (_, animatedRatio, _) =>
                              LinearProgressIndicator(
                            key: const ValueKey('my-spending-budget-progress'),
                            value: animatedRatio,
                            minHeight: 6,
                            backgroundColor:
                                PlanoraColors.surface.withValues(alpha: 0.7),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              myRemainingMinor >= 0
                                  ? PlanoraColors.accent
                                  : PlanoraColors.danger,
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            'View overall spending',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PlanoraTypography.bodySmall.copyWith(
                              color: PlanoraColors.accentInk,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const AnimatedNavigationArrow(
                          icon: LucideIcons.chevronRight,
                          size: 15,
                          color: PlanoraColors.accentInk,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              ),
            ),
            const SizedBox(height: 14),

            // Segmented Sliding Switcher: Transactions (default) | Planned Costs
            PlanoraSlidingTabs(
              key: const ValueKey('expense-home-sliding-tabs'),
              indicatorKey: const ValueKey('expense-home-sliding-indicator'),
              trackColor: PlanoraColors.surfaceSecondary,
              trackBorderColor: PlanoraColors.border,
              trackPadding: const EdgeInsets.all(4),
              indicatorColor: PlanoraColors.surface,
              indicatorBoxShadow: PlanoraShadows.card,
              activeTextColor: PlanoraColors.inkPrimary,
              inactiveTextColor: PlanoraColors.inkMuted,
              tabPadding:
                  const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
              textStyle: PlanoraTypography.labelLarge.copyWith(fontSize: 13),
              items: [
                const PlanoraSlidingTabItem(
                  key: ValueKey('expense-tab-transactions'),
                  label: 'Transactions',
                ),
                PlanoraSlidingTabItem(
                  key: const ValueKey('expense-tab-planned-costs'),
                  label: allTripStops.isNotEmpty
                      ? 'Planned Costs (${allTripStops.length})'
                      : 'Planned Costs',
                ),
              ],
              selectedIndex: _activeTab,
              onSelected: (index) => setState(() => _activeTab = index),
            ),
            const SizedBox(height: 14),

            if (_activeTab == 1)
              _buildPlannedCostsTab(
                context,
                activeTrip: activeTrip,
                stopsAsync: stopsAsync,
                expensesByActivityId: expensesByActivityId,
                uid: uid,
                settlementCurrency: settlementCurrency,
                fxBundle: fxBundle,
              )
            else ...[
            // Filter icon button + expandable filter chips (Transactions tab only)
            Row(
              children: [
                InkWell(
                  key: const ValueKey('toggle-expense-filters-btn'),
                  borderRadius: PlanoraRadii.pillBorder,
                  onTap: () => setState(() => _showFilters = !_showFilters),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: (_showFilters || hasActiveFilter)
                          ? PlanoraColors.ctaDark
                          : PlanoraColors.surface,
                      borderRadius: PlanoraRadii.pillBorder,
                      border: Border.all(
                        color: (_showFilters || hasActiveFilter)
                            ? PlanoraColors.ctaDark
                            : PlanoraColors.border,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.listFilter,
                          size: 15,
                          color: (_showFilters || hasActiveFilter)
                              ? PlanoraColors.ctaDarkInk
                              : PlanoraColors.inkPrimary,
                        ),
                        if (hasActiveFilter) ...[
                          const SizedBox(width: 6),
                          Text(
                            'Filtered',
                            style: PlanoraTypography.labelLarge.copyWith(
                              fontSize: 12,
                              color: PlanoraColors.ctaDarkInk,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (hasActiveFilter)
                  InkWell(
                    borderRadius: PlanoraRadii.pillBorder,
                    onTap: () => setState(() {
                      _categoryFilter = 'All';
                      _visibilityFilter = 'All';
                    }),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Text(
                        'Clear',
                        style: PlanoraTypography.labelLarge.copyWith(
                          fontSize: 12,
                          color: PlanoraColors.accentInk,
                        ),
                      ),
                    ),
                  ),
              ],
            ),

            if (_showFilters || allExpenses.isNotEmpty) ...[
              if (!isSoloTrip) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: PlanoraSlidingTabs(
                    key: const ValueKey('expense-visibility-sliding-tabs'),
                    indicatorKey: const ValueKey(
                      'expense-visibility-sliding-indicator',
                    ),
                    expand: false,
                    scrollable: true,
                    trackColor: PlanoraColors.surface,
                    trackBorderColor: PlanoraColors.border,
                    trackPadding: const EdgeInsets.all(3),
                    indicatorColor: PlanoraColors.ctaDark,
                    activeTextColor: PlanoraColors.ctaDarkInk,
                    inactiveTextColor: PlanoraColors.inkSecondary,
                    tabPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    tabSpacing: 4,
                    textStyle:
                        PlanoraTypography.labelLarge.copyWith(fontSize: 12),
                    items: const [
                      PlanoraSlidingTabItem(label: 'All'),
                      PlanoraSlidingTabItem(label: 'Group'),
                      PlanoraSlidingTabItem(label: 'Private'),
                    ],
                    selectedIndex: switch (effectiveVisFilter) {
                      'Group' => 1,
                      'Private' => 2,
                      _ => 0,
                    },
                    onSelected: (index) => setState(() {
                      _visibilityFilter = const ['All', 'Group', 'Private'][index];
                    }),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: ['All', ...kExpenseCategories].map((cat) {
                    final selected = _categoryFilter == cat;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(cat),
                        selected: selected,
                        selectedColor: PlanoraColors.accentSoft,
                        backgroundColor: PlanoraColors.surface,
                        labelStyle: PlanoraTypography.labelLarge.copyWith(
                          fontSize: 12,
                          color: selected
                              ? PlanoraColors.accentInk
                              : PlanoraColors.inkSecondary,
                        ),
                        onSelected: (_) =>
                            setState(() => _categoryFilter = cat),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
            const SizedBox(height: 14),

            if (isInitialTripLoading)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 36),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(),
                      const SizedBox(height: 12),
                      Text(
                        'Loading expenses for ${activeTrip.title}...',
                        textAlign: TextAlign.center,
                        style: PlanoraTypography.bodySmall,
                      ),
                    ],
                  ),
                ),
              )
            else if (expensesAsync.hasError)
              PlanoraCard(
                key: const ValueKey('expense-load-error-card'),
                backgroundColor: PlanoraColors.dangerSoft,
                borderColor: PlanoraColors.danger,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Icon(
                            LucideIcons.circleAlert,
                            size: 16,
                            color: PlanoraColors.danger,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _friendlyExpenseLoadError(expensesAsync.error),
                            style: PlanoraTypography.bodySmall.copyWith(
                              color: PlanoraColors.danger,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    PlanoraButton(
                      key: const ValueKey('expense-load-retry-btn'),
                      label: 'Retry',
                      icon: LucideIcons.refreshCw,
                      variant: PlanoraButtonVariant.secondary,
                      compact: true,
                      onPressed: () {
                        ref.invalidate(tripExpensesProvider(activeTrip.id));
                      },
                    ),
                  ],
                ),
              )
            else if (allExpenses.isEmpty) ...[
              // Reference Screen 2: Clean Empty Expense Card + Expense Tips
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: PlanoraSpacing.xl,
                  vertical: 32,
                ),
                decoration: BoxDecoration(
                  color: PlanoraColors.surface,
                  borderRadius: PlanoraRadii.cardBorder,
                  border: Border.all(color: PlanoraColors.border),
                  boxShadow: PlanoraShadows.card,
                ),
                child: Column(
                  children: [
                    Image.asset(
                      PlanoraAssets.emptyExpenses,
                      width: 126,
                      height: 126,
                      fit: BoxFit.contain,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Log your first expense',
                      textAlign: TextAlign.center,
                      style: PlanoraTypography.headlineMedium.copyWith(
                        fontSize: 19,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Record your personal travel spending, or select companions for shared expenses to settle up in one tap.',
                      textAlign: TextAlign.center,
                      style: PlanoraTypography.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  const Icon(
                    LucideIcons.lightbulb,
                    size: 16,
                    color: PlanoraColors.ochreInk,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Expense Tips',
                    style: PlanoraTypography.titleSmall,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(PlanoraSpacing.md),
                decoration: BoxDecoration(
                  color: PlanoraColors.surfaceSecondary,
                  borderRadius: PlanoraRadii.cardBorder,
                  border: Border.all(color: PlanoraColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Personal expenses can be kept private to you, and only selected participants are included in the split.',
                      style: PlanoraTypography.bodySmall.copyWith(
                        color: PlanoraColors.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    /** 
                    Text(
                      '2. Shared expenses are visible to trip members, and only selected participants are included in the split.',
                      style: PlanoraTypography.bodySmall.copyWith(
                        color: PlanoraColors.inkPrimary,
                      ),
                    ),
                    */
                  ],
                ),
              ),
            ] else if (filtered.isEmpty)
              PlanoraCard(
                padding: const EdgeInsets.all(PlanoraSpacing.lg),
                child: Center(
                  child: Column(
                    children: [
                      const Icon(
                        LucideIcons.receiptText,
                        size: 26,
                        color: PlanoraColors.inkMuted,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'No expenses match your current filter',
                        style: PlanoraTypography.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Clear filters or log a new expense.',
                        textAlign: TextAlign.center,
                        style: PlanoraTypography.bodySmall,
                      ),
                    ],
                  ),
                ),
              )
            else
              ...filtered.map((item) {
                final payerName =
                    activeTrip.members[item.paidBy]?.name ?? 'Traveler';
                final canEdit = item.isPersonal
                    ? item.createdBy == uid
                    : (item.createdBy == uid || activeTrip.createdBy == uid);
                final settledAmountMinor = item.settledMinorFor(
                  settlementCurrency,
                  rateToTarget: fxBundle?.strictRateToBase(item.currency),
                );
                return Padding(
                  key: ValueKey('expense-tile-${activeTrip.id}-${item.id}'),
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _ExpenseListTile(
                    item: item,
                    settlementCurrency: settlementCurrency,
                    settledAmountMinor: settledAmountMinor,
                    payerName: payerName,
                    canEdit: canEdit,
                    onTap: canEdit
                        ? () => _openLogExpenseModal(
                              activeTrip,
                              uid,
                              existing: item,
                            )
                        : ((item.receiptUrl != null &&
                                item.receiptUrl!.trim().isNotEmpty)
                            ? () => _showReadOnlyReceiptDialog(
                                  context,
                                  title: item.title,
                                  receiptUrl: item.receiptUrl!.trim(),
                                )
                            : null),
                    onDelete: canEdit
                        ? () async {
                            await ref
                                .read(expenseRepositoryProvider)
                                .deleteExpense(activeTrip.id, item);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Deleted "${item.title}"'),
                                ),
                              );
                            }
                          }
                        : null,
                  ),
                );
              }),
            ],
          ],
        );

        return Column(
          children: [
            _buildStickyHeader(
              context,
              pad: pad,
              activeTrip: activeTrip,
              uid: uid,
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  pad,
                  PlanoraSpacing.md,
                  pad,
                  context.isCompact ? 20 : 36,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 780),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Dropdown / Vertical-Sheet Trip Plan Selector (newest first)
                        InkWell(
                          key: const ValueKey('expense-trip-selector'),
                          borderRadius: PlanoraRadii.cardBorder,
                          onTap: () => _openTripSelector(orderedTrips, activeTrip),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: PlanoraColors.surface,
                              borderRadius: PlanoraRadii.cardBorder,
                              border: Border.all(color: PlanoraColors.borderStrong),
                              boxShadow: PlanoraShadows.card,
                            ),
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                final isWide = constraints.maxWidth >= 520;
                                final dateOnly = activeTrip.isFlexible
                                    ? (activeTrip.preferredTravelPeriod
                                                ?.trim()
                                                .isNotEmpty ==
                                            true
                                        ? 'Flexible · ${activeTrip.preferredTravelPeriod!.trim()}'
                                        : 'Flexible dates')
                                    : (activeTrip.totalDays == 1
                                        ? DateFormat('MMM dd, yyyy')
                                            .format(activeTrip.startDate!)
                                        : '${DateFormat('MMM dd').format(activeTrip.startDate!)} - ${DateFormat('MMM dd, yyyy').format(activeTrip.endDate!)}');
                                final durationOnly = activeTrip.totalDays == 1
                                    ? '1 Day'
                                    : '${activeTrip.totalDays} Days, ${activeTrip.totalNights} Nights';
                                final thumbnail = PlanoraTripCoverThumb(
                                  trip: activeTrip,
                                  size: 38,
                                  borderRadius: PlanoraRadii.smBorder,
                                  placeholderBackground: PlanoraColors.accentSoft,
                                );
                                final trailingControls = Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (orderedTrips.length > 1) ...[
                                      const SizedBox(width: 8),
                                      PlanoraStatusTag(
                                        label: '${orderedTrips.length} TRIPS',
                                        tone: PlanoraTagTone.neutral,
                                      ),
                                    ],
                                    const SizedBox(width: 8),
                                    const Icon(
                                      LucideIcons.chevronDown,
                                      size: 18,
                                      color: PlanoraColors.inkSecondary,
                                    ),
                                  ],
                                );

                                if (isWide) {
                                  return Row(
                                    children: [
                                      thumbnail,
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              activeTrip.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: PlanoraTypography.titleSmall,
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              '${activeTrip.formattedDateRange} · $currencyLabel',
                                              style: PlanoraTypography.monoTag
                                                  .copyWith(
                                                color: PlanoraColors.inkMuted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      trailingControls,
                                    ],
                                  );
                                }

                                // Mobile / narrow layout: stack metadata cleanly so dates,
                                // days/nights, and currency pair are always 100% visible.
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        thumbnail,
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Text(
                                            activeTrip.title,
                                            style: PlanoraTypography.titleSmall,
                                          ),
                                        ),
                                        trailingControls,
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Padding(
                                      padding: const EdgeInsets.only(left: 50),
                                      child: Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            dateOnly,
                                            style: PlanoraTypography.monoTag
                                                .copyWith(
                                              color: PlanoraColors.inkMuted,
                                            ),
                                          ),
                                          Text(
                                            '·  $durationOnly',
                                            style: PlanoraTypography.monoTag
                                                .copyWith(
                                              color: PlanoraColors.inkMuted,
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: PlanoraColors.accentSoft,
                                              borderRadius:
                                                  PlanoraRadii.tagBorder,
                                            ),
                                            child: Text(
                                              currencyLabel,
                                              style: PlanoraTypography.monoTag
                                                  .copyWith(
                                                color: PlanoraColors.accentInk,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: PlanoraSpacing.md),

                        // Unified Mobile & Flutter Web flow: tap "My Spending" for Overall Spending analytics
                        // Keyed per trip ID so element state never leaks across rapid trip switches.
                        KeyedSubtree(
                          key: ValueKey('expense-trip-pane-${activeTrip.id}'),
                          child: transactionsPane,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Pinned Full-Width Primary Log Expense CTA on Compact Mobile
            if (context.isCompact)
              Container(
                padding: EdgeInsets.fromLTRB(pad, 10, pad, 14),
                decoration: const BoxDecoration(
                  color: PlanoraColors.canvas,
                  border: Border(top: BorderSide(color: PlanoraColors.border)),
                ),
                child: SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: Material(
                    color: PlanoraColors.ctaDark,
                    shape: const StadiumBorder(),
                    child: InkWell(
                      key: const ValueKey('mobile-log-expense-btn'),
                      customBorder: const StadiumBorder(),
                      onTap: () => _openLogExpenseModal(activeTrip, uid),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              LucideIcons.plus,
                              size: 16,
                              color: PlanoraColors.ctaDarkInk,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Log Expense',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PlanoraTypography.labelLarge.copyWith(
                                fontSize: 14,
                                color: PlanoraColors.ctaDarkInk,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildPlannedCostsTab(
    BuildContext context, {
    required Trip activeTrip,
    required AsyncValue<List<TripStop>> stopsAsync,
    required Map<String, List<ExpenseItem>> expensesByActivityId,
    required String uid,
    required String settlementCurrency,
    required FxRatesBundle? fxBundle,
  }) {
    if (stopsAsync.isLoading && !stopsAsync.hasValue) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 36),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 12),
              Text(
                'Loading planned places for ${activeTrip.title}...',
                style: PlanoraTypography.bodySmall,
              ),
            ],
          ),
        ),
      );
    }

    if (stopsAsync.hasError) {
      return PlanoraCard(
        backgroundColor: PlanoraColors.dangerSoft,
        borderColor: PlanoraColors.danger,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Unable to load planned places right now. Please try again.',
              style: PlanoraTypography.bodySmall.copyWith(
                color: PlanoraColors.danger,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 10),
            PlanoraButton(
              label: 'Retry',
              icon: LucideIcons.refreshCw,
              variant: PlanoraButtonVariant.secondary,
              compact: true,
              onPressed: () => ref.invalidate(tripStopsProvider(activeTrip.id)),
            ),
          ],
        ),
      );
    }

    final rawStops = stopsAsync.value ?? const <TripStop>[];
    if (rawStops.isEmpty) {
      return PlanoraCard(
        key: const ValueKey('planned-costs-empty-card'),
        padding: const EdgeInsets.symmetric(
          horizontal: PlanoraSpacing.xl,
          vertical: 32,
        ),
        child: Column(
          children: [
            Image.asset(
              PlanoraAssets.emptyTrips,
              width: 112,
              height: 112,
              fit: BoxFit.contain,
            ),
            const SizedBox(height: 12),
            Text(
              'No planned places yet',
              textAlign: TextAlign.center,
              style: PlanoraTypography.headlineMedium.copyWith(fontSize: 18),
            ),
            const SizedBox(height: 6),
            Text(
              'Add stops to your Trip Plan to view reference prices and log expenses in one tap.',
              textAlign: TextAlign.center,
              style: PlanoraTypography.bodySmall,
            ),
            const SizedBox(height: 14),
            PlanoraButton(
              label: 'Open Trip Plan',
              icon: LucideIcons.mapPin,
              variant: PlanoraButtonVariant.secondary,
              compact: true,
              onPressed: () => context.push('/plan/${activeTrip.id}'),
            ),
          ],
        ),
      );
    }

    // Group stops strictly by travel day (1..N first, then Unscheduled 0) and orderRank
    final sortedStops = List<TripStop>.from(rawStops)
      ..sort((a, b) {
        final da = a.dayIndex == 0 ? 999 : a.dayIndex;
        final db = b.dayIndex == 0 ? 999 : b.dayIndex;
        if (da != db) return da.compareTo(db);
        return a.orderRank.compareTo(b.orderRank);
      });

    final groupedByDay = <int, List<TripStop>>{};
    for (final s in sortedStops) {
      groupedByDay.putIfAbsent(s.dayIndex, () => []).add(s);
    }

    return Column(
      key: const ValueKey('expense-planned-costs-pane'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: PlanoraColors.surfaceSecondary,
            borderRadius: PlanoraRadii.mdBorder,
            border: Border.all(color: PlanoraColors.border),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(
                  LucideIcons.info,
                  size: 13.5,
                  color: PlanoraColors.accentInk,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Reference prices from your Trip Plan. Not deducted from Actual Spending, Budget, or Settlement.',
                  style: PlanoraTypography.bodySmall.copyWith(
                    fontSize: 11.5,
                    color: PlanoraColors.inkSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ...groupedByDay.entries.map((entry) {
          final dayIdx = entry.key;
          final stops = entry.value;
          final isExpanded = _isPlannedDayExpanded(activeTrip.id, dayIdx);
          final String dayBadge = dayIdx == 0 ? 'Flexible' : 'Day $dayIdx';
          final String fullDateLabel;
          if (dayIdx == 0) {
            fullDateLabel = 'Unscheduled Places';
          } else if (!activeTrip.isFlexible && activeTrip.startDate != null) {
            final d = activeTrip.startDate!.add(Duration(days: dayIdx - 1));
            fullDateLabel = DateFormat('d MMMM yyyy').format(d);
          } else {
            fullDateLabel = 'Flexible date';
          }
          final countLabel =
              '${stops.length} ${stops.length == 1 ? 'activity' : 'activities'}';

          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Container(
              key: ValueKey('planned-day-section-${activeTrip.id}-$dayIdx'),
              decoration: BoxDecoration(
                color: PlanoraColors.surface,
                borderRadius: PlanoraRadii.cardBorder,
                border: Border.all(
                  color: isExpanded
                      ? PlanoraColors.accentBorder
                      : PlanoraColors.border,
                ),
                boxShadow: PlanoraShadows.card,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Material(
                    color: isExpanded
                        ? PlanoraColors.accentSoft.withValues(alpha: 0.45)
                        : Colors.transparent,
                    borderRadius: isExpanded
                        ? const BorderRadius.vertical(
                            top: Radius.circular(PlanoraRadii.card),
                          )
                        : PlanoraRadii.cardBorder,
                    child: InkWell(
                      key: ValueKey('planned-day-header-$dayIdx'),
                      borderRadius: isExpanded
                          ? const BorderRadius.vertical(
                              top: Radius.circular(PlanoraRadii.card),
                            )
                          : PlanoraRadii.cardBorder,
                      onTap: () => _togglePlannedDay(activeTrip.id, dayIdx),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: PlanoraColors.accentSoft,
                                borderRadius: PlanoraRadii.pillBorder,
                                border: Border.all(
                                  color: PlanoraColors.accentBorder,
                                ),
                              ),
                              child: Text(
                                dayBadge,
                                style: PlanoraTypography.labelLarge.copyWith(
                                  fontSize: 12,
                                  color: PlanoraColors.accentInk,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    fullDateLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: PlanoraTypography.titleSmall,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    countLabel,
                                    style: PlanoraTypography.bodySmall.copyWith(
                                      fontSize: 11.5,
                                      color: PlanoraColors.inkMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              key: ValueKey('planned-day-chevron-$dayIdx'),
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: isExpanded
                                    ? PlanoraColors.surface
                                    : PlanoraColors.surfaceSecondary,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: isExpanded
                                      ? PlanoraColors.accentBorder
                                      : PlanoraColors.border,
                                ),
                              ),
                              child: AnimatedRotation(
                                turns: isExpanded ? 0.5 : 0.0,
                                duration: const Duration(milliseconds: 260),
                                curve: Curves.easeInOutCubic,
                                child: Icon(
                                  LucideIcons.chevronDown,
                                  size: 16,
                                  color: isExpanded
                                      ? PlanoraColors.accentInk
                                      : PlanoraColors.inkSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeInOutCubic,
                    alignment: Alignment.topCenter,
                    child: isExpanded
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Divider(height: 1),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  12,
                                  12,
                                  2,
                                ),
                                child: Column(
                                  children: stops.map((stop) {
                                    final linkedExpenses =
                                        expensesByActivityId[stop.id] ??
                                            const <ExpenseItem>[];
                                    return Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 10,
                                      ),
                                      child: PlanoraCard(
                                        key: ValueKey(
                                          'planned-cost-card-${stop.id}',
                                        ),
                                        backgroundColor: PlanoraColors.canvas,
                                        padding: const EdgeInsets.all(13),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            PlanoraStopThumbnail(
                                              imageUrl: stop.imageUrl,
                                              category: stop.category,
                                              size: 52,
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Wrap(
                                                    spacing: 6,
                                                    runSpacing: 4,
                                                    crossAxisAlignment:
                                                        WrapCrossAlignment
                                                            .center,
                                                    children: [
                                                      Text(
                                                        stop.title,
                                                        style: PlanoraTypography
                                                            .titleSmall,
                                                      ),
                                                      PlanoraStatusTag(
                                                        label: stop.category,
                                                        tone: PlanoraTagTone
                                                            .neutral,
                                                      ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 8),
                                                  PlanoraPricingRow(
                                                    key: ValueKey(
                                                      'planned-cost-row-${stop.id}',
                                                    ),
                                                    pricing: stop.pricing ??
                                                        PlacePricing(
                                                          type: 'UNKNOWN',
                                                          description:
                                                              'Price unavailable',
                                                          checkedAt: activeTrip
                                                              .updatedAt
                                                              .toUtc()
                                                              .toIso8601String(),
                                                          verificationStatus:
                                                              'UNAVAILABLE',
                                                        ),
                                                    category: stop.category,
                                                    compact: true,
                                                    showStatusTag: true,
                                                    linkedExpenseCount:
                                                        linkedExpenses.length,
                                                    onViewExpenses: linkedExpenses
                                                            .isNotEmpty
                                                        ? () =>
                                                            showLinkedPlaceExpensesSheet(
                                                              context,
                                                              trip: activeTrip,
                                                              stop: stop,
                                                              linkedExpenses:
                                                                  linkedExpenses,
                                                              currentUid: uid,
                                                              settlementCurrency:
                                                                  settlementCurrency,
                                                              fxBundle: fxBundle,
                                                              onLogAnother: () =>
                                                                  _openLogExpenseModal(
                                                                activeTrip,
                                                                uid,
                                                                initialLinkedStop:
                                                                    stop,
                                                              ),
                                                              onEditExpense:
                                                                  (item) =>
                                                                      _openLogExpenseModal(
                                                                activeTrip,
                                                                uid,
                                                                existing: item,
                                                              ),
                                                              onDeleteExpense:
                                                                  (item) async {
                                                                await ref
                                                                    .read(
                                                                      expenseRepositoryProvider,
                                                                    )
                                                                    .deleteExpense(
                                                                      activeTrip
                                                                          .id,
                                                                      item,
                                                                    );
                                                                if (context
                                                                    .mounted) {
                                                                  ScaffoldMessenger
                                                                          .of(
                                                                            context,
                                                                          )
                                                                      .showSnackBar(
                                                                    SnackBar(
                                                                      content:
                                                                          Text(
                                                                        'Deleted "${item.title}"',
                                                                      ),
                                                                    ),
                                                                  );
                                                                }
                                                              },
                                                            )
                                                        : null,
                                                    onLogExpense: () =>
                                                        _openLogExpenseModal(
                                                      activeTrip,
                                                      uid,
                                                      initialLinkedStop: stop,
                                                    ),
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
                          )
                        : const SizedBox(width: double.infinity, height: 0),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}

class _ExpenseListTile extends StatelessWidget {
  const _ExpenseListTile({
    required this.item,
    required this.settlementCurrency,
    required this.settledAmountMinor,
    required this.payerName,
    required this.canEdit,
    this.onTap,
    this.onDelete,
  });

  final ExpenseItem item;
  final String settlementCurrency;
  final int settledAmountMinor;
  final String payerName;
  final bool canEdit;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final dateStr = DateFormat('MMM dd · HH:mm').format(item.spentAt);
    final isDifferentCurrency =
        item.currency.toUpperCase() != settlementCurrency.toUpperCase();
    final splitSummary = item.isPersonal
        ? 'Personal'
        : 'Paid by $payerName · ${item.splitMode.label} (${item.participants.length})';

    return PlanoraCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 460;

          final iconBox = Container(
            width: 42,
            height: 42,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: item.isPrivate
                  ? PlanoraColors.surfaceSecondary
                  : PlanoraColors.accentSoft,
              borderRadius: PlanoraRadii.smBorder,
            ),
            child: Image.asset(
              PlanoraAssets.expenseCategoryAsset(item.category),
              fit: BoxFit.contain,
            ),
          );

          final amountColumn = Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                ExpenseMath.formatMinor(settledAmountMinor, settlementCurrency),
                style: PlanoraTypography.monoData.copyWith(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: PlanoraColors.accent,
                ),
              ),
              if (isDifferentCurrency) ...[
                const SizedBox(height: 2),
                Text(
                  ExpenseMath.formatMinor(item.amountMinor, item.currency),
                  style: PlanoraTypography.monoTag.copyWith(
                    fontSize: 11,
                    color: PlanoraColors.inkMuted,
                  ),
                ),
              ],
            ],
          );

          final deleteButton = (canEdit && onDelete != null)
              ? Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: InkWell(
                    borderRadius: PlanoraRadii.tagBorder,
                    onTap: onDelete,
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(
                        LucideIcons.trash2,
                        size: 15,
                        color: PlanoraColors.inkMuted,
                      ),
                    ),
                  ),
                )
              : null;

          if (isWide) {
            return Row(
              children: [
                iconBox,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PlanoraTypography.titleSmall,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            flex: 2,
                            child: Wrap(
                              spacing: 4,
                              runSpacing: 4,
                              children: [
                                PlanoraStatusTag(
                                  label: item.category,
                                  tone: PlanoraTagTone.neutral,
                                ),
                                if (item.isPreTrip)
                                  const PlanoraStatusTag(
                                    label: 'PRE-TRIP',
                                    tone: PlanoraTagTone.ochre,
                                  ),
                                if (item.receiptUrl != null &&
                                    item.receiptUrl!.trim().isNotEmpty)
                                  const Tooltip(
                                    message: 'Receipt attached',
                                    child: Icon(
                                      LucideIcons.paperclip,
                                      size: 13,
                                      color: PlanoraColors.accentInk,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        item.isPersonal
                            ? 'Personal · $dateStr${item.activityName != null && item.activityName != item.title ? ' · ${item.activityName}' : ''}'
                            : '$splitSummary · $dateStr${item.activityName != null && item.activityName != item.title ? ' · ${item.activityName}' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PlanoraTypography.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                amountColumn,
                ?deleteButton,
              ],
            );
          }

          // Compact Mobile layout: multi-line metadata so name, category,
          // payer, split method, participant count, date/time, and both
          // currencies are always 100% visible without ellipsis truncation.
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              iconBox,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          item.title,
                          style: PlanoraTypography.titleSmall,
                        ),
                        PlanoraStatusTag(
                          label: item.category,
                          tone: PlanoraTagTone.neutral,
                        ),
                        if (item.isPreTrip)
                          const PlanoraStatusTag(
                            label: 'PRE-TRIP',
                            tone: PlanoraTagTone.ochre,
                          ),
                        if (item.receiptUrl != null &&
                            item.receiptUrl!.trim().isNotEmpty)
                          const Icon(
                            LucideIcons.paperclip,
                            size: 13,
                            color: PlanoraColors.accentInk,
                          ),
                      ],
                    ),
                    if (item.activityName != null &&
                        item.activityName!.trim().isNotEmpty &&
                        item.activityName!.trim() != item.title.trim()) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Place: ${item.activityName!}',
                        style: PlanoraTypography.bodySmall.copyWith(
                          fontSize: 11.5,
                          color: PlanoraColors.accentInk,
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      splitSummary,
                      style: PlanoraTypography.bodySmall.copyWith(
                        color: PlanoraColors.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      dateStr,
                      style: PlanoraTypography.bodySmall.copyWith(
                        fontSize: 11.5,
                        color: PlanoraColors.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      amountColumn,
                      ?deleteButton,
                    ],
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Vertical Trip Plan Picker sheet/dialog displaying trips newest-first so users
/// never have to scroll endlessly horizontally to switch trips in Expense.
class _TripPickerList extends StatelessWidget {
  const _TripPickerList({
    required this.trips,
    required this.selectedTripId,
    required this.onSelected,
  });

  final List<Trip> trips;
  final String selectedTripId;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Select Trip Plan',
                      style: PlanoraTypography.headlineMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Sorted by most recently created or updated',
                      style: PlanoraTypography.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Close',
                icon: const Icon(LucideIcons.x, size: 18),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Flexible(
          child: ListView.separated(
            shrinkWrap: true,
            padding: const EdgeInsets.all(14),
            itemCount: trips.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, idx) {
              final trip = trips[idx];
              final isSelected = trip.id == selectedTripId;
              final isLatest = idx == 0;
              return InkWell(
                key: ValueKey('trip-picker-item-${trip.id}'),
                borderRadius: PlanoraRadii.mdBorder,
                onTap: () => onSelected(trip.id),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? PlanoraColors.accentSoft
                        : PlanoraColors.canvas,
                    borderRadius: PlanoraRadii.mdBorder,
                    border: Border.all(
                      color: isSelected
                          ? PlanoraColors.accent
                          : PlanoraColors.border,
                      width: isSelected ? 1.4 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      PlanoraTripCoverThumb(
                        trip: trip,
                        size: 38,
                        borderRadius: PlanoraRadii.smBorder,
                        placeholderBackground: isSelected
                            ? PlanoraColors.surface
                            : PlanoraColors.surfaceSecondary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    trip.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: PlanoraTypography.titleSmall,
                                  ),
                                ),
                                if (isLatest) ...[
                                  const SizedBox(width: 6),
                                  const PlanoraStatusTag(
                                    label: 'LATEST',
                                    tone: PlanoraTagTone.sage,
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              () {
                                final rec = trip.ledgerConfig.baseCurrency;
                                final set =
                                    trip.ledgerConfig.settlementCurrency;
                                final cur =
                                    rec.toUpperCase() == set.toUpperCase()
                                        ? set
                                        : '$rec → $set';
                                return '${trip.destination.city} · ${trip.formattedDateRange} · $cur';
                              }(),
                              style: PlanoraTypography.monoTag.copyWith(
                                color: PlanoraColors.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (isSelected)
                        const Icon(
                          LucideIcons.check,
                          size: 18,
                          color: PlanoraColors.accentInk,
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
