import 'package:fl_chart/fl_chart.dart';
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
import '../../../core/widgets/planora_button.dart';
import '../../../core/widgets/planora_card.dart';
import '../../../core/widgets/planora_sliding_tabs.dart';
import '../../../core/widgets/planora_status_tag.dart';
import '../../plan_hub/domain/trip_models.dart';
import '../../plan_hub/presentation/widgets/edit_trip_budget_dialog.dart';
import '../data/fx_invite_repository.dart';
import '../domain/expense_models.dart';
import 'widgets/log_expense_modal.dart';

/// Dedicated Overall Spending Screen (`/expense/:tripId/overview`) inspired by
/// the uploaded analytics design references in Planora's A+B+D Design System:
/// - Segmented scope switcher: "My Spending" vs "Group Spending"
/// - Total Spending + Budget vs. Actual Spending + Personal/Group Budget Breakdown
/// - Spending by Category interactive fl_chart Donut + detailed percentage list
/// - Daily Spending interactive fl_chart Bar chart (tap bar for exact day total)
/// - Top Spending Ranking sorted highest-to-lowest with real trip expenses
class OverallSpendingScreen extends ConsumerStatefulWidget {
  const OverallSpendingScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<OverallSpendingScreen> createState() =>
      _OverallSpendingScreenState();
}

class _OverallSpendingScreenState extends ConsumerState<OverallSpendingScreen> {
  bool _groupScope = false; // false = My Spending, true = Group Recorded
  int? _touchedBarIndex;

  static const Map<String, Color> _categoryPalette = {
    'Food': PlanoraColors.accent,
    'Transport': PlanoraColors.sage,
    'Stay': PlanoraColors.lavender,
    'Shopping': Color(0xFF6B8E9B),
    'Tickets': Color(0xFFC27C5E),
    'Activities': PlanoraColors.ochre,
    'Pre-Trip': Color(0xFF5D7A68),
    'Other': PlanoraColors.inkMuted,
  };

