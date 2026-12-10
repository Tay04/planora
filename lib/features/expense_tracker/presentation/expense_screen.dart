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
import '../../ask_ai/presentation/widgets/phase4_ai_modals.dart';
import '../../plan_hub/domain/trip_models.dart';
import '../domain/expense_models.dart';
import 'widgets/log_expense_modal.dart';

/// Phase 3 Expense Screen (`/expense`):
/// - Adaptive 2-pane dashboard on Tablet & Desktop Flutter Web (Transactions left,
///   Spending Overview + fl_chart Donut/Bar + Minimum-Cash-Flow Settlement right).
/// - Centered 460px dialog for `+ Log Expense` on Web/Tablet; bottom sheet on Mobile.
/// - Strict integer minor-unit math and private vs. group expense visibility isolation.
class ExpenseScreen extends ConsumerStatefulWidget {
  const ExpenseScreen({super.key});

  @override
  ConsumerState<ExpenseScreen> createState() => _ExpenseScreenState();
}

class _ExpenseScreenState extends ConsumerState<ExpenseScreen> {
  String? _selectedTripId;
  String _categoryFilter = 'All';
  String _visibilityFilter = 'All'; // 'All' | 'Group' | 'Private'
  bool _showFilters = false;
  bool _isTripSelectorOpen = false;

