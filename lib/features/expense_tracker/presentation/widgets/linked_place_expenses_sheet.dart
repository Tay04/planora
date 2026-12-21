import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../core/responsive/planora_breakpoints.dart';
import '../../../../core/theme/planora_assets.dart';
import '../../../../core/theme/planora_colors.dart';
import '../../../../core/theme/planora_tokens.dart';
import '../../../../core/theme/planora_typography.dart';
import '../../../../core/widgets/planora_button.dart';
import '../../../../core/widgets/planora_card.dart';
import '../../../../core/widgets/planora_status_tag.dart';
import '../../../plan_hub/domain/trip_models.dart';
import '../../data/fx_invite_repository.dart';
import '../../domain/expense_models.dart';

/// Displays all expenses the current user is allowed to view that are linked to
/// a specific Trip Planning place/stop, with direct edit, delete, and
/// "Log Another Expense" actions.
Future<void> showLinkedPlaceExpensesSheet(
  BuildContext context, {
  required Trip trip,
  required TripStop stop,
  required List<ExpenseItem> linkedExpenses,
  required String currentUid,
  required String settlementCurrency,
  FxRatesBundle? fxBundle,
  required VoidCallback onLogAnother,
  void Function(ExpenseItem item)? onEditExpense,
  Future<void> Function(ExpenseItem item)? onDeleteExpense,
}) async {
  final content = _LinkedPlaceExpensesBody(
    trip: trip,
    stop: stop,
    linkedExpenses: linkedExpenses,
    currentUid: currentUid,
    settlementCurrency: settlementCurrency,
    fxBundle: fxBundle,
    onLogAnother: onLogAnother,
    onEditExpense: onEditExpense,
    onDeleteExpense: onDeleteExpense,
  );

  if (context.isCompact) {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: PlanoraColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (modalCtx) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(modalCtx).height * 0.78,
        ),
        child: content,
      ),
    );
  } else {
    await showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (_) => Dialog(
        backgroundColor: PlanoraColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: PlanoraRadii.cardBorder,
          side: BorderSide(color: PlanoraColors.border),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480, maxHeight: 620),
          child: content,
        ),
      ),
    );
  }
}

class _LinkedPlaceExpensesBody extends StatelessWidget {
  const _LinkedPlaceExpensesBody({
    required this.trip,
    required this.stop,
    required this.linkedExpenses,
    required this.currentUid,
    required this.settlementCurrency,
    this.fxBundle,
    required this.onLogAnother,
    this.onEditExpense,
    this.onDeleteExpense,
  });

  final Trip trip;
  final TripStop stop;
  final List<ExpenseItem> linkedExpenses;
  final String currentUid;
  final String settlementCurrency;
  final FxRatesBundle? fxBundle;
  final VoidCallback onLogAnother;
  final void Function(ExpenseItem item)? onEditExpense;
  final Future<void> Function(ExpenseItem item)? onDeleteExpense;

  @override
  Widget build(BuildContext context) {
    final totalLoggedMinor = linkedExpenses.fold<int>(
      0,
      (sum, item) =>
          sum +
          item.settledMinorFor(
            settlementCurrency,
            rateToTarget: fxBundle?.strictRateToBase(item.currency),
          ),
    );

    return SafeArea(
      top: false,
      child: Column(
        key: ValueKey('linked-place-expenses-sheet-${stop.id}'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (context.isCompact) ...[
            const SizedBox(height: 10),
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
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        stop.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: PlanoraTypography.headlineMedium.copyWith(
                          fontSize: 18,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${linkedExpenses.length} ${linkedExpenses.length == 1 ? 'expense' : 'expenses'} logged',
                            style: PlanoraTypography.bodySmall.copyWith(
                              color: PlanoraColors.sageInk,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (stop.pricing != null)
                            Text(
                              '· Ref: ${stop.pricing!.displayLabel}',
                              style: PlanoraTypography.bodySmall.copyWith(
                                color: PlanoraColors.inkMuted,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (!context.isCompact)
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
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: PlanoraColors.accentSoft,
                    borderRadius: PlanoraRadii.mdBorder,
                    border: Border.all(color: PlanoraColors.accentBorder),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Total actual logged',
                        style: PlanoraTypography.labelLarge.copyWith(
                          fontSize: 12.5,
                          color: PlanoraColors.accentInk,
                        ),
                      ),
                      Text(
                        ExpenseMath.formatSymbolMinor(
                          totalLoggedMinor,
                          settlementCurrency,
                        ),
                        style: PlanoraTypography.monoData.copyWith(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: PlanoraColors.accentInk,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                ...linkedExpenses.map((item) {
                  final settledMinor = item.settledMinorFor(
                    settlementCurrency,
                    rateToTarget: fxBundle?.strictRateToBase(item.currency),
                  );
                  final isDiffCur = item.currency.toUpperCase() !=
                      settlementCurrency.toUpperCase();
                  final payerName =
                      trip.members[item.paidBy]?.name ?? 'Traveler';
                  final canEdit = item.isPersonal
                      ? item.createdBy == currentUid
                      : (item.createdBy == currentUid ||
                          trip.createdBy == currentUid);
                  final paidDateStr =
                      DateFormat('MMM d, yyyy').format(item.effectivePaymentDate);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: PlanoraCard(
                      padding: const EdgeInsets.all(12),
                      onTap: (canEdit && onEditExpense != null)
                          ? () {
                              Navigator.of(context).pop();
                              onEditExpense!(item);
                            }
                          : null,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            padding: const EdgeInsets.all(5),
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
                          ),
                          const SizedBox(width: 10),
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
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  item.isPersonal
                                      ? 'Personal · Paid $paidDateStr'
                                      : 'Paid by $payerName · ${item.splitMode.label} (${item.participants.length}) · $paidDateStr',
                                  style: PlanoraTypography.bodySmall.copyWith(
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                ExpenseMath.formatMinor(
                                  settledMinor,
                                  settlementCurrency,
                                ),
                                style: PlanoraTypography.monoData.copyWith(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: PlanoraColors.accent,
                                ),
                              ),
                              if (isDiffCur)
                                Text(
                                  ExpenseMath.formatMinor(
                                    item.amountMinor,
                                    item.currency,
                                  ),
                                  style: PlanoraTypography.monoTag.copyWith(
                                    fontSize: 10.5,
                                    color: PlanoraColors.inkMuted,
                                  ),
                                ),
                            ],
                          ),
                          if (canEdit && onDeleteExpense != null) ...[
                            const SizedBox(width: 4),
                            InkWell(
                              borderRadius: PlanoraRadii.tagBorder,
                              onTap: () async {
                                Navigator.of(context).pop();
                                await onDeleteExpense!(item);
                              },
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
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: PlanoraButton(
              key: ValueKey('linked-place-log-another-${stop.id}'),
              label: 'Log Another Expense',
              icon: LucideIcons.plus,
              variant: PlanoraButtonVariant.primary,
              fullWidth: true,
              onPressed: () {
                Navigator.of(context).pop();
                onLogAnother();
              },
            ),
          ),
        ],
      ),
    );
  }
}