  Future<void> _openEditBudgetDialog(
    Trip trip,
    int totalSpendingMinor, {
    required EditBudgetEntryMode entryMode,
  }) async {
    final updatedMinor = await showEditTripBudgetDialog(
      context,
      trip: trip,
      currentSpentMinor: totalSpendingMinor,
      entryMode: entryMode,
    );
    if (updatedMinor != null && mounted) {
      final currency = trip.ledgerConfig.settlementCurrency;
      final label = entryMode == EditBudgetEntryMode.myBudget
          ? 'My budget'
          : 'Trip budget';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$label updated to ${ExpenseMath.formatSymbolMinor(updatedMinor, currency)}',
          ),
        ),
      );
    }
  }

  /// Opens LogExpenseModal pre-linked to the active Trip Plan.
  Future<void> _openLogExpenseModal(Trip trip, String currentUid) async {
    final bool? saved;
    if (context.isCompact) {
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
            child: LogExpenseModal(trip: trip, currentUid: currentUid),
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
            child: LogExpenseModal(trip: trip, currentUid: currentUid),
          ),
        ),
      );
    }
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Expense saved')),
      );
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

  /// Computes the amount (in unified settlement currency minor units) attributable
  /// to the selected scope.
  int _scopedAmountMinor(
    ExpenseItem item,
    String currentUid,
    String settlementCurrency,
    FxRatesBundle? fxBundle, {
    required bool isSharedScope,
  }) {
    final rate = fxBundle?.strictRateToBase(item.currency);
    if (isSharedScope) {
      // Shared Spending: shared expenses only (Equal + Manual); Personal strictly excluded.
      if (item.isPersonal) return 0;
      return item.settledMinorFor(settlementCurrency, rateToTarget: rate);
    }
    // My Spending: Equal share + Manual share + own Personal expenses.
    return item.incurredMinorForUser(
      currentUid,
      settlementCurrency,
      rateToTarget: rate,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tripAsync = ref.watch(tripDetailProvider(widget.tripId));
    final expensesAsync = ref.watch(tripExpensesProvider(widget.tripId));
    final currentUid = ref.watch(authStateProvider).value?.uid ?? '';

    return Scaffold(
      backgroundColor: PlanoraColors.canvas,
      appBar: AppBar(
        backgroundColor: PlanoraColors.canvas,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(LucideIcons.chevronLeft),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/expense');
            }
          },
        ),
        title: Text(
          'Overall Spending',
          style: PlanoraTypography.headlineMedium,
        ),
      ),
      body: tripAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Unable to load spending overview: $err',
              style: PlanoraTypography.bodySmall
                  .copyWith(color: PlanoraColors.danger),
            ),
          ),
        ),
        data: (trip) {
          if (trip == null) {
            return const Center(child: Text('Trip not found'));
          }

          if (expensesAsync.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: PlanoraCard(
                    key: const ValueKey('overall-expense-error-card'),
                    backgroundColor: PlanoraColors.dangerSoft,
                    borderColor: PlanoraColors.danger,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _friendlyExpenseLoadError(expensesAsync.error),
                          style: PlanoraTypography.bodySmall.copyWith(
                            color: PlanoraColors.danger,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 12),
                        PlanoraButton(
                          key: const ValueKey('overall-expense-retry-btn'),
                          label: 'Retry',
                          icon: LucideIcons.refreshCw,
                          variant: PlanoraButtonVariant.secondary,
                          compact: true,
                          onPressed: () {
                            ref.invalidate(tripExpensesProvider(trip.id));
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }

          final isSoloTrip = trip.isSoloTrip;
          final isSharedScope = !isSoloTrip && _groupScope;
          final allExpenses = expensesAsync.value ?? const <ExpenseItem>[];
          final currency = trip.ledgerConfig.settlementCurrency;
          final fxAsync = ref.watch(fxRatesProvider(currency));
          final fxBundle = fxAsync.value;
          final budgetBreakdown = trip.resolveBudgetBreakdown(
            fxRateToSettlement:
                fxBundle?.strictRateToBase(trip.effectiveBudgetCurrency),
            currentUid: currentUid,
          );
          final budgetFxError = budgetBreakdown.fxConversionMissing &&
              !fxAsync.isLoading;
          final budgetMinor = isSharedScope
              ? budgetBreakdown.groupBudgetMinor
              : budgetBreakdown.personalBudgetMinor;
          final isOwner = trip.isOwner(currentUid);
          final isMember = currentUid.isNotEmpty &&
              (isOwner ||
                  trip.memberIds.contains(currentUid) ||
                  trip.members.containsKey(currentUid));
          // All members (Owner, Editor, Viewer) can edit their own My Budget;
          // ONLY Owner can edit Group Budget in Shared Spending.
          final canEditCurrentBudget = isSharedScope
              ? isOwner
              : (isSoloTrip ? isOwner : isMember);

          // Build scoped records (excluding 0-amount items for this scope)
          final scopedEntries =
              <({ExpenseItem item, int amountMinor})>[];
          int mySharedExpensesMinor = 0;
          int myPersonalExpensesMinor = 0;
          for (final exp in allExpenses) {
            final amt = _scopedAmountMinor(
              exp,
              currentUid,
              currency,
              fxBundle,
              isSharedScope: isSharedScope,
            );
            if (amt > 0) {
              scopedEntries.add((item: exp, amountMinor: amt));
              if (!isSharedScope) {
                if (exp.isPersonal) {
                  myPersonalExpensesMinor += amt;
                } else {
                  mySharedExpensesMinor += amt;
                }
              }
            }
          }

          final totalSpendingMinor = scopedEntries.fold<int>(
            0,
            (s, e) => s + e.amountMinor,
          );
          final remainingMinor = budgetMinor - totalSpendingMinor;
          final budgetRatio = budgetMinor > 0
              ? (totalSpendingMinor / budgetMinor).clamp(0.0, 1.0)
              : (totalSpendingMinor > 0 ? 1.0 : 0.0);

          final dailyBudget = isSharedScope || budgetFxError
              ? null
              : ExpenseMath.computeDailyBudget(
                  personalBudgetMinor: budgetBreakdown.personalBudgetMinor,
                  myRemainingBudgetMinor: remainingMinor,
                  totalTripDays: trip.totalDays,
                  isFlexible: trip.isFlexible,
                  startDate: trip.startDate,
                  endDate: trip.endDate,
                );

          // Spending by Category
          final catTotals = <String, int>{};
          final catCounts = <String, int>{};
          for (final e in scopedEntries) {
            catTotals[e.item.category] =
                (catTotals[e.item.category] ?? 0) + e.amountMinor;
            catCounts[e.item.category] =
                (catCounts[e.item.category] ?? 0) + 1;
          }
          final sortedCategories = catTotals.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));

          // Daily Spending (only dates with recorded spending)
          final dailyMap = <String, int>{};
          for (final e in scopedEntries) {
            final key = DateFormat('yyyy-MM-dd').format(e.item.spentAt);
            dailyMap[key] = (dailyMap[key] ?? 0) + e.amountMinor;
          }
          final sortedDays = dailyMap.entries.toList()
            ..sort((a, b) => a.key.compareTo(b.key));

          // Top Spending Ranking (highest individual expenses first)
          final rankedExpenses = List<({ExpenseItem item, int amountMinor})>.from(
            scopedEntries,
          )..sort((a, b) => b.amountMinor.compareTo(a.amountMinor));

          // Strict apples-to-apples Reference vs. Actual comparison for linked places
          final referenceComparisons = ExpenseMath.computeReferenceVsActual(
            scopedEntries: scopedEntries,
            settlementCurrency: currency,
            isSharedScope: isSharedScope,
            rateForCurrency: (from) => fxBundle?.strictRateToBase(from),
          );

          final budgetAndCategorySection = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Total Spending + Budget vs. Actual + Remaining Budget
              PlanoraCard(
                key: const ValueKey('overall-total-budget-card'),
                backgroundColor: PlanoraColors.accentSoft,
                borderColor: PlanoraColors.accentBorder,
                padding: const EdgeInsets.all(PlanoraSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isSharedScope
                                    ? 'TOTAL SHARED SPENDING'
                                    : 'MY TOTAL SPENDING',
                                style: PlanoraTypography.monoKicker.copyWith(
                                  color: PlanoraColors.accentInk,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                ExpenseMath.formatSymbolMinor(
                                  totalSpendingMinor,
                                  currency,
                                ),
                                style: PlanoraTypography.displayHero.copyWith(
                                  fontSize: 32,
                                  color: PlanoraColors.inkPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${scopedEntries.length} ${scopedEntries.length == 1 ? 'expense' : 'expenses'}',
                                style: PlanoraTypography.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Image.asset(
                          PlanoraAssets.mascotBudget,
                          width: 72,
                          height: 72,
                          fit: BoxFit.contain,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Budget vs. Actual Spending
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'Budget vs. Actual Spending',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PlanoraTypography.labelLarge.copyWith(
                              fontSize: 12.5,
                              color: PlanoraColors.inkSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          budgetMinor == 0 && totalSpendingMinor > 0
                              ? 'No budget set'
                              : '${ExpenseMath.formatBudgetUsagePercent(totalSpendingMinor, budgetMinor)} used',
                          style: PlanoraTypography.monoTag.copyWith(
                            color: remainingMinor >= 0
                                ? PlanoraColors.sageInk
                                : PlanoraColors.danger,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: PlanoraRadii.pillBorder,
                      child: LinearProgressIndicator(
                        value: budgetRatio,
                        minHeight: 7,
                        backgroundColor: PlanoraColors.surfaceSecondary,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          remainingMinor >= 0
                              ? PlanoraColors.accent
                              : PlanoraColors.danger,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (budgetFxError) ...[
                      Container(
                        key: const ValueKey('budget-fx-error-banner'),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: PlanoraColors.dangerSoft,
                          borderRadius: PlanoraRadii.mdBorder,
                          border: Border.all(color: PlanoraColors.danger),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Unable to convert budget from ${trip.effectiveBudgetCurrency} to $currency. Please retry.',
                                style: PlanoraTypography.bodySmall.copyWith(
                                  color: PlanoraColors.danger,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            PlanoraButton(
                              label: 'Retry',
                              variant: PlanoraButtonVariant.secondary,
                              compact: true,
                              onPressed: () {
                                ref.invalidate(fxRatesProvider(currency));
                              },
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _BudgetMetricTile(
                            key: const ValueKey('overall-edit-budget-tile'),
                            label: isSharedScope ? 'GROUP BUDGET' : 'MY BUDGET',
                            value: budgetFxError
                                ? 'Unavailable'
                                : ExpenseMath.formatSymbolMinor(
                                    budgetMinor,
                                    currency,
                                  ),
                            onTap: canEditCurrentBudget
                                ? () => _openEditBudgetDialog(
                                      trip,
                                      totalSpendingMinor,
                                      entryMode: isSharedScope
                                          ? EditBudgetEntryMode.groupBudget
                                          : EditBudgetEntryMode.myBudget,
                                    )
                                : null,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _BudgetMetricTile(
                            key: const ValueKey('overall-remaining-budget-tile'),
                            label: budgetFxError
                                ? (isSharedScope
                                    ? 'BUDGET AFTER SHARED SPENDING'
                                    : 'MY REMAINING BUDGET')
                                : (remainingMinor >= 0
                                    ? (isSharedScope
                                        ? 'BUDGET AFTER SHARED SPENDING'
                                        : 'MY REMAINING BUDGET')
                                    : 'OVER BUDGET'),
                            value: budgetFxError
                                ? 'Unavailable'
                                : ExpenseMath.formatSymbolMinor(
                                    remainingMinor.abs(),
                                    currency,
                                  ),
                            valueColor: budgetFxError
                                ? PlanoraColors.danger
                                : (remainingMinor >= 0
                                    ? PlanoraColors.sageInk
                                    : PlanoraColors.danger),
                          ),
                        ),
                      ],
                    ),
                    if (!isSharedScope && !isSoloTrip) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _BudgetMetricTile(
                              key: const ValueKey('my-shared-expenses-tile'),
                              label: 'SHARED EXPENSES',
                              value: ExpenseMath.formatSymbolMinor(
                                mySharedExpensesMinor,
                                currency,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _BudgetMetricTile(
                              key: const ValueKey('my-personal-expenses-tile'),
                              label: 'PERSONAL EXPENSES',
                              value: ExpenseMath.formatSymbolMinor(
                                myPersonalExpensesMinor,
                                currency,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (isSharedScope) ...[
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(top: 1),
                            child: Icon(
                              LucideIcons.info,
                              size: 13,
                              color: PlanoraColors.inkMuted,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Includes shared expenses only. Personal expenses are private.',
                              key: const ValueKey('group-spending-shared-only-note'),
                              style: PlanoraTypography.bodySmall.copyWith(
                                fontSize: 11.5,
                                color: PlanoraColors.inkSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (dailyBudget != null && dailyBudget.hasDailyBudget) ...[
                const SizedBox(height: 14),
                _DailyBudgetCard(
                  metrics: dailyBudget,
                  currency: currency,
                ),
              ],
              const SizedBox(height: 14),

              // 2. Spending by Category (Donut Chart + Detailed Breakdown List)
              PlanoraCard(
                key: const ValueKey('overall-category-card'),
                padding: const EdgeInsets.all(PlanoraSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Spending by Category',
                      style: PlanoraTypography.headlineMedium.copyWith(
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (sortedCategories.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Center(
                          child: Text(
                            'No spending recorded in this view yet.',
                            style: PlanoraTypography.bodySmall,
                          ),
                        ),
                      )
                    else ...[
                      SizedBox(
                        height: 200,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            PieChart(
                              PieChartData(
                                centerSpaceRadius: 52,
                                sectionsSpace: 3,
                                sections: sortedCategories.map((entry) {
                                  final color = _categoryPalette[entry.key] ??
                                      PlanoraColors.accent;
                                  final pct = totalSpendingMinor > 0
                                      ? (entry.value / totalSpendingMinor) * 100
                                      : 0.0;
                                  return PieChartSectionData(
                                    color: color,
                                    value: entry.value / 100.0,
                                    radius: 34,
                                    showTitle: pct >= 12,
                                    title: '${pct.toStringAsFixed(0)}%',
                                    titleStyle: PlanoraTypography.monoTag
                                        .copyWith(
                                      color: Colors.white,
                                      fontSize: 10,
                                    ),
                                  );
                                }).toList(),
                              ),
                            ),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${sortedCategories.length}',
                                  style: PlanoraTypography.headlineMedium,
                                ),
                                Text(
                                  sortedCategories.length == 1
                                      ? 'CATEGORY'
                                      : 'CATEGORIES',
                                  style: PlanoraTypography.monoTag.copyWith(
                                    fontSize: 9,
                                    color: PlanoraColors.inkMuted,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      ...sortedCategories.map((entry) {
                        final pct = totalSpendingMinor > 0
                            ? (entry.value / totalSpendingMinor) * 100
                            : 0.0;
                        final count = catCounts[entry.key] ?? 0;
                        final color = _categoryPalette[entry.key] ??
                            PlanoraColors.accent;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.14),
                                  borderRadius: PlanoraRadii.smBorder,
                                ),
                                child: Image.asset(
                                  PlanoraAssets.expenseCategoryAsset(entry.key),
                                  fit: BoxFit.contain,
                                ),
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
                                            entry.key,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: PlanoraTypography.titleSmall,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          '${pct.toStringAsFixed(2)}%',
                                          style: PlanoraTypography.bodySmall
                                              .copyWith(
                                            color: PlanoraColors.inkMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    ClipRRect(
                                      borderRadius: PlanoraRadii.pillBorder,
                                      child: LinearProgressIndicator(
                                        value: (pct / 100).clamp(0.0, 1.0),
                                        minHeight: 3,
                                        backgroundColor:
                                            PlanoraColors.surfaceSecondary,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                          color,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    ExpenseMath.formatSymbolMinor(
                                      entry.value,
                                      currency,
                                    ),
                                    style: PlanoraTypography.monoData,
                                  ),
                                  Text(
                                    '$count ${count == 1 ? 'item' : 'items'}',
                                    style: PlanoraTypography.bodySmall.copyWith(
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              ),
            ],
          );

          final dailyAndRankingSection = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 3. Daily Spending Bar Chart (matching reference Image 3)
              PlanoraCard(
                key: const ValueKey('overall-daily-card'),
                padding: const EdgeInsets.all(PlanoraSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            'Daily Spending',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PlanoraTypography.headlineMedium.copyWith(
                              fontSize: 18,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Tap bar for details',
                          style: PlanoraTypography.bodySmall.copyWith(
                            color: PlanoraColors.inkMuted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (sortedDays.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Center(
                          child: Text(
                            'Daily bars appear once expenses are recorded.',
                            style: PlanoraTypography.bodySmall,
                          ),
                        ),
                      )
                    else ...[
                      if (_touchedBarIndex != null &&
                          _touchedBarIndex! >= 0 &&
                          _touchedBarIndex! < sortedDays.length) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: PlanoraColors.accentSoft,
                            borderRadius: PlanoraRadii.smBorder,
                            border: Border.all(
                              color: PlanoraColors.accentBorder,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                DateFormat('d MMMM yyyy').format(
                                  DateTime.parse(
                                    sortedDays[_touchedBarIndex!].key,
                                  ),
                                ),
                                style: PlanoraTypography.labelLarge.copyWith(
                                  color: PlanoraColors.accentInk,
                                ),
                              ),
                              Text(
                                ExpenseMath.formatSymbolMinor(
                                  sortedDays[_touchedBarIndex!].value,
                                  currency,
                                ),
                                style: PlanoraTypography.monoData.copyWith(
                                  color: PlanoraColors.accentInk,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      SizedBox(
                        height: 170,
                        child: BarChart(
                          BarChartData(
                            maxY: (sortedDays
                                        .map((e) => e.value)
                                        .reduce((a, b) => a > b ? a : b) /
                                    100.0) *
                                1.25,
                            gridData: const FlGridData(show: false),
                            borderData: FlBorderData(show: false),
                            barTouchData: BarTouchData(
                              touchTooltipData: BarTouchTooltipData(
                                getTooltipColor: (_) =>
                                    Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? const Color(0xFF243748)
                                        : PlanoraColors.accentSoft,
                                tooltipBorder: BorderSide(
                                  color: Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? PlanoraColors.accentBorder
                                          .withValues(alpha: 0.45)
                                      : PlanoraColors.accentBorder,
                                  width: PlanoraStrokes.hairline,
                                ),
                                tooltipBorderRadius: PlanoraRadii.tagBorder,
                                tooltipPadding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                tooltipMargin: 8,
                                fitInsideHorizontally: true,
                                fitInsideVertically: true,
                                getTooltipItem:
                                    (group, groupIndex, rod, rodIndex) {
                                  final isDark = Theme.of(context).brightness ==
                                      Brightness.dark;
                                  return BarTooltipItem(
                                    rod.toY.toString(),
                                    PlanoraTypography.monoData.copyWith(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: isDark
                                          ? const Color(0xFFF0F7FD)
                                          : PlanoraColors.accentInk,
                                    ),
                                  );
                                },
                              ),
                              touchCallback: (event, response) {
                                final idx =
                                    response?.spot?.touchedBarGroupIndex;
                                if (idx != null && mounted) {
                                  setState(() => _touchedBarIndex = idx);
                                }
                              },
                            ),
                            titlesData: FlTitlesData(
                              topTitles: const AxisTitles(
                                sideTitles: SideTitles(showTitles: false),
                              ),
                              rightTitles: const AxisTitles(
                                sideTitles: SideTitles(showTitles: false),
                              ),
                              leftTitles: const AxisTitles(
                                sideTitles: SideTitles(showTitles: false),
                              ),
                              bottomTitles: AxisTitles(
                                sideTitles: SideTitles(
                                  showTitles: true,
                                  getTitlesWidget: (val, _) {
                                    final idx = val.toInt();
                                    if (idx < 0 || idx >= sortedDays.length) {
                                      return const SizedBox.shrink();
                                    }
                                    final dt =
                                        DateTime.tryParse(sortedDays[idx].key);
                                    final label = dt != null
                                        ? DateFormat('MMM d').format(dt)
                                        : sortedDays[idx].key;
                                    return Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: Text(
                                        label,
                                        style: PlanoraTypography.monoTag
                                            .copyWith(
                                          fontSize: 10,
                                          color: PlanoraColors.inkMuted,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                            barGroups: sortedDays.asMap().entries.map((entry) {
                              final isSelected = _touchedBarIndex == entry.key;
                              return BarChartGroupData(
                                x: entry.key,
                                barRods: [
                                  BarChartRodData(
                                    toY: entry.value.value / 100.0,
                                    color: isSelected
                                        ? PlanoraColors.ctaDark
                                        : PlanoraColors.accent,
                                    width: 22,
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(8),
                                    ),
                                  ),
                                ],
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            LucideIcons.info,
                            size: 13,
                            color: PlanoraColors.inkMuted,
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              'Only dates with recorded spending are shown',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PlanoraTypography.bodySmall.copyWith(
                                fontSize: 11.5,
                                color: PlanoraColors.inkMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 4. Top Spending Ranking (matching reference Image 3)
              PlanoraCard(
                key: const ValueKey('overall-ranking-card'),
                padding: const EdgeInsets.all(PlanoraSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Top Spending',
                      style: PlanoraTypography.headlineMedium.copyWith(
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (rankedExpenses.isEmpty)
                      Text(
                        'Log expenses to see your highest spending items.',
                        style: PlanoraTypography.bodySmall,
                      )
                    else
                      ...rankedExpenses.take(8).toList().asMap().entries.map(
                        (entry) {
                          final rank = entry.key + 1;
                          final exp = entry.value.item;
                          final amt = entry.value.amountMinor;
                          final color = _categoryPalette[exp.category] ??
                              PlanoraColors.accent;
                          final badgeBg = switch (rank) {
                            1 => PlanoraColors.ochreSoft,
                            2 => PlanoraColors.surfaceSecondary,
                            3 => PlanoraColors.accentSoft,
                            _ => PlanoraColors.canvas,
                          };
                          final badgeFg = switch (rank) {
                            1 => PlanoraColors.ochreInk,
                            2 => PlanoraColors.inkSecondary,
                            3 => PlanoraColors.accentInk,
                            _ => PlanoraColors.inkMuted,
                          };

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                final stackAmountBelow =
                                    constraints.maxWidth < 280;
                                final amountWidget = Text(
                                  ExpenseMath.formatSymbolMinor(amt, currency),
                                  textAlign: TextAlign.right,
                                  style: PlanoraTypography.monoData.copyWith(
                                    color: PlanoraColors.accentInk,
                                  ),
                                );
                                return Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      width: 26,
                                      height: 26,
                                      margin: const EdgeInsets.only(top: 2),
                                      decoration: BoxDecoration(
                                        color: badgeBg,
                                        borderRadius: PlanoraRadii.smBorder,
                                        border: Border.all(
                                          color: PlanoraColors.border,
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        '$rank',
                                        style:
                                            PlanoraTypography.monoTag.copyWith(
                                          color: badgeFg,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Container(
                                      width: 38,
                                      height: 38,
                                      padding: const EdgeInsets.all(5),
                                      decoration: BoxDecoration(
                                        color: color.withValues(alpha: 0.14),
                                        borderRadius: PlanoraRadii.smBorder,
                                      ),
                                      child: Image.asset(
                                        PlanoraAssets.expenseCategoryAsset(
                                          exp.category,
                                        ),
                                        fit: BoxFit.contain,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            exp.title,
                                            softWrap: true,
                                            style: PlanoraTypography.titleSmall,
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${exp.category} · ${DateFormat('MMM d').format(exp.spentAt)}',
                                            softWrap: true,
                                            style: PlanoraTypography.bodySmall,
                                          ),
                                          if (stackAmountBelow) ...[
                                            const SizedBox(height: 4),
                                            Align(
                                              alignment: Alignment.centerRight,
                                              child: amountWidget,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    if (!stackAmountBelow) ...[
                                      const SizedBox(width: 10),
                                      Padding(
                                        padding: const EdgeInsets.only(top: 1),
                                        child: amountWidget,
                                      ),
                                    ],
                                  ],
                                );
                              },
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
              if (referenceComparisons.isNotEmpty) ...[
                const SizedBox(height: 14),
                _ReferenceVsActualCard(
                  comparisons: referenceComparisons,
                  currency: currency,
                ),
              ],
            ],
          );

          final isGroupEmpty = isSharedScope && scopedEntries.isEmpty;

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 36),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1040),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Segmented Sliding Scope Switcher: My Spending | Shared Spending (Group Trips only)
                    if (!isSoloTrip) ...[
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: PlanoraSlidingTabs(
                            key: const ValueKey('overall-scope-sliding-tabs'),
                            indicatorKey: const ValueKey(
                              'overall-scope-sliding-indicator',
                            ),
                            trackColor: PlanoraColors.surfaceSecondary,
                            trackBorderColor: PlanoraColors.border,
                            trackPadding: const EdgeInsets.all(4),
                            indicatorColor: PlanoraColors.surface,
                            indicatorBoxShadow: PlanoraShadows.card,
                            activeTextColor: PlanoraColors.inkPrimary,
                            inactiveTextColor: PlanoraColors.inkMuted,
                            tabPadding: const EdgeInsets.symmetric(
                              vertical: 10,
                              horizontal: 8,
                            ),
                            textStyle: PlanoraTypography.labelLarge
                                .copyWith(fontSize: 13),
                            items: const [
                              PlanoraSlidingTabItem(
                                key: ValueKey('scope-my-spending'),
                                label: 'My Spending',
                              ),
                              PlanoraSlidingTabItem(
                                key: ValueKey('scope-group-recorded'),
                                label: 'Shared Spending',
                              ),
                            ],
                            selectedIndex: isSharedScope ? 1 : 0,
                            onSelected: (index) => setState(() {
                              _groupScope = index == 1;
                              _touchedBarIndex = null;
                            }),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],

                    if (isGroupEmpty)
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 520),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: PlanoraSpacing.xl,
                              vertical: 40,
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
                                    border: Border.all(
                                      color: PlanoraColors.accentBorder,
                                    ),
                                  ),
                                  child: const Icon(
                                    LucideIcons.receiptText,
                                    size: 28,
                                    color: PlanoraColors.accentInk,
                                  ),
                                ),
                                const SizedBox(height: 18),
                                Text(
                                  "No expenses. Let's record your first one!",
                                  textAlign: TextAlign.center,
                                  style: PlanoraTypography.headlineMedium,
                                ),
                                const SizedBox(height: 20),
                                PlanoraButton(
                                  key: const ValueKey(
                                    'overall-log-expense-btn',
                                  ),
                                  label: 'Log an Expense',
                                  icon: LucideIcons.plus,
                                  variant: PlanoraButtonVariant.primary,
                                  onPressed: () =>
                                      _openLogExpenseModal(trip, currentUid),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    else ...[
                      if (!context.isCompact)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 6, child: budgetAndCategorySection),
                            const SizedBox(width: 16),
                            Expanded(flex: 5, child: dailyAndRankingSection),
                          ],
                        )
                      else ...[
                        budgetAndCategorySection,
                        const SizedBox(height: 14),
                        dailyAndRankingSection,
                      ],
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _BudgetMetricTile extends StatelessWidget {
  const _BudgetMetricTile({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.onTap,
    this.allowWrap = true,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final VoidCallback? onTap;
  final bool allowWrap;

  @override
  Widget build(BuildContext context) {
    final content = LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 165;
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: PlanoraColors.surfaceSecondary,
            borderRadius: PlanoraRadii.mdBorder,
            border: Border.all(color: PlanoraColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 2,
                      softWrap: true,
                      style: PlanoraTypography.monoTag.copyWith(
                        fontSize: 9.5,
                        color: PlanoraColors.inkMuted,
                      ),
                    ),
                  ),
                  if (onTap != null) ...[
                    const SizedBox(width: 4),
                    const Icon(
                      LucideIcons.pencil,
                      size: 12,
                      color: PlanoraColors.accentInk,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 4),
              Text(
                value,
                maxLines: allowWrap ? null : 1,
                softWrap: allowWrap,
                overflow:
                    allowWrap ? TextOverflow.visible : TextOverflow.ellipsis,
                style: PlanoraTypography.headlineMedium.copyWith(
                  fontSize: isNarrow ? 15 : 16,
                  height: 1.25,
                  color: valueColor ?? PlanoraColors.inkPrimary,
                ),
              ),
            ],
          ),
        );
      },
    );
    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: PlanoraRadii.mdBorder,
        onTap: onTap,
        child: content,
      ),
    );
  }
}

class _DailyBudgetCard extends StatelessWidget {
  const _DailyBudgetCard({
    required this.metrics,
    required this.currency,
  });

  final DailyBudgetMetrics metrics;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final originalTile = _BudgetMetricTile(
      key: const ValueKey('daily-budget-original-tile'),
      label: 'ORIGINAL DAILY BUDGET',
      value:
          '${ExpenseMath.formatSymbolMinor(metrics.originalDailyBudgetMinor, currency)} / day',
      allowWrap: true,
    );
    final remainingTile = metrics.showRemainingPerDay
        ? _BudgetMetricTile(
            key: const ValueKey('daily-budget-remaining-tile'),
            label: metrics.isOverBudget
                ? 'OVER BUDGET'
                : 'REMAINING BUDGET / DAY',
            value: metrics.isOverBudget
                ? ExpenseMath.formatSymbolMinor(
                    metrics.overBudgetMinor,
                    currency,
                  )
                : '${ExpenseMath.formatSymbolMinor(metrics.remainingPerDayMinor ?? 0, currency)} / day',
            valueColor: metrics.isOverBudget
                ? PlanoraColors.danger
                : PlanoraColors.sageInk,
            allowWrap: true,
          )
        : null;

    return PlanoraCard(
      key: const ValueKey('overall-daily-budget-card'),
      padding: const EdgeInsets.all(PlanoraSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                LucideIcons.calendarClock,
                size: 16,
                color: PlanoraColors.accentInk,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'DAILY BUDGET',
                  style: PlanoraTypography.monoKicker.copyWith(
                    color: PlanoraColors.accentInk,
                  ),
                ),
              ),
              Text(
                '${metrics.totalTripDays} ${metrics.totalTripDays == 1 ? 'day' : 'days'}',
                style: PlanoraTypography.monoTag.copyWith(
                  color: PlanoraColors.inkMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              // Stack vertically on compact mobile widths so amounts + currency + "/ day"
              // always fit completely without ellipsis truncation; keep side-by-side on Web.
              final stackVertically =
                  remainingTile != null && constraints.maxWidth < 360;
              if (stackVertically) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    originalTile,
                    const SizedBox(height: 10),
                    remainingTile,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: originalTile),
                  if (remainingTile != null) ...[
                    const SizedBox(width: 10),
                    Expanded(child: remainingTile),
                  ],
                ],
              );
            },
          ),
          if (metrics.isOverBudget) ...[
            const SizedBox(height: 10),
            Container(
              key: const ValueKey('daily-budget-over-warning'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: PlanoraColors.dangerSoft,
                borderRadius: PlanoraRadii.smBorder,
                border: Border.all(
                  color: PlanoraColors.danger.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    LucideIcons.triangleAlert,
                    size: 14,
                    color: PlanoraColors.danger,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'You have exceeded your personal budget by ${ExpenseMath.formatSymbolMinor(metrics.overBudgetMinor, currency)}.',
                      style: PlanoraTypography.bodySmall.copyWith(
                        fontSize: 11.5,
                        color: PlanoraColors.danger,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (metrics.showRemainingPerDay &&
              metrics.remainingTripDays != null) ...[
            const SizedBox(height: 8),
            Text(
              'Based on ${metrics.remainingTripDays} remaining ${metrics.remainingTripDays == 1 ? 'day' : 'days'} in your trip.',
              style: PlanoraTypography.bodySmall.copyWith(
                fontSize: 11.5,
                color: PlanoraColors.inkMuted,
              ),
            ),
          ] else if (metrics.isFlexible) ...[
            const SizedBox(height: 8),
            Text(
              'Flexible dates · Remaining budget per day will appear once trip dates are set.',
              style: PlanoraTypography.bodySmall.copyWith(
                fontSize: 11.5,
                color: PlanoraColors.inkMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Concise Reference vs. Actual comparison card on Overall Spending Screen.
/// Compares only linked place expenses that match category, unit, and currency.
/// Uses green for within/below reference, orange for above reference, and
/// neutral blue for date-dependent / "From" starting prices.
class _ReferenceVsActualCard extends StatelessWidget {
  const _ReferenceVsActualCard({
    required this.comparisons,
    required this.currency,
  });

  final List<ReferenceActualComparison> comparisons;
  final String currency;

  @override
  Widget build(BuildContext context) {
    return PlanoraCard(
      key: const ValueKey('overall-reference-actual-card'),
      padding: const EdgeInsets.all(PlanoraSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                LucideIcons.scale,
                size: 16,
                color: PlanoraColors.accentInk,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Reference vs. Actual',
                  style: PlanoraTypography.headlineMedium.copyWith(
                    fontSize: 18,
                  ),
                ),
              ),
              PlanoraStatusTag(
                label: '${comparisons.length} LINKED',
                tone: PlanoraTagTone.neutral,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Matched by place, category, and currency. Unlinked expenses stay in Actual Spending only.',
            style: PlanoraTypography.bodySmall.copyWith(
              fontSize: 11.5,
              color: PlanoraColors.inkMuted,
            ),
          ),
          const SizedBox(height: 12),
          ...comparisons.map((cmp) {
            final Color pillBg;
            final Color pillBorder;
            final Color pillText;
            switch (cmp.status) {
              case ReferenceActualStatus.withinOrBelow:
                pillBg = PlanoraColors.sageSoft;
                pillBorder = const Color(0xFFBFE3CA);
                pillText = PlanoraColors.sageInk;
              case ReferenceActualStatus.aboveReference:
                pillBg = PlanoraColors.ochreSoft;
                pillBorder = PlanoraColors.ochre.withValues(alpha: 0.45);
                pillText = PlanoraColors.ochreInk;
              case ReferenceActualStatus.dateDependent:
              case ReferenceActualStatus.fromPrice:
                pillBg = PlanoraColors.accentSoft;
                pillBorder = PlanoraColors.accentBorder;
                pillText = PlanoraColors.accentInk;
            }

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Container(
                key: ValueKey('ref-actual-row-${cmp.expense.id}'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: PlanoraColors.surfaceSecondary,
                  borderRadius: PlanoraRadii.mdBorder,
                  border: Border.all(color: PlanoraColors.border),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final stackAmountBelow = constraints.maxWidth < 260;
                    final actualColumn = Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          ExpenseMath.formatSymbolMinor(
                            cmp.actualMinor,
                            currency,
                          ),
                          textAlign: TextAlign.right,
                          style: PlanoraTypography.monoData.copyWith(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: PlanoraColors.inkPrimary,
                          ),
                        ),
                        Text(
                          'Actual',
                          style: PlanoraTypography.monoTag.copyWith(
                            fontSize: 10,
                            color: PlanoraColors.inkMuted,
                          ),
                        ),
                      ],
                    );

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    cmp.placeName,
                                    softWrap: true,
                                    style: PlanoraTypography.titleSmall,
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${cmp.expense.category} · ${DateFormat('MMM d').format(cmp.expense.spentAt)} · Ref: ${cmp.referenceLabel}',
                                    softWrap: true,
                                    style: PlanoraTypography.bodySmall.copyWith(
                                      fontSize: 11.5,
                                      color: PlanoraColors.inkSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (!stackAmountBelow) ...[
                              const SizedBox(width: 10),
                              actualColumn,
                            ],
                          ],
                        ),
                        if (stackAmountBelow) ...[
                          const SizedBox(height: 6),
                          Align(
                            alignment: Alignment.centerRight,
                            child: actualColumn,
                          ),
                        ],
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: pillBg,
                            borderRadius: PlanoraRadii.tagBorder,
                            border: Border.all(color: pillBorder),
                          ),
                          child: Text(
                            cmp.statusLabel,
                            softWrap: true,
                            style: PlanoraTypography.monoTag.copyWith(
                              fontSize: 10.5,
                              color: pillText,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}
