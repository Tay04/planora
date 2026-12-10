import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/app_providers.dart';
import '../../../../core/theme/planora_colors.dart';
import '../../../../core/theme/planora_tokens.dart';
import '../../../../core/theme/planora_typography.dart';
import '../../../ask_ai/presentation/widgets/phase4_ai_modals.dart';
import '../../../itinerary/presentation/widgets/invite_companions_dialog.dart';
import '../../../plan_hub/domain/trip_models.dart';
import '../../domain/expense_models.dart';

/// Unified Lucide icon lookup for each expense category (zero emojis).
IconData expenseCategoryIcon(String category) {
  switch (category) {
    case 'Food':
      return LucideIcons.utensils;
    case 'Transport':
      return LucideIcons.car;
    case 'Stay':
      return LucideIcons.bedDouble;
    case 'Shopping':
      return LucideIcons.shoppingBag;
    case 'Tickets':
      return LucideIcons.ticket;
    case 'Activities':
      return LucideIcons.compass;
    case 'Pre-Trip':
      return LucideIcons.luggage;
    case 'Other':
    default:
      return LucideIcons.wallet;
  }
}

/// Adaptive Log/Edit Expense Modal featuring:
/// - Outlined amount card with currency selector & live 24h FX preview
/// - 2x4 unified Lucide category pill grid
/// - Integrated Participants & Split sub-view (Payer selector, Equal/Exact/Personal,
///   Group/Private visibility, and direct 24-hour Invite Members action)
/// - Date picker pill for `spentAt`
/// - Full 4x4 2-decimal calculator keypad (+, -, =, AC, Backspace)
class LogExpenseModal extends ConsumerStatefulWidget {
  const LogExpenseModal({
    super.key,
    required this.trip,
    required this.currentUid,
    this.existing,
    this.initialTitle,
    this.initialAmountInput,
    this.initialCurrency,
    this.initialCategory,
    this.initialReceiptUrl,
  });

  final Trip trip;
  final String currentUid;
  final ExpenseItem? existing;
  final String? initialTitle;
  final String? initialAmountInput;
  final String? initialCurrency;
  final String? initialCategory;
  final String? initialReceiptUrl;

  @override
  ConsumerState<LogExpenseModal> createState() => _LogExpenseModalState();
}

class _LogExpenseModalState extends ConsumerState<LogExpenseModal> {
  late final TextEditingController _titleCtrl;
  late String _amountInput; // current operand, e.g. "0", "42.50"
  double? _pendingOperand;
  String? _pendingOp; // '+' | '-'
  late String _category;
  late String _currency;
  late String _paidBy;
  late ExpenseSplitMode _splitMode;
  late ExpenseVisibility _visibility;
  late Set<String> _participants;
  late DateTime _spentAt;
  String? _receiptUrl;
  final Map<String, TextEditingController> _exactControllers = {};
  bool _showParticipantsView = false;
  bool _isSaving = false;
  String? _error;

  String get _baseCurrency => widget.trip.ledgerConfig.baseCurrency;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _titleCtrl = TextEditingController(
      text: e?.title ?? widget.initialTitle ?? '',
    );
    _amountInput = e != null
        ? (e.amountMinor / 100.0).toStringAsFixed(2)
        : (widget.initialAmountInput ?? '0');
    _category = e?.category ?? widget.initialCategory ?? 'Food';
    _currency = e?.currency ?? widget.initialCurrency ?? _baseCurrency;
    _paidBy = e?.paidBy ?? widget.currentUid;
    _splitMode = e?.splitMode ?? ExpenseSplitMode.equal;
    _visibility = e?.visibility ?? ExpenseVisibility.group;
    _spentAt = e?.spentAt ?? DateTime.now();
    _receiptUrl = e?.receiptUrl ?? widget.initialReceiptUrl;
    _participants = Set<String>.from(
      e?.participants ??
          (widget.trip.memberIds.isNotEmpty
              ? widget.trip.memberIds
              : [widget.currentUid]),
    );