  Future<void> _openLogExpenseModal(
    Trip trip,
    String uid, {
    ExpenseItem? existing,
    String? initialTitle,
    String? initialAmountInput,
    String? initialCurrency,
    String? initialCategory,
    String? initialReceiptUrl,
  }) async {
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
            child: LogExpenseModal(
              trip: trip,
              currentUid: uid,
              existing: existing,
              initialTitle: initialTitle,
              initialAmountInput: initialAmountInput,
              initialCurrency: initialCurrency,
              initialCategory: initialCategory,
              initialReceiptUrl: initialReceiptUrl,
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
              currentUid: uid,
              existing: existing,
              initialTitle: initialTitle,
              initialAmountInput: initialAmountInput,
              initialCurrency: initialCurrency,
              initialCategory: initialCategory,
              initialReceiptUrl: initialReceiptUrl,
            ),
          ),
        ),
      );
    }

    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            existing == null ? 'Expense saved' : 'Expense updated',
          ),
        ),
      );
    }
  }

  /// Functional AI Quick Log dialog supporting both natural-language text entry
  /// AND Phase 4 Gemini Vision Receipt OCR scanning (+ Cloudinary signed upload).
  Future<void> _openAiQuickLogDialog(Trip trip, String uid) async {
    final ctrl = TextEditingController();
    final parsed = await showDialog<({String title, String amount, String currency, String category, String? receiptUrl, bool openScanner})>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: PlanoraColors.surface,
          shape: const RoundedRectangleBorder(
            borderRadius: PlanoraRadii.cardBorder,
            side: BorderSide(color: PlanoraColors.border),
          ),
          title: Row(
            children: [
              const Icon(
                LucideIcons.sparkles,
                size: 18,
                color: PlanoraColors.accentInk,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'AI Quick Log',
                  style: PlanoraTypography.headlineMedium,
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 390,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Scan a receipt photo with Planora Vision or type your spending naturally.',
                  style: PlanoraTypography.bodySmall,
                ),
                const SizedBox(height: 12),
                PlanoraButton(
                  key: const ValueKey('ai-quick-log-scan-receipt-btn'),
                  label: 'Scan Receipt Photo (OCR)',
                  icon: LucideIcons.scanLine,
                  variant: PlanoraButtonVariant.softAccent,
                  fullWidth: true,
                  compact: true,
                  onPressed: () {
                    Navigator.of(ctx).pop((
                      title: '',
                      amount: '0',
                      currency: trip.ledgerConfig.baseCurrency,
                      category: 'Other',
                      receiptUrl: null,
                      openScanner: true,
                    ));
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('ai-quick-log-input'),
                  controller: ctrl,
                  decoration: const InputDecoration(
                    hintText: 'e.g., Ramen dinner 3200 JPY or Grab 18.50',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            PlanoraButton(
              label: 'Cancel',
              variant: PlanoraButtonVariant.ghost,
              compact: true,
              onPressed: () => Navigator.of(ctx).pop(),
            ),
            PlanoraButton(
              label: 'Parse & Review',
              icon: LucideIcons.sparkles,
              variant: PlanoraButtonVariant.accent,
              compact: true,
              onPressed: () {
                final text = ctrl.text.trim();
                if (text.isEmpty) return;
                final p = _parseNaturalExpense(text, trip.ledgerConfig.baseCurrency);
                Navigator.of(ctx).pop((
                  title: p.title,
                  amount: p.amount,
                  currency: p.currency,
                  category: p.category,
                  receiptUrl: null,
                  openScanner: false,
                ));
              },
            ),
          ],
        );
      },
    );
    ctrl.dispose();

    if (parsed == null || !mounted) return;

    if (parsed.openScanner) {
      final scanned = await showReceiptScannerDialog(
        context,
        defaultCurrency: trip.ledgerConfig.baseCurrency,
      );
      if (scanned != null && mounted) {
        await _openLogExpenseModal(
          trip,
          uid,
          initialTitle: scanned.merchant,
          initialAmountInput: scanned.formattedMajorInput,
          initialCurrency: scanned.currency,
          initialCategory: scanned.category,
          initialReceiptUrl: scanned.receiptUrl,
        );
      }
      return;
    }

    await _openLogExpenseModal(
      trip,
      uid,
      initialTitle: parsed.title,
      initialAmountInput: parsed.amount,
      initialCurrency: parsed.currency,
      initialCategory: parsed.category,
      initialReceiptUrl: parsed.receiptUrl,
    );
  }

  ({String title, String amount, String currency, String category})
      _parseNaturalExpense(String raw, String defaultCurrency) {
    final upper = raw.toUpperCase();
    var currency = defaultCurrency;
    for (final code in kExpenseCurrencies) {
      if (RegExp('\\b$code\\b').hasMatch(upper)) {
        currency = code;
        break;
      }
    }
    if (RegExp(r'\bRM\s*\d').hasMatch(upper)) currency = 'MYR';
    if (raw.contains('¥')) currency = defaultCurrency == 'CNY' ? 'CNY' : 'JPY';
    if (raw.contains('€')) currency = 'EUR';
    if (raw.contains('£')) currency = 'GBP';

    final numMatch = RegExp(r'(\d+(?:,\d{3})*(?:\.\d{1,2})?)').firstMatch(raw);
    final amount =
        numMatch != null ? numMatch.group(1)!.replaceAll(',', '') : '0';

    final lower = raw.toLowerCase();
    String category = 'Other';
    if (RegExp(r'food|dinner|lunch|breakfast|ramen|coffee|cafe|meal|restaurant|hawker|sushi')
        .hasMatch(lower)) {
      category = 'Food';
    } else if (RegExp(r'grab|taxi|uber|train|mrt|bus|subway|flight|metro|transport')
        .hasMatch(lower)) {
      category = 'Transport';
    } else if (RegExp(r'hotel|airbnb|hostel|stay|resort|room').hasMatch(lower)) {
      category = 'Stay';
    } else if (RegExp(r'shop|souvenir|mall|uniqlo|clothes|gift').hasMatch(lower)) {
      category = 'Shopping';
    } else if (RegExp(r'ticket|museum|entry|pass|admission|disney|universal')
        .hasMatch(lower)) {
      category = 'Tickets';
    } else if (RegExp(r'tour|spa|cruise|activity|concert|bar').hasMatch(lower)) {
      category = 'Activities';
    } else if (RegExp(r'visa|insurance|sim|esim|luggage|pre-trip')
        .hasMatch(lower)) {
      category = 'Pre-Trip';
    }

    var cleanTitle = raw
        .replaceAll(RegExp(r'\b(' + kExpenseCurrencies.join('|') + r')\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'\bRM\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'[¥€£$]'), '')
        .replaceAll(RegExp(r'\d+(?:,\d{3})*(?:\.\d{1,2})?'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleanTitle.isEmpty) cleanTitle = category;

    return (
      title: cleanTitle,
      amount: amount,
      currency: currency,
      category: category,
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
      setState(() {
        _selectedTripId = chosenId;
        // Reset per-trip filters so previous trip filters never hide the new trip's data.
        _categoryFilter = 'All';
        _visibilityFilter = 'All';
        _showFilters = false;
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
                  label: 'AI Log',
                  icon: LucideIcons.sparkles,
                  variant: PlanoraButtonVariant.softAccent,
                  compact: true,
                  onPressed: () => _openAiQuickLogDialog(activeTrip, uid),
                ),
                const SizedBox(width: 8),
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
    final tripsAsync = ref.watch(tripsStreamProvider);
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
                                LucideIcons.wallet,
                                size: 28,
                                color: PlanoraColors.accentInk,
                              ),
                            ),
                            const SizedBox(height: 20),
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
                              icon: LucideIcons.mapPinPlus,
                              variant: PlanoraButtonVariant.primary,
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

        // Always prioritize newest created/updated trip first
        final orderedTrips = List<Trip>.from(trips)
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

        final activeTrip = orderedTrips.firstWhere(
          (t) => t.id == _selectedTripId,
          orElse: () => orderedTrips.first,
        );

        final uid = user?.uid ?? '';
        final expensesAsync = ref.watch(tripExpensesProvider(activeTrip.id));
        final isInitialTripLoading =
            expensesAsync.isLoading && !expensesAsync.hasValue;
        final allExpenses =
            isInitialTripLoading ? const <ExpenseItem>[] : (expensesAsync.value ?? const <ExpenseItem>[]);
        final baseCurrency = activeTrip.ledgerConfig.baseCurrency;

        final filtered = allExpenses.where((e) {
          if (_categoryFilter != 'All' && e.category != _categoryFilter) {
            return false;
          }
          if (_visibilityFilter == 'Group' && e.isPrivate) return false;
          if (_visibilityFilter == 'Private' && !e.isPrivate) return false;
          return true;
        }).toList();

        final mySpendingMinor = allExpenses.fold<int>(0, (sum, e) {
          if (e.isPrivate) {
            return sum + (e.createdBy == uid ? e.baseAmountMinor : 0);
          }
          return sum + (e.shares[uid] ?? 0);
        });

        final hasActiveFilter =
            _categoryFilter != 'All' || _visibilityFilter != 'All';

        final transactionsPane = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Clickable "My Spending" card -> navigates to Overall Spending Screen
            InkWell(
              key: const ValueKey('my-spending-card'),
              borderRadius: PlanoraRadii.cardBorder,
              onTap: () => context.push('/expense/${activeTrip.id}/overview'),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 16,
                ),
                decoration: BoxDecoration(
                  color: PlanoraColors.surface,
                  borderRadius: PlanoraRadii.cardBorder,
                  border: Border.all(color: PlanoraColors.accentBorder),
                  boxShadow: PlanoraShadows.card,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'My Spending',
                            style: PlanoraTypography.labelLarge.copyWith(
                              fontSize: 13,
                              color: PlanoraColors.inkSecondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          if (isInitialTripLoading)
                            Row(
                              key: ValueKey('my-spending-loading-${activeTrip.id}'),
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
                                  style: PlanoraTypography.titleMedium.copyWith(
                                    color: PlanoraColors.inkMuted,
                                  ),
                                ),
                              ],
                            )
                          else
                            Text(
                              ExpenseMath.formatSymbolMinor(
                                mySpendingMinor,
                                baseCurrency,
                              ),
                              style: PlanoraTypography.displayHero.copyWith(
                                fontSize: 30,
                                color: PlanoraColors.accentInk,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          'Overview',
                          style: PlanoraTypography.monoTag.copyWith(
                            color: PlanoraColors.accentInk,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Icon(
                          LucideIcons.chevronRight,
                          size: 18,
                          color: PlanoraColors.accentInk,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Filter icon button + expandable filter chips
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
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: ['All', 'Group', 'Private'].map((vis) {
                  final selected = _visibilityFilter == vis;
                  return ChoiceChip(
                    label: Text(vis),
                    selected: selected,
                    selectedColor: PlanoraColors.ctaDark,
                    labelStyle: PlanoraTypography.labelLarge.copyWith(
                      fontSize: 12,
                      color: selected
                          ? PlanoraColors.ctaDarkInk
                          : PlanoraColors.inkSecondary,
                    ),
                    backgroundColor: PlanoraColors.surface,
                    onSelected: (_) =>
                        setState(() => _visibilityFilter = vis),
                  );
                }).toList(),
              ),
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
                backgroundColor: PlanoraColors.dangerSoft,
                borderColor: PlanoraColors.danger,
                child: Text(
                  'Unable to load expenses: ${expensesAsync.error}',
                  style: PlanoraTypography.bodySmall
                      .copyWith(color: PlanoraColors.danger),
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
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: PlanoraColors.surfaceSecondary,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: PlanoraColors.border),
                      ),
                      child: const Icon(
                        LucideIcons.receiptText,
                        size: 30,
                        color: PlanoraColors.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 16),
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
                      '1. Personal expenses can be kept private to you or visible to trip members.',
                      style: PlanoraTypography.bodySmall.copyWith(
                        color: PlanoraColors.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '2. Shared expenses are visible to trip members, and only selected participants are included in the split.',
                      style: PlanoraTypography.bodySmall.copyWith(
                        color: PlanoraColors.inkPrimary,
                      ),
                    ),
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
                final canEdit = item.createdBy == uid ||
                    activeTrip.createdBy == uid;
                return Padding(
                  key: ValueKey('expense-tile-${activeTrip.id}-${item.id}'),
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _ExpenseListTile(
                    item: item,
                    baseCurrency: baseCurrency,
                    payerName: payerName,
                    canEdit: canEdit,
                    onTap: canEdit
                        ? () => _openLogExpenseModal(
                              activeTrip,
                              uid,
                              existing: item,
                            )
                        : null,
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
                            child: Row(
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: const BoxDecoration(
                                    color: PlanoraColors.accentSoft,
                                    borderRadius: PlanoraRadii.smBorder,
                                  ),
                                  child: const Icon(
                                    LucideIcons.compass,
                                    size: 18,
                                    color: PlanoraColors.accentInk,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        activeTrip.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PlanoraTypography.titleSmall,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${activeTrip.formattedDateRange} · $baseCurrency',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PlanoraTypography.monoTag.copyWith(
                                          color: PlanoraColors.inkMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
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

            // Reference Screen 2: Pinned Bottom Dual Pill Bar on Compact Mobile
            if (context.isCompact)
              Container(
                padding: EdgeInsets.fromLTRB(pad, 10, pad, 14),
                decoration: const BoxDecoration(
                  color: PlanoraColors.canvas,
                  border: Border(top: BorderSide(color: PlanoraColors.border)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 48,
                        child: Material(
                          color: PlanoraColors.accent,
                          shape: const StadiumBorder(),
                          child: InkWell(
                            key: const ValueKey('mobile-ai-log-btn'),
                            customBorder: const StadiumBorder(),
                            onTap: () => _openAiQuickLogDialog(activeTrip, uid),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(
                                    LucideIcons.sparkles,
                                    size: 16,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      'AI Log',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PlanoraTypography.labelLarge
                                          .copyWith(
                                        fontSize: 13.5,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SizedBox(
                        height: 48,
                        child: Material(
                          color: PlanoraColors.ctaDark,
                          shape: const StadiumBorder(),
                          child: InkWell(
                            key: const ValueKey('mobile-log-expense-btn'),
                            customBorder: const StadiumBorder(),
                            onTap: () => _openLogExpenseModal(activeTrip, uid),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(
                                    LucideIcons.plus,
                                    size: 16,
                                    color: PlanoraColors.ctaDarkInk,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      'Log Expense',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PlanoraTypography.labelLarge
                                          .copyWith(
                                        fontSize: 13.5,
                                        color: PlanoraColors.ctaDarkInk,
                                      ),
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
              ),
          ],
        );
      },
    );
  }
}

class _ExpenseListTile extends StatelessWidget {
  const _ExpenseListTile({
    required this.item,
    required this.baseCurrency,
    required this.payerName,
    required this.canEdit,
    this.onTap,
    this.onDelete,
  });

  final ExpenseItem item;
  final String baseCurrency;
  final String payerName;
  final bool canEdit;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final dateStr = DateFormat('MMM dd · HH:mm').format(item.spentAt);
    final isForeign = item.currency.toUpperCase() != baseCurrency.toUpperCase();

    return PlanoraCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: item.isPrivate
                  ? PlanoraColors.surfaceSecondary
                  : PlanoraColors.accentSoft,
              borderRadius: PlanoraRadii.smBorder,
            ),
            child: Icon(
              item.isPrivate
                  ? LucideIcons.lock
                  : expenseCategoryIcon(item.category),
              size: 17,
              color: item.isPrivate
                  ? PlanoraColors.inkSecondary
                  : PlanoraColors.accentInk,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PlanoraTypography.titleSmall,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      flex: 0,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 88),
                        child: PlanoraStatusTag(
                          label: item.category,
                          tone: PlanoraTagTone.neutral,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  item.isPrivate
                      ? 'Private · $dateStr'
                      : 'Paid by $payerName · ${item.splitMode.label} (${item.participants.length}) · $dateStr',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PlanoraTypography.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                ExpenseMath.formatMinor(item.baseAmountMinor, baseCurrency),
                style: PlanoraTypography.monoData,
              ),
              if (isForeign)
                Text(
                  ExpenseMath.formatMinor(item.amountMinor, item.currency),
                  style: PlanoraTypography.monoTag.copyWith(
                    color: PlanoraColors.inkMuted,
                  ),
                ),
            ],
          ),
          if (canEdit && onDelete != null) ...[
            const SizedBox(width: 6),
            InkWell(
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
          ],
        ],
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
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: isSelected
                              ? PlanoraColors.accent
                              : PlanoraColors.surfaceSecondary,
                          borderRadius: PlanoraRadii.smBorder,
                        ),
                        child: Icon(
                          LucideIcons.compass,
                          size: 16,
                          color: isSelected
                              ? Colors.white
                              : PlanoraColors.inkSecondary,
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
                              '${trip.destination.city} · ${trip.formattedDateRange} · ${trip.ledgerConfig.baseCurrency}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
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
