import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/app_providers.dart';
import '../../../../core/theme/planora_colors.dart';
import '../../../../core/theme/planora_tokens.dart';
import '../../../../core/theme/planora_typography.dart';
import '../../../../core/widgets/planora_button.dart';
import '../../../expense_tracker/domain/expense_models.dart';
import '../../domain/trip_models.dart';

/// Opens the reusable Edit Trip Budget dialog for any trip (AI-generated or manual).
/// Returns the saved `budgetMinor` (integer minor units) if updated, or `null` on cancel.
Future<int?> showEditTripBudgetDialog(
  BuildContext context, {
  required Trip trip,
  required int currentSpentMinor,
}) {
  return showDialog<int>(
    context: context,
    useRootNavigator: true,
    builder: (_) => EditTripBudgetDialog(
      trip: trip,
      currentSpentMinor: currentSpentMinor,
    ),
  );
}

/// Reusable Edit Trip Budget dialog supporting Save, Cancel, strict numeric
/// validation, live Remaining Budget preview, and atomic Firestore sync.
class EditTripBudgetDialog extends ConsumerStatefulWidget {
  const EditTripBudgetDialog({
    super.key,
    required this.trip,
    required this.currentSpentMinor,
  });

  final Trip trip;
  final int currentSpentMinor;

  @override
  ConsumerState<EditTripBudgetDialog> createState() =>
      _EditTripBudgetDialogState();
}

class _EditTripBudgetDialogState extends ConsumerState<EditTripBudgetDialog> {
  late final TextEditingController _controller;
  bool _saving = false;
  String? _error;

  String get _currency => widget.trip.ledgerConfig.baseCurrency;

  @override
  void initState() {
    super.initState();
    final initialMinor = widget.trip.ledgerConfig.budgetMinor;
    final initialText = initialMinor <= 0
        ? ''
        : (initialMinor % 100 == 0
            ? (initialMinor ~/ 100).toString()
            : (initialMinor / 100.0).toStringAsFixed(2));
    _controller = TextEditingController(text: initialText);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  ({int? minor, String? error}) _parseInput(String raw) {
    final cleaned = raw.replaceAll(',', '').trim();
    if (cleaned.isEmpty) {
      return (minor: null, error: 'Please enter a budget amount.');
    }
    final parsed = double.tryParse(cleaned);
    if (parsed == null || parsed.isNaN || parsed.isInfinite) {
      return (
        minor: null,
        error: 'Please enter a valid numeric amount (e.g., 1500 or 1500.50).',
      );
    }
    if (parsed < 0) {
      return (minor: null, error: 'Budget amount cannot be negative.');
    }
    if (parsed > 100000000) {
      return (
        minor: null,
        error: 'Budget amount exceeds the maximum supported limit.',
      );
    }
    if (cleaned.contains('.')) {
      final decimals = cleaned.split('.').last;
      if (decimals.length > 2) {
        return (
          minor: null,
          error: 'Please enter up to 2 decimal places.',
        );
      }
    }
    return (minor: (parsed * 100).round(), error: null);
  }

  int? get _previewBudgetMinor {
    final res = _parseInput(_controller.text);
    return res.minor;
  }

  Future<void> _save() async {
    final parsed = _parseInput(_controller.text);
    if (parsed.error != null || parsed.minor == null) {
      setState(() => _error = parsed.error);
      return;
    }

    final newBudgetMinor = parsed.minor!;
    if (newBudgetMinor == widget.trip.ledgerConfig.budgetMinor) {
      Navigator.of(context).pop(newBudgetMinor);
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await ref
          .read(tripRepositoryProvider)
          .updateTripBudget(widget.trip.id, newBudgetMinor);
      if (!mounted) return;
      Navigator.of(context).pop(newBudgetMinor);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Unable to update budget: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final sym = currencySymbolFor(_currency);
    final currencyName = kCurrencyNames[_currency.toUpperCase()] ?? _currency;
    final previewBudget =
        _previewBudgetMinor ?? widget.trip.ledgerConfig.budgetMinor;
    final projectedRemaining = previewBudget - widget.currentSpentMinor;

    return AlertDialog(
      backgroundColor: PlanoraColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: PlanoraRadii.cardBorder,
        side: BorderSide(color: PlanoraColors.border),
      ),
      title: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: const BoxDecoration(
              color: PlanoraColors.accentSoft,
              borderRadius: PlanoraRadii.smBorder,
            ),
            child: const Icon(
              LucideIcons.wallet,
              size: 17,
              color: PlanoraColors.accentInk,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Edit Trip Budget',
              style: PlanoraTypography.headlineMedium,
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Set the total budget for ${widget.trip.title} in $_currency ($currencyName).',
                style: PlanoraTypography.bodySmall,
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('edit-trip-budget-input'),
                controller: _controller,
                autofocus: true,
                enabled: !_saving,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,-]')),
                ],
                onChanged: (_) {
                  setState(() {
                    if (_error != null) _error = null;
                  });
                },
                onSubmitted: (_) {
                  if (!_saving) _save();
                },
                style: PlanoraTypography.headlineMedium.copyWith(fontSize: 20),
                decoration: InputDecoration(
                  labelText: 'Budget Amount',
                  hintText: '0.00',
                  prefixText: '$sym ',
                  prefixStyle: PlanoraTypography.monoData.copyWith(
                    fontSize: 16,
                    color: PlanoraColors.inkPrimary,
                  ),
                  suffixText: _currency,
                  suffixStyle: PlanoraTypography.monoTag.copyWith(
                    color: PlanoraColors.inkMuted,
                  ),
                  errorText: _error,
                ),
              ),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: PlanoraColors.surfaceSecondary,
                  borderRadius: PlanoraRadii.mdBorder,
                  border: Border.all(color: PlanoraColors.border),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Trip Spent',
                          style: PlanoraTypography.bodySmall,
                        ),
                        Text(
                          ExpenseMath.formatSymbolMinor(
                            widget.currentSpentMinor,
                            _currency,
                          ),
                          style: PlanoraTypography.monoData,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          projectedRemaining >= 0
                              ? 'Remaining Budget'
                              : 'Over Budget',
                          style: PlanoraTypography.bodySmall,
                        ),
                        Text(
                          ExpenseMath.formatSymbolMinor(
                            projectedRemaining.abs(),
                            _currency,
                          ),
                          style: PlanoraTypography.monoData.copyWith(
                            color: projectedRemaining >= 0
                                ? PlanoraColors.sageInk
                                : PlanoraColors.danger,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        PlanoraButton(
          key: const ValueKey('edit-trip-budget-cancel'),
          label: 'Cancel',
          variant: PlanoraButtonVariant.ghost,
          compact: true,
          onPressed: _saving ? null : () => Navigator.of(context).pop(null),
        ),
        PlanoraButton(
          key: const ValueKey('edit-trip-budget-save'),
          label: 'Save',
          icon: LucideIcons.check,
          variant: PlanoraButtonVariant.primary,
          compact: true,
          isLoading: _saving,
          onPressed: _saving ? null : _save,
        ),
      ],
    );
  }
}