    for (final uid in widget.trip.memberIds) {
      final initialShare = e?.shares[uid] ?? 0;
      _exactControllers[uid] = TextEditingController(
        text: initialShare > 0 ? (initialShare / 100.0).toStringAsFixed(2) : '',
      );
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    for (final c in _exactControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  double get _effectiveValue {
    final current = double.tryParse(_amountInput) ?? 0;
    if (_pendingOperand != null && _pendingOp != null) {
      final res = _pendingOp == '+'
          ? _pendingOperand! + current
          : _pendingOperand! - current;
      return res < 0 ? 0 : res;
    }
    return current < 0 ? 0 : current;
  }

  int get _amountMinor {
    final val = _effectiveValue;
    if (val <= 0) return 0;
    return (val * 100).round();
  }

  String get _formattedExpressionDisplay {
    if (_pendingOperand != null && _pendingOp != null) {
      final left = _trimNumber(_pendingOperand!);
      return '$left $_pendingOp $_amountInput';
    }
    return _amountInput;
  }

  String _trimNumber(double val) {
    final rounded = (val * 100).round() / 100.0;
    if (rounded == rounded.truncateToDouble()) {
      return rounded.toInt().toString();
    }
    return rounded.toStringAsFixed(2);
  }

  void _evaluatePending() {
    if (_pendingOperand != null && _pendingOp != null) {
      final val = _effectiveValue;
      _amountInput = _trimNumber(val);
      _pendingOperand = null;
      _pendingOp = null;
    }
  }

  void _onKeypadTap(String key) {
    setState(() {
      _error = null;
      if (key == 'AC' || key == 'C') {
        _amountInput = '0';
        _pendingOperand = null;
        _pendingOp = null;
        return;
      }
      if (key == 'DEL') {
        if (_amountInput.length <= 1) {
          if (_pendingOp != null) {
            _amountInput = _trimNumber(_pendingOperand ?? 0);
            _pendingOperand = null;
            _pendingOp = null;
          } else {
            _amountInput = '0';
          }
        } else {
          _amountInput = _amountInput.substring(0, _amountInput.length - 1);
        }
        return;
      }
      if (key == '+' || key == '-') {
        _evaluatePending();
        _pendingOperand = double.tryParse(_amountInput) ?? 0;
        _pendingOp = key;
        _amountInput = '0';
        return;
      }
      if (key == '=') {
        _evaluatePending();
        return;
      }
      if (key == '.') {
        if (!_amountInput.contains('.')) {
          _amountInput = '$_amountInput.';
        }
        return;
      }
      if (_amountInput.contains('.')) {
        final decimals = _amountInput.split('.').last;
        if (decimals.length >= 2) return; // Enforce strict 2-decimal precision
      }
      if (_amountInput == '0') {
        _amountInput = key;
      } else if (_amountInput.length < 10) {
        _amountInput = '$_amountInput$key';
      }
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _spentAt,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) {
      setState(() => _spentAt = picked);
    }
  }

  Future<void> _save(double fxRateToBase) async {
    _evaluatePending();
    final rawTitle = _titleCtrl.text.trim();
    final title = rawTitle.isEmpty ? _category : rawTitle;
    final amountMinor = _amountMinor;

    if (amountMinor <= 0) {
      setState(() => _error = 'Enter an amount greater than 0 using the keypad.');
      return;
    }

    final baseAmountMinor = ExpenseMath.convertMinor(amountMinor, fxRateToBase);
    final effectiveVisibility = _splitMode == ExpenseSplitMode.personal
        ? ExpenseVisibility.private
        : _visibility;

    final List<String> participants;
    final Map<String, int> shares;

    if (_splitMode == ExpenseSplitMode.personal) {
      participants = [widget.currentUid];
      shares = {widget.currentUid: baseAmountMinor};
    } else if (_splitMode == ExpenseSplitMode.equal) {
      participants = _participants.isNotEmpty
          ? _participants.toList()
          : [widget.currentUid];
      shares = ExpenseMath.computeEqualShares(baseAmountMinor, participants);
    } else {
      participants = _participants.isNotEmpty
          ? _participants.toList()
          : [widget.currentUid];
      final exact = <String, int>{};
      for (final uid in participants) {
        final val =
            double.tryParse(_exactControllers[uid]?.text.trim() ?? '') ?? 0;
        exact[uid] = (val * 100).round();
      }
      if (!ExpenseMath.validateExactShares(baseAmountMinor, exact)) {
        setState(() {
          _showParticipantsView = true;
          _error =
              'Exact shares must sum to ${ExpenseMath.formatMinor(baseAmountMinor, _baseCurrency)}.';
        });
        return;
      }
      shares = exact;
    }

    setState(() {
      _isSaving = true;
      _error = null;
    });

    try {
      final repo = ref.read(expenseRepositoryProvider);
      final item = ExpenseItem(
        id: widget.existing?.id ?? '',
        title: title,
        category: _category,
        amountMinor: amountMinor,
        currency: _currency,
        baseAmountMinor: baseAmountMinor,
        fxRateUsed: fxRateToBase,
        paidBy: _splitMode == ExpenseSplitMode.personal
            ? widget.currentUid
            : _paidBy,
        splitMode: _splitMode,
        participants: participants,
        shares: shares,
        visibility: effectiveVisibility,
        spentAt: _spentAt,
        receiptUrl: _receiptUrl,
        createdBy: widget.existing?.createdBy ?? widget.currentUid,
      );

      if (widget.existing == null) {
        await repo.addExpense(widget.trip.id, item);
      } else {
        await repo.updateExpense(widget.trip.id, widget.existing!, item);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Could not save expense: $e';
          _isSaving = false;
        });
      }
    }
  }

  String _participantsSummaryLabel() {
    final members = widget.trip.members;
    final payerLabel = _paidBy == widget.currentUid
        ? 'Paid by Me'
        : 'Paid by ${(members[_paidBy]?.name ?? 'Member').split(' ').first}';
    if (_splitMode == ExpenseSplitMode.personal) {
      return 'Personal · Private';
    }
    final count = _participants.isEmpty ? 1 : _participants.length;
    final modeText =
        _splitMode == ExpenseSplitMode.exact ? 'Exact ($count)' : '$count split';
    return '$payerLabel · $modeText';
  }

  @override
  Widget build(BuildContext context) {
    final fxAsync = ref.watch(fxRatesProvider(_baseCurrency));
    final fxBundle = fxAsync.value;
    final fxRateToBase = fxBundle?.rateToBase(_currency) ?? 1.0;
    final baseAmountMinor = ExpenseMath.convertMinor(_amountMinor, fxRateToBase);
    final isEdit = widget.existing != null;
    final currencyList = kExpenseCurrencies.contains(_currency)
        ? kExpenseCurrencies
        : [_currency, ...kExpenseCurrencies];
    final symbol = currencySymbolFor(_currency);

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(PlanoraRadii.card),
      ),
      child: Container(
        color: PlanoraColors.canvas,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Top Bar: Close (x), Centered Title, Right Expenses Pill ──
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 14, 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Close',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(LucideIcons.x, size: 20),
                    onPressed: () => Navigator.of(context).pop(false),
                  ),
                  Expanded(
                    child: Text(
                      isEdit ? 'Edit Expense' : 'Log Expense',
                      textAlign: TextAlign.center,
                      style: PlanoraTypography.headlineMedium.copyWith(
                        fontSize: 18,
                      ),
                    ),
                  ),
                  InkWell(
                    borderRadius: PlanoraRadii.pillBorder,
                    onTap: () => Navigator.of(context).pop(false),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: PlanoraColors.accentSoft,
                        borderRadius: PlanoraRadii.pillBorder,
                        border: Border.all(color: PlanoraColors.accentBorder),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            LucideIcons.receiptText,
                            size: 13,
                            color: PlanoraColors.accentInk,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'Expenses',
                            style: PlanoraTypography.labelLarge.copyWith(
                              fontSize: 12,
                              color: PlanoraColors.accentInk,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // ── Scrollable Top Inputs: Outlined Amount Box + Note Pill ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Large Outlined Amount Card
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                    decoration: BoxDecoration(
                      color: PlanoraColors.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: PlanoraColors.inkPrimary,
                        width: 1.5,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: _currency,
                            isDense: true,
                            dropdownColor: PlanoraColors.surface,
                            icon: const Icon(
                              LucideIcons.chevronDown,
                              size: 15,
                              color: PlanoraColors.inkSecondary,
                            ),
                            style: PlanoraTypography.bodySmall.copyWith(
                              color: PlanoraColors.inkSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                            items: currencyList.map((code) {
                              final name = kCurrencyNames[code] ?? code;
                              return DropdownMenuItem(
                                value: code,
                                child: Text('$name ($code)'),
                              );
                            }).toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => _currency = v);
                            },
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              symbol,
                              style: PlanoraTypography.headlineLarge.copyWith(
                                fontSize: 28,
                                color: PlanoraColors.inkPrimary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _formattedExpressionDisplay,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PlanoraTypography.displayHero.copyWith(
                                  fontSize: 34,
                                  color: PlanoraColors.inkPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_currency != _baseCurrency) ...[
                          const SizedBox(height: 4),
                          Text(
                            '≈ ${ExpenseMath.formatMinor(baseAmountMinor, _baseCurrency)}  (1 $_currency = ${fxRateToBase.toStringAsFixed(4)} $_baseCurrency)',
                            style: PlanoraTypography.monoTag.copyWith(
                              color: PlanoraColors.accentInk,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Note / Description Pill Input
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                    decoration: BoxDecoration(
                      color: PlanoraColors.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: PlanoraColors.border),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey('expense-note-input'),
                            controller: _titleCtrl,
                            style: PlanoraTypography.bodyMedium.copyWith(
                              color: PlanoraColors.inkPrimary,
                            ),
                            decoration: InputDecoration(
                              filled: false,
                              isDense: true,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 10,
                              ),
                              hintText: 'Add a note (e.g., Hawker dinner, MRT)',
                              hintStyle: PlanoraTypography.bodyMedium.copyWith(
                                color: PlanoraColors.inkMuted,
                              ),
                            ),
                          ),
                        ),
                        Tooltip(
                          message: _receiptUrl != null
                              ? 'Receipt attached · Rescan'
                              : 'Scan receipt photo (AI OCR)',
                          child: InkWell(
                            key: const ValueKey('log-expense-scan-receipt-btn'),
                            borderRadius: PlanoraRadii.pillBorder,
                            onTap: () async {
                              final scanned = await showReceiptScannerDialog(
                                context,
                                defaultCurrency: _currency,
                              );
                              if (scanned == null || !mounted) return;
                              setState(() {
                                _titleCtrl.text = scanned.merchant;
                                _amountInput = scanned.formattedMajorInput;
                                _pendingOperand = null;
                                _pendingOp = null;
                                if (kExpenseCurrencies.contains(scanned.currency)) {
                                  _currency = scanned.currency;
                                }
                                if (kExpenseCategories.contains(scanned.category)) {
                                  _category = scanned.category;
                                }
                                if (scanned.receiptUrl != null) {
                                  _receiptUrl = scanned.receiptUrl;
                                }
                                _error = null;
                              });
                            },
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: const BoxDecoration(
                                color: PlanoraColors.surfaceSecondary,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                LucideIcons.imagePlus,
                                size: 16,
                                color: PlanoraColors.inkSecondary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // ── Bottom White Sheet Panel: Categories + Keypad OR Participants View ──
            Flexible(
              child: Container(
                decoration: const BoxDecoration(
                  color: PlanoraColors.surface,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                  border: Border(
                    top: BorderSide(color: PlanoraColors.border),
                  ),
                ),
                child: _showParticipantsView
                    ? _buildParticipantsPane(baseAmountMinor)
                    : _buildKeypadPane(fxRateToBase),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKeypadPane(double fxRateToBase) {
    final isEdit = widget.existing != null;
    final canSave = _amountMinor > 0 && !_isSaving;
    final currentMember = widget.trip.members[_paidBy];
    final initials = currentMember?.initials ?? 'ME';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 2x4 Category Pill Grid (unified Lucide icons)
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: kExpenseCategories.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 1.55,
                  ),
                  itemBuilder: (context, idx) {
                    final cat = kExpenseCategories[idx];
                    final selected = _category == cat;
                    return InkWell(
                      key: ValueKey('expense-cat-$cat'),
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => setState(() => _category = cat),
                      child: AnimatedContainer(
                        duration: PlanoraDurations.fast,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? PlanoraColors.accentSoft
                              : PlanoraColors.canvas,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: selected
                                ? PlanoraColors.accent
                                : PlanoraColors.border,
                            width: selected ? 1.4 : 1,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              expenseCategoryIcon(cat),
                              size: 16,
                              color: selected
                                  ? PlanoraColors.accentInk
                                  : PlanoraColors.inkSecondary,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              cat,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PlanoraTypography.labelLarge.copyWith(
                                fontSize: 11,
                                color: selected
                                    ? PlanoraColors.accentInk
                                    : PlanoraColors.inkPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 12),

                // Participants Row + Date Pill
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        key: const ValueKey('open-participants-btn'),
                        borderRadius: BorderRadius.circular(14),
                        onTap: () =>
                            setState(() => _showParticipantsView = true),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: PlanoraColors.surfaceSecondary,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: PlanoraColors.border),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 24,
                                height: 24,
                                decoration: const BoxDecoration(
                                  color: PlanoraColors.accent,
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  initials,
                                  style: PlanoraTypography.monoTag.copyWith(
                                    fontSize: 9.5,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _participantsSummaryLabel(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: PlanoraTypography.labelLarge.copyWith(
                                    fontSize: 12.5,
                                    color: PlanoraColors.inkPrimary,
                                  ),
                                ),
                              ),
                              const Icon(
                                LucideIcons.chevronRight,
                                size: 15,
                                color: PlanoraColors.inkMuted,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      key: const ValueKey('expense-date-btn'),
                      borderRadius: BorderRadius.circular(14),
                      onTap: _pickDate,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: PlanoraColors.surfaceSecondary,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: PlanoraColors.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              DateFormat('MMM d').format(_spentAt),
                              style: PlanoraTypography.labelLarge.copyWith(
                                fontSize: 12.5,
                                color: PlanoraColors.inkPrimary,
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Icon(
                              LucideIcons.calendar,
                              size: 14,
                              color: PlanoraColors.inkSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Inline error message
                if (_error != null) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _error!,
                      style: PlanoraTypography.bodySmall.copyWith(
                        color: PlanoraColors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],

                // Full 4x4 Calculator Keypad (1-9, 0, ., AC, DEL, +, -, =)
                _CalculatorKeypad(onTap: _onKeypadTap),
              ],
            ),
          ),
        ),

        // Pinned Save CTA
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
            child: SizedBox(
              height: 48,
              child: Material(
                color: canSave
                    ? PlanoraColors.ctaDark
                    : PlanoraColors.surfaceTertiary,
                shape: const StadiumBorder(),
                child: InkWell(
                  key: const ValueKey('save-expense-btn'),
                  customBorder: const StadiumBorder(),
                  onTap: _isSaving ? null : () => _save(fxRateToBase),
                  child: Center(
                    child: _isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: PlanoraColors.ctaDarkInk,
                            ),
                          )
                        : Text(
                            isEdit ? 'Save Changes' : 'Save Expense',
                            style: PlanoraTypography.labelLarge.copyWith(
                              fontSize: 14.5,
                              color: canSave
                                  ? PlanoraColors.ctaDarkInk
                                  : PlanoraColors.inkMuted,
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildParticipantsPane(int baseAmountMinor) {
    final members = widget.trip.members.values.toList();
    if (members.isEmpty) {
      members.add(
        TripMember(
          uid: widget.currentUid,
          name: 'Me',
          initials: 'ME',
          role: 'owner',
        ),
      );
    }

    final equalShares = ExpenseMath.computeEqualShares(
      baseAmountMinor,
      _participants.isNotEmpty ? _participants.toList() : [widget.currentUid],
    );
    final baseSymbol = currencySymbolFor(_baseCurrency);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Sub-view Header: < Participants  [Invite Members]
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 16, 8),
          child: Row(
            children: [
              InkWell(
                borderRadius: PlanoraRadii.pillBorder,
                onTap: () => setState(() => _showParticipantsView = false),
                child: const Padding(
                  padding: EdgeInsets.all(6),
                  child: Icon(LucideIcons.chevronLeft, size: 20),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  'Participants',
                  style: PlanoraTypography.headlineMedium.copyWith(
                    fontSize: 18,
                  ),
                ),
              ),
              InkWell(
                key: const ValueKey('participants-invite-btn'),
                borderRadius: PlanoraRadii.pillBorder,
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => InviteCompanionsDialog(trip: widget.trip),
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: PlanoraColors.surfaceSecondary,
                    borderRadius: PlanoraRadii.pillBorder,
                    border: Border.all(color: PlanoraColors.border),
                  ),
                  child: Text(
                    'Invite Members',
                    style: PlanoraTypography.labelLarge.copyWith(
                      fontSize: 12,
                      color: PlanoraColors.inkPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Split Mode & Visibility Controls
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: ExpenseSplitMode.values.map((mode) {
                    final selected = _splitMode == mode;
                    return ChoiceChip(
                      label: Text(mode.label),
                      selected: selected,
                      selectedColor: PlanoraColors.accentSoft,
                      backgroundColor: PlanoraColors.canvas,
                      labelStyle: PlanoraTypography.labelLarge.copyWith(
                        fontSize: 12,
                        color: selected
                            ? PlanoraColors.accentInk
                            : PlanoraColors.inkSecondary,
                      ),
                      onSelected: (_) => setState(() {
                        _splitMode = mode;
                        _visibility = mode == ExpenseSplitMode.personal
                            ? ExpenseVisibility.private
                            : ExpenseVisibility.group;
                      }),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 8),
                if (_splitMode == ExpenseSplitMode.personal)
                  Row(
                    children: [
                      const Icon(
                        LucideIcons.lock,
                        size: 13,
                        color: PlanoraColors.inkMuted,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Private expense · visible only to you and excluded from group settlement.',
                          style: PlanoraTypography.bodySmall,
                        ),
                      ),
                    ],
                  )
                else ...[
                  if (_error != null) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _error!,
                        style: PlanoraTypography.bodySmall.copyWith(
                          color: PlanoraColors.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  // Member rows (Checkbox + Avatar + Name + Share Amount + Payer Pill)
                  ...members.map((m) {
                    final isMe = m.uid == widget.currentUid;
                    final isIncluded = _participants.contains(m.uid);
                    final isPayer = _paidBy == m.uid;
                    final shareMinor =
                        isIncluded ? (equalShares[m.uid] ?? 0) : 0;
                    final exactCtrl = _exactControllers.putIfAbsent(
                      m.uid,
                      () => TextEditingController(),
                    );

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        children: [
                          InkWell(
                            borderRadius: PlanoraRadii.pillBorder,
                            onTap: () {
                              setState(() {
                                if (isIncluded && _participants.length > 1) {
                                  _participants.remove(m.uid);
                                } else {
                                  _participants.add(m.uid);
                                }
                              });
                            },
                            child: Container(
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isIncluded
                                    ? PlanoraColors.accent
                                    : Colors.transparent,
                                border: Border.all(
                                  color: isIncluded
                                      ? PlanoraColors.accent
                                      : PlanoraColors.borderStrong,
                                  width: 1.5,
                                ),
                              ),
                              child: isIncluded
                                  ? const Icon(
                                      LucideIcons.check,
                                      size: 13,
                                      color: Colors.white,
                                    )
                                  : null,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Container(
                            width: 32,
                            height: 32,
                            decoration: const BoxDecoration(
                              color: PlanoraColors.sageSoft,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              m.initials,
                              style: PlanoraTypography.monoTag.copyWith(
                                color: PlanoraColors.sageInk,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              isMe ? '${m.name.split(' ').first} (Me)' : m.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PlanoraTypography.titleSmall,
                            ),
                          ),
                          const SizedBox(width: 8),
                          // Share amount box
                          Container(
                            width: 86,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: PlanoraColors.surfaceSecondary,
                              borderRadius: PlanoraRadii.pillBorder,
                            ),
                            child: _splitMode == ExpenseSplitMode.exact &&
                                    isIncluded
                                ? Row(
                                    children: [
                                      Text(
                                        baseSymbol,
                                        style: PlanoraTypography.monoTag
                                            .copyWith(
                                          color: PlanoraColors.inkMuted,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      Expanded(
                                        child: TextField(
                                          controller: exactCtrl,
                                          keyboardType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                          textAlign: TextAlign.right,
                                          style: PlanoraTypography.monoData
                                              .copyWith(fontSize: 12),
                                          decoration: const InputDecoration(
                                            filled: false,
                                            isDense: true,
                                            border: InputBorder.none,
                                            enabledBorder: InputBorder.none,
                                            focusedBorder: InputBorder.none,
                                            contentPadding: EdgeInsets.zero,
                                            hintText: '0.00',
                                          ),
                                        ),
                                      ),
                                    ],
                                  )
                                : Text(
                                    '$baseSymbol ${(shareMinor / 100.0).toStringAsFixed(2)}',
                                    textAlign: TextAlign.right,
                                    style: PlanoraTypography.monoData.copyWith(
                                      fontSize: 12,
                                      color: isIncluded
                                          ? PlanoraColors.inkPrimary
                                          : PlanoraColors.inkMuted,
                                    ),
                                  ),
                          ),
                          const SizedBox(width: 8),
                          // Payer pill toggle
                          InkWell(
                            borderRadius: PlanoraRadii.pillBorder,
                            onTap: () => setState(() => _paidBy = m.uid),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: isPayer
                                    ? PlanoraColors.ctaDark
                                    : PlanoraColors.surface,
                                borderRadius: PlanoraRadii.pillBorder,
                                border: Border.all(
                                  color: isPayer
                                      ? PlanoraColors.ctaDark
                                      : PlanoraColors.borderStrong,
                                ),
                              ),
                              child: Text(
                                'Payer',
                                style: PlanoraTypography.labelLarge.copyWith(
                                  fontSize: 11.5,
                                  color: isPayer
                                      ? PlanoraColors.ctaDarkInk
                                      : PlanoraColors.inkSecondary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
        ),

        // Confirm Participants Button
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
            child: SizedBox(
              height: 48,
              child: Material(
                color: PlanoraColors.ctaDark,
                shape: const StadiumBorder(),
                child: InkWell(
                  key: const ValueKey('confirm-participants-btn'),
                  customBorder: const StadiumBorder(),
                  onTap: () => setState(() {
                    _error = null;
                    _showParticipantsView = false;
                  }),
                  child: Center(
                    child: Text(
                      'Confirm',
                      style: PlanoraTypography.labelLarge.copyWith(
                        fontSize: 14.5,
                        color: PlanoraColors.ctaDarkInk,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 4x4 Calculator Keypad matching the reference layout:
/// Row 1: 1, 2, 3, DEL (accent)
/// Row 2: 4, 5, 6, +
/// Row 3: 7, 8, 9, -
/// Row 4: ., 0, AC, =
class _CalculatorKeypad extends StatelessWidget {
  const _CalculatorKeypad({required this.onTap});

  final ValueChanged<String> onTap;

  static const List<List<String>> _keys = [
    ['1', '2', '3', 'DEL'],
    ['4', '5', '6', '+'],
    ['7', '8', '9', '-'],
    ['.', '0', 'AC', '='],
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      children: _keys.map((row) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: Row(
            children: row.map((key) {
              final isDel = key == 'DEL';
              final isOp = key == '+' || key == '-' || key == '=';
              final bg = isDel
                  ? PlanoraColors.accent
                  : (isOp
                      ? PlanoraColors.accentSoft
                      : PlanoraColors.surfaceSecondary);
              final fg = isDel
                  ? Colors.white
                  : (isOp ? PlanoraColors.accentInk : PlanoraColors.inkPrimary);

              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3.5),
                  child: InkWell(
                    key: ValueKey('keypad-$key'),
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => onTap(key),
                    child: Container(
                      height: 44,
                      decoration: BoxDecoration(
                        color: bg,
                        borderRadius: BorderRadius.circular(14),
                        border: isDel
                            ? null
                            : Border.all(
                                color: isOp
                                    ? PlanoraColors.accentBorder
                                    : PlanoraColors.border,
                              ),
                      ),
                      alignment: Alignment.center,
                      child: isDel
                          ? const Icon(
                              LucideIcons.delete,
                              size: 18,
                              color: Colors.white,
                            )
                          : Text(
                              key,
                              style: PlanoraTypography.headlineMedium.copyWith(
                                fontSize: key == 'AC' ? 14 : 18,
                                fontWeight: FontWeight.w600,
                                color: fg,
                              ),
                            ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        );
      }).toList(),
    );
  }
}
