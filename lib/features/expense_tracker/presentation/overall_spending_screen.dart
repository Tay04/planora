import 'package:fl_chart/fl_chart.dart';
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
import '../../../core/widgets/planora_button.dart';
import '../../../core/widgets/planora_card.dart';
import '../../../core/widgets/planora_status_tag.dart';
import '../../plan_hub/domain/trip_models.dart';
import '../../plan_hub/presentation/widgets/edit_trip_budget_dialog.dart';
import '../domain/expense_models.dart';
import 'widgets/log_expense_modal.dart';

/// Dedicated Overall Spending Screen (`/expense/:tripId/overview`) inspired by
/// the uploaded analytics design references in Planora's A+B+D Design System:
/// - Segmented scope switcher: "My Spending" vs "Group Recorded"
/// - Total Spending + Budget vs. Actual Spending + Remaining Budget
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

  Future<void> _openEditBudgetDialog(Trip trip, int totalSpendingMinor) async {
    final updatedMinor = await showEditTripBudgetDialog(
      context,
      trip: trip,
      currentSpentMinor: totalSpendingMinor,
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

  /// Computes the amount (in base minor units) attributable to the selected scope.
  int _scopedAmountMinor(ExpenseItem item, String currentUid) {
    if (_groupScope) {
      // Group Recorded: shared expenses with trip companions (non-private & group/split)
      if (item.isPrivate || item.splitMode == ExpenseSplitMode.personal) {
        return 0;
      }
      return item.baseAmountMinor;
    }
    if (item.isPrivate) {
      return item.createdBy == currentUid ? item.baseAmountMinor : 0;
    }
    return item.shares[currentUid] ?? 0;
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
        actions: [
          if (tripAsync.value != null)
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: Center(
                child: PlanoraStatusTag(
                  label: tripAsync.value!.ledgerConfig.baseCurrency,
                  tone: PlanoraTagTone.neutral,
                ),
              ),
            ),
        ],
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

          final allExpenses = expensesAsync.value ?? const <ExpenseItem>[];
          final currency = trip.ledgerConfig.baseCurrency;
          final budgetMinor = trip.ledgerConfig.budgetMinor;

          // Build scoped records (excluding 0-amount items for this scope)
          final scopedEntries =
              <({ExpenseItem item, int amountMinor})>[];
          for (final exp in allExpenses) {
            final amt = _scopedAmountMinor(exp, currentUid);
            if (amt > 0) {
              scopedEntries.add((item: exp, amountMinor: amt));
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

          final budgetAndCategorySection = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Total Spending + Budget vs. Actual + Remaining Budget
              PlanoraCard(
                key: const ValueKey('overall-total-budget-card'),
                padding: const EdgeInsets.all(PlanoraSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'TOTAL SPENDING',
                          style: PlanoraTypography.monoKicker,
                        ),
                        Text(
                          '${scopedEntries.length} ${scopedEntries.length == 1 ? 'expense' : 'expenses'}',
                          style: PlanoraTypography.bodySmall,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      ExpenseMath.formatSymbolMinor(
                        totalSpendingMinor,
                        currency,
                      ),
                      style: PlanoraTypography.displayHero.copyWith(
                        fontSize: 34,
                        color: PlanoraColors.accentInk,
                      ),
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
                              : '${(budgetRatio * 100).round()}% used',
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
                    Row(
                      children: [
                        Expanded(
                          child: _BudgetMetricTile(
                            key: const ValueKey('overall-edit-budget-tile'),
                            label: 'TRIP BUDGET',
                            value: ExpenseMath.formatSymbolMinor(
                              budgetMinor,
                              currency,
                            ),
                            onTap: () =>
                                _openEditBudgetDialog(trip, totalSpendingMinor),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _BudgetMetricTile(
                            label: remainingMinor >= 0
                                ? 'REMAINING BUDGET'
                                : 'OVER BUDGET',
                            value: ExpenseMath.formatSymbolMinor(
                              remainingMinor.abs(),
                              currency,
                            ),
                            valueColor: remainingMinor >= 0
                                ? PlanoraColors.sageInk
                                : PlanoraColors.danger,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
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
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.14),
                                  borderRadius: PlanoraRadii.smBorder,
                                ),
                                child: Icon(
                                  expenseCategoryIcon(entry.key),
                                  size: 17,
                                  color: color,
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
                            child: Row(
                              children: [
                                Container(
                                  width: 26,
                                  height: 26,
                                  decoration: BoxDecoration(
                                    color: badgeBg,
                                    borderRadius: PlanoraRadii.smBorder,
                                    border:
                                        Border.all(color: PlanoraColors.border),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    '$rank',
                                    style: PlanoraTypography.monoTag.copyWith(
                                      color: badgeFg,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: color.withValues(alpha: 0.14),
                                    borderRadius: PlanoraRadii.smBorder,
                                  ),
                                  child: Icon(
                                    expenseCategoryIcon(exp.category),
                                    size: 16,
                                    color: color,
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
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PlanoraTypography.titleSmall,
                                      ),
                                      Text(
                                        '${exp.category} · ${DateFormat('MMM d').format(exp.spentAt)}',
                                        style: PlanoraTypography.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  ExpenseMath.formatSymbolMinor(amt, currency),
                                  style: PlanoraTypography.monoData.copyWith(
                                    color: PlanoraColors.accentInk,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ],
          );

          final settlement = ExpenseMath.computeMinimumCashFlow(allExpenses);
          final isGroupEmpty = _groupScope && scopedEntries.isEmpty;

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 36),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1040),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Segmented Scope Switcher: My Spending | Group Recorded
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: PlanoraColors.surfaceSecondary,
                            borderRadius: PlanoraRadii.pillBorder,
                            border: Border.all(color: PlanoraColors.border),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: _ScopeTab(
                                  key: const ValueKey('scope-my-spending'),
                                  label: 'My Spending',
                                  selected: !_groupScope,
                                  onTap: () => setState(() {
                                    _groupScope = false;
                                    _touchedBarIndex = null;
                                  }),
                                ),
                              ),
                              Expanded(
                                child: _ScopeTab(
                                  key: const ValueKey('scope-group-recorded'),
                                  label: 'Group Recorded',
                                  selected: _groupScope,
                                  onTap: () => setState(() {
                                    _groupScope = true;
                                    _touchedBarIndex = null;
                                  }),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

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
                      if (_groupScope) ...[
                        const SizedBox(height: 14),
                        _OverallSettlementCard(
                          trip: trip,
                          settlement: settlement,
                          currency: currency,
                        ),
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

class _ScopeTab extends StatelessWidget {
  const _ScopeTab({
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
      borderRadius: PlanoraRadii.pillBorder,
      onTap: onTap,
      child: AnimatedContainer(
        duration: PlanoraDurations.fast,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected ? PlanoraColors.surface : Colors.transparent,
          borderRadius: PlanoraRadii.pillBorder,
          boxShadow: selected ? PlanoraShadows.card : null,
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: PlanoraTypography.labelLarge.copyWith(
            fontSize: 13,
            color:
                selected ? PlanoraColors.inkPrimary : PlanoraColors.inkMuted,
          ),
        ),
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
  });

  final String label;
  final String value;
  final Color? valueColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final content = Container(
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
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PlanoraTypography.headlineMedium.copyWith(
              fontSize: 16,
              color: valueColor ?? PlanoraColors.inkPrimary,
            ),
          ),
        ],
      ),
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

class _OverallSettlementCard extends StatelessWidget {
  const _OverallSettlementCard({
    required this.trip,
    required this.settlement,
    required this.currency,
  });

  final Trip trip;
  final GroupSettlementSummary settlement;
  final String currency;

  String _name(String uid) => trip.members[uid]?.name ?? 'Traveler';

  @override
  Widget build(BuildContext context) {
    return PlanoraCard(
      key: const ValueKey('overall-settlement-card'),
      padding: const EdgeInsets.all(PlanoraSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                LucideIcons.scale,
                size: 16,
                color: PlanoraColors.sageInk,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'GROUP SETTLEMENT',
                  style: PlanoraTypography.monoKicker.copyWith(
                    color: PlanoraColors.sageInk,
                  ),
                ),
              ),
              PlanoraStatusTag(
                label: '${settlement.transfers.length} TRANSFERS',
                tone: PlanoraTagTone.sage,
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (settlement.transfers.isEmpty)
            Text(
              'Everyone is completely settled up!',
              style: PlanoraTypography.bodySmall,
            )
          else
            ...settlement.transfers.map((t) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: PlanoraColors.sageSoft,
                    borderRadius: PlanoraRadii.mdBorder,
                    border: Border.all(
                      color: PlanoraColors.sage.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_name(t.fromUid)} pays ${_name(t.toUid)}',
                          style: PlanoraTypography.titleSmall,
                        ),
                      ),
                      Text(
                        ExpenseMath.formatSymbolMinor(t.amountMinor, currency),
                        style: PlanoraTypography.monoData.copyWith(
                          color: PlanoraColors.sageInk,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
