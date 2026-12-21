import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/app_providers.dart';
import '../../../../core/theme/planora_assets.dart';
import '../../../../core/theme/planora_colors.dart';
import '../../../../core/theme/planora_tokens.dart';
import '../../../../core/theme/planora_typography.dart';
import '../../../../core/utils/order_rank_utils.dart';
import '../../../../core/utils/planora_image_picker.dart';
import '../../../../core/widgets/error_shake.dart';
import '../../../../core/widgets/planora_button.dart';
import '../../../../core/widgets/planora_card.dart';
import '../../../../core/widgets/planora_image_source_sheet.dart';
import '../../../../core/widgets/planora_status_tag.dart';
import '../../../expense_tracker/domain/expense_models.dart';
import '../../../plan_hub/domain/trip_models.dart';
import '../../data/phase4_tools_repository.dart';

// ============================================================================
// 1. Receipt Scanner Flow: Camera/Upload -> Retake/Use Photo ->
//    Analyzing receipt... -> Draggable Receipt Details Bottom Sheet
// ============================================================================

Future<ReceiptScanResult?> showReceiptScannerDialog(
  BuildContext context, {
  required String defaultCurrency,
  DateTime? tripStartDate,
  DateTime? tripEndDate,
}) async {
  // 1. Open unified Photo Library / Take Photo bottom sheet.
  final confirmedPhoto = await showPlanoraImageSourceSheet(
    context,
    title: 'Scan Receipt',
    subtitle: 'Ensure the merchant, date, and total amount are clearly visible.',
  );
  if (confirmedPhoto == null || !context.mounted) return null;

  // 2. Open draggable Receipt Details Bottom Sheet and immediately analyze receipt.
  return showModalBottomSheet<ReceiptScanResult>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (modalCtx) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(modalCtx).bottom,
      ),
      child: DraggableScrollableSheet(
        initialChildSize: 0.78,
        minChildSize: 0.45,
        maxChildSize: 0.94,
        expand: false,
        snap: true,
        snapSizes: const [0.78, 0.94],
        builder: (sheetCtx, scrollCtrl) => _ReceiptDetailsSheet(
          photo: confirmedPhoto,
          defaultCurrency: defaultCurrency,
          tripStartDate: tripStartDate,
          tripEndDate: tripEndDate,
          scrollController: scrollCtrl,
        ),
      ),
    ),
  );
}

class _ReceiptDetailsSheet extends ConsumerStatefulWidget {
  const _ReceiptDetailsSheet({
    required this.photo,
    required this.defaultCurrency,
    required this.scrollController,
    this.tripStartDate,
    this.tripEndDate,
  });

  final PickedImageData photo;
  final String defaultCurrency;
  final DateTime? tripStartDate;
  final DateTime? tripEndDate;
  final ScrollController scrollController;

  @override
  ConsumerState<_ReceiptDetailsSheet> createState() =>
      _ReceiptDetailsSheetState();
}

class _ReceiptDetailsSheetState extends ConsumerState<_ReceiptDetailsSheet> {
  final _merchantCtrl = TextEditingController();
  final _subtotalCtrl = TextEditingController();
  final _taxCtrl = TextEditingController();
  final _totalCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  ReceiptScanResult? _rawResult;
  bool _analyzing = true;
  String? _error;
  String? _validationError;
  String? _totalAmountError;
  int _totalShakeTrigger = 0;

  String _selectedCurrency = '';
  String _selectedCategory = '';
  DateTime? _selectedDate;
  String? _outOfRangeDateWarning;
  List<ReceiptLineItem> _items = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _analyzeReceipt();
    });
  }

  @override
  void dispose() {
    _merchantCtrl.dispose();
    _subtotalCtrl.dispose();
    _taxCtrl.dispose();
    _totalCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  bool _isDateWithinTrip(DateTime date) {
    final start = widget.tripStartDate;
    final end = widget.tripEndDate;
    if (start == null || end == null) return true;
    final d = _dateOnly(date);
    final s = _dateOnly(start);
    final e = _dateOnly(end);
    return !d.isBefore(s) && !d.isAfter(e);
  }

  String _tripWindowLabel() {
    if (widget.tripStartDate == null || widget.tripEndDate == null) return '';
    final fmt = DateFormat('MMM d, yyyy');
    return '${fmt.format(widget.tripStartDate!)} – ${fmt.format(widget.tripEndDate!)}';
  }

  Future<void> _analyzeReceipt() async {
    setState(() {
      _analyzing = true;
      _error = null;
      _validationError = null;
    });

    try {
      final repo = ref.read(phase4ToolsRepositoryProvider);
      final receiptUrl = await repo.uploadImageToCloudinary(
        widget.photo,
        folder: 'receipts',
      );
      if (!mounted) return;
      final scanned = await repo.scanReceipt(
        widget.photo,
        defaultCurrency: widget.defaultCurrency,
        receiptUrl: receiptUrl,
      );
      if (!mounted) return;

      _merchantCtrl.text = scanned.merchant;
      _totalCtrl.text = scanned.formattedMajorInput;
      _subtotalCtrl.text = scanned.subtotalMinor != null &&
              scanned.subtotalMinor! > 0
          ? (scanned.subtotalMinor! / 100.0).toStringAsFixed(2)
          : '';
      _taxCtrl.text = scanned.taxMinor != null && scanned.taxMinor! > 0
          ? (scanned.taxMinor! / 100.0).toStringAsFixed(2)
          : '';
      _notesCtrl.text = scanned.notes;

      final detectedCurrency = scanned.currency.trim().toUpperCase();
      final validCurrency = kExpenseCurrencies.contains(detectedCurrency)
          ? detectedCurrency
          : '';

      final detectedCategory = scanned.category.trim();
      final validCategory = kExpenseCategories.contains(detectedCategory)
          ? detectedCategory
          : '';

      DateTime? parsedDate;
      String? dateWarning;
      if (scanned.dateYmd != null && scanned.dateYmd!.isNotEmpty) {
        parsedDate = DateTime.tryParse(scanned.dateYmd!);
        if (parsedDate != null && !_isDateWithinTrip(parsedDate)) {
          dateWarning =
              'Receipt date (${DateFormat('MMM d, yyyy').format(parsedDate)}) is outside this trip\'s dates (${_tripWindowLabel()}). Please select a valid date within your trip.';
        }
      }

      setState(() {
        _rawResult = scanned;
        _selectedCurrency = validCurrency;
        _selectedCategory = validCategory;
        _selectedDate = parsedDate;
        _outOfRangeDateWarning = dateWarning;
        _items = scanned.items;
        _analyzing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _analyzing = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _pickReceiptDate() async {
    final start = widget.tripStartDate != null
        ? _dateOnly(widget.tripStartDate!)
        : DateTime(2020);
    final end = widget.tripEndDate != null
        ? _dateOnly(widget.tripEndDate!)
        : DateTime(2035);
    final safeLast = end.isBefore(start) ? start : end;

    DateTime initial = _selectedDate != null
        ? _dateOnly(_selectedDate!)
        : _dateOnly(DateTime.now());
    if (initial.isBefore(start)) initial = start;
    if (initial.isAfter(safeLast)) initial = safeLast;

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: start,
      lastDate: safeLast,
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedDate = picked;
        _outOfRangeDateWarning = null;
        _validationError = null;
      });
    }
  }

  void _confirmAndAdd() {
    final totalParsed = double.tryParse(_totalCtrl.text.trim().replaceAll(',', ''));
    if (totalParsed == null || totalParsed <= 0) {
      setState(() {
        _totalAmountError = 'Please enter a valid total amount greater than 0.';
        _validationError = null;
        _totalShakeTrigger++;
      });
      return;
    }

    if (_selectedDate != null && !_isDateWithinTrip(_selectedDate!)) {
      setState(() {
        _outOfRangeDateWarning =
            'Receipt date (${DateFormat('MMM d, yyyy').format(_selectedDate!)}) is outside this trip\'s dates (${_tripWindowLabel()}). Please select a valid date before adding.';
        _validationError = 'Please select an expense date within your trip dates.';
      });
      return;
    }

    final subtotalParsed =
        double.tryParse(_subtotalCtrl.text.trim().replaceAll(',', ''));
    final taxParsed =
        double.tryParse(_taxCtrl.text.trim().replaceAll(',', ''));

    final confirmed = ReceiptScanResult(
      merchant: _merchantCtrl.text.trim(),
      amountMinor: (totalParsed * 100).round(),
      subtotalMinor: subtotalParsed != null && subtotalParsed >= 0
          ? (subtotalParsed * 100).round()
          : null,
      taxMinor: taxParsed != null && taxParsed >= 0
          ? (taxParsed * 100).round()
          : null,
      currency: _selectedCurrency.isNotEmpty
          ? _selectedCurrency
          : widget.defaultCurrency,
      category: _selectedCategory,
      dateYmd: _selectedDate != null
          ? DateFormat('yyyy-MM-dd').format(_selectedDate!)
          : null,
      items: _items,
      confidence: _rawResult?.confidence ?? 'medium',
      notes: _notesCtrl.text.trim(),
      receiptUrl: _rawResult?.receiptUrl,
    );

    Navigator.of(context).pop(confirmed);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('receipt-details-bottom-sheet'),
      decoration: const BoxDecoration(
        color: PlanoraColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(
          top: BorderSide(color: PlanoraColors.border),
          left: BorderSide(color: PlanoraColors.border),
          right: BorderSide(color: PlanoraColors.border),
        ),
      ),
      child: Column(
        children: [
          // Top Drag Handle
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 6),
            child: Center(
              child: Container(
                key: const ValueKey('receipt-details-drag-handle'),
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: PlanoraColors.borderStrong,
                  borderRadius: PlanoraRadii.pillBorder,
                ),
              ),
            ),
          ),
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 10, 10),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: const BoxDecoration(
                    color: PlanoraColors.accentSoft,
                    borderRadius: PlanoraRadii.smBorder,
                  ),
                  child: const Icon(
                    LucideIcons.receiptText,
                    size: 17,
                    color: PlanoraColors.accentInk,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Receipt Details',
                    style: PlanoraTypography.headlineMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(LucideIcons.x, size: 18),
                  onPressed: () => Navigator.of(context).pop(null),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          // Body
          Expanded(
            child: ListView(
              controller: widget.scrollController,
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
              children: [
                // Receipt Image Preview
                ClipRRect(
                  borderRadius: PlanoraRadii.cardBorder,
                  child: Container(
                    height: 148,
                    color: PlanoraColors.surfaceSecondary,
                    alignment: Alignment.center,
                    child: Image.memory(
                      widget.photo.bytes,
                      key: const ValueKey('receipt-details-photo-preview'),
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Icon(
                        LucideIcons.receiptText,
                        size: 36,
                        color: PlanoraColors.inkMuted,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                if (_analyzing) ...[
                  PlanoraCard(
                    key: const ValueKey('receipt-analyzing-card'),
                    backgroundColor: PlanoraColors.surfaceSecondary,
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.2),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Analyzing receipt...',
                            style: PlanoraTypography.titleSmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else if (_error != null) ...[
                  PlanoraCard(
                    backgroundColor: PlanoraColors.dangerSoft,
                    borderColor: PlanoraColors.danger,
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _error!,
                          style: PlanoraTypography.bodySmall
                              .copyWith(color: PlanoraColors.danger),
                        ),
                        const SizedBox(height: 10),
                        PlanoraButton(
                          label: 'Retry Analysis',
                          icon: LucideIcons.refreshCw,
                          variant: PlanoraButtonVariant.secondary,
                          compact: true,
                          onPressed: _analyzeReceipt,
                        ),
                      ],
                    ),
                  ),
                ] else ...[
                  Text(
                    'Review and edit the extracted receipt details before adding them to your expense form.',
                    style: PlanoraTypography.bodySmall,
                  ),
                  const SizedBox(height: 12),

                  // Merchant Name
                  TextField(
                    key: const ValueKey('receipt-merchant-input'),
                    controller: _merchantCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Merchant Name',
                      hintText: 'Not detected — enter merchant name',
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Expense Date + Out-of-Range Warning
                  InkWell(
                    key: const ValueKey('receipt-date-picker-row'),
                    borderRadius: PlanoraRadii.mdBorder,
                    onTap: _pickReceiptDate,
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Expense Date',
                        suffixIcon: Icon(LucideIcons.calendar, size: 16),
                      ),
                      child: Text(
                        _selectedDate != null
                            ? DateFormat('MMM d, yyyy').format(_selectedDate!)
                            : 'Not detected — tap to choose date',
                        style: PlanoraTypography.bodyMedium.copyWith(
                          color: _selectedDate != null
                              ? PlanoraColors.inkPrimary
                              : PlanoraColors.inkMuted,
                        ),
                      ),
                    ),
                  ),
                  if (_outOfRangeDateWarning != null) ...[
                    const SizedBox(height: 8),
                    PlanoraCard(
                      key: const ValueKey('receipt-date-range-warning'),
                      backgroundColor: PlanoraColors.ochreSoft,
                      borderColor: PlanoraColors.ochre,
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            LucideIcons.triangleAlert,
                            size: 16,
                            color: PlanoraColors.ochreInk,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _outOfRangeDateWarning!,
                              style: PlanoraTypography.bodySmall.copyWith(
                                color: PlanoraColors.inkPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),

                  // Currency & Category row
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          key: const ValueKey('receipt-currency-dropdown'),
                          initialValue: _selectedCurrency.isNotEmpty
                              ? _selectedCurrency
                              : null,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Currency',
                            hintText: 'Select',
                          ),
                          items: kExpenseCurrencies
                              .map(
                                (c) => DropdownMenuItem(
                                  value: c,
                                  child: Text(c),
                                ),
                              )
                              .toList(),
                          onChanged: (v) =>
                              setState(() => _selectedCurrency = v ?? ''),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          key: const ValueKey('receipt-category-dropdown'),
                          initialValue: _selectedCategory.isNotEmpty
                              ? _selectedCategory
                              : null,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Expense Category',
                            hintText: 'Select',
                          ),
                          items: kExpenseCategories
                              .map(
                                (cat) => DropdownMenuItem(
                                  value: cat,
                                  child: Text(cat),
                                ),
                              )
                              .toList(),
                          onChanged: (v) =>
                              setState(() => _selectedCategory = v ?? ''),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Items list (if detected)
                  if (_items.isNotEmpty) ...[
                    PlanoraCard(
                      padding: const EdgeInsets.all(12),
                      backgroundColor: PlanoraColors.canvas,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ITEMS (${_items.length})',
                            style: PlanoraTypography.monoKicker,
                          ),
                          const SizedBox(height: 8),
                          ..._items.map(
                            (item) => Padding(
                              padding: const EdgeInsets.only(bottom: 5),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      item.name,
                                      style: PlanoraTypography.bodySmall.copyWith(
                                        color: PlanoraColors.inkPrimary,
                                      ),
                                    ),
                                  ),
                                  if (item.amount != null)
                                    Text(
                                      item.amount!.toStringAsFixed(2),
                                      style: PlanoraTypography.monoData
                                          .copyWith(fontSize: 12),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],

                  // Subtotal & Tax row
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('receipt-subtotal-input'),
                          controller: _subtotalCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Subtotal',
                            hintText: 'Optional',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('receipt-tax-input'),
                          controller: _taxCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Tax',
                            hintText: 'Optional',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Total Amount
                  ErrorShake(
                    key: const ValueKey('receipt-total-shake'),
                    trigger: _totalShakeTrigger,
                    child: TextField(
                      key: const ValueKey('receipt-total-input'),
                      controller: _totalCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) {
                        if (_totalAmountError != null ||
                            _validationError != null) {
                          setState(() {
                            _totalAmountError = null;
                            _validationError = null;
                          });
                        }
                      },
                      decoration: InputDecoration(
                        labelText: 'Total Amount',
                        hintText: 'Enter total amount',
                        errorText: _totalAmountError,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Notes
                  TextField(
                    key: const ValueKey('receipt-notes-input'),
                    controller: _notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Notes',
                      hintText: 'Optional receipt notes',
                    ),
                  ),

                  if (_validationError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _validationError!,
                      key: const ValueKey('receipt-validation-error'),
                      style: PlanoraTypography.bodySmall.copyWith(
                        color: PlanoraColors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),

          // Pinned Footer CTA: Add to Expense (fills Log Expense form; NEVER auto-saves!)
          if (!_analyzing && _error == null)
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
                decoration: const BoxDecoration(
                  color: PlanoraColors.surface,
                  border: Border(top: BorderSide(color: PlanoraColors.border)),
                ),
                child: PlanoraButton(
                  key: const ValueKey('receipt-add-to-expense-btn'),
                  label: 'Add to Expense',
                  icon: LucideIcons.check,
                  variant: PlanoraButtonVariant.primary,
                  fullWidth: true,
                  onPressed: _confirmAndAdd,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ============================================================================
// 2. Photo Menu & Sign Translator Modal (Gemini Vision)
// ============================================================================

Future<void> showPhotoTranslateDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    useRootNavigator: true,
    builder: (_) => const _PhotoTranslateDialog(),
  );
}

class _PhotoTranslateDialog extends ConsumerStatefulWidget {
  const _PhotoTranslateDialog();

  @override
  ConsumerState<_PhotoTranslateDialog> createState() =>
      _PhotoTranslateDialogState();
}

class _PhotoTranslateDialogState extends ConsumerState<_PhotoTranslateDialog> {
  PickedImageData? _picked;
  PhotoTranslationResult? _result;
  bool _loading = false;
  String? _error;

  Future<void> _pickAndTranslate() async {
    final image = await PlanoraImagePicker.pickImage();
    if (image == null || !mounted) return;
    await _translateImage(image);
  }

  Future<void> _translateImage(PickedImageData image) async {
    setState(() {
      _picked = image;
      _error = null;
      _result = null;
      _loading = true;
    });
    try {
      final translated = await ref
          .read(phase4ToolsRepositoryProvider)
          .translatePhoto(image, targetLanguage: 'English');
      if (!mounted) return;
      setState(() {
        _result = translated;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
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
              color: PlanoraColors.sageSoft,
              borderRadius: PlanoraRadii.smBorder,
            ),
            child: const Icon(
              LucideIcons.languages,
              size: 17,
              color: PlanoraColors.sageInk,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Photo Translate',
              style: PlanoraTypography.headlineMedium,
            ),
          ),
          IconButton(
            tooltip: 'Close',
            icon: const Icon(LucideIcons.x, size: 18),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 540),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_result == null) ...[
                Center(
                  child: Image.asset(
                    PlanoraAssets.expenseFood,
                    width: 82,
                    height: 82,
                    fit: BoxFit.contain,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Text(
                'Translate restaurant menus, street signs, and transit notices into clear English with dietary and local etiquette notes.',
                textAlign: _result == null ? TextAlign.center : TextAlign.start,
                style: PlanoraTypography.bodySmall,
              ),
              const SizedBox(height: 14),
              Center(
                child: PlanoraButton(
                  key: const ValueKey('translate-choose-photo-btn'),
                  label: 'Upload Photo',
                  icon: LucideIcons.camera,
                  variant: PlanoraButtonVariant.primary,
                  compact: true,
                  onPressed: _loading ? null : _pickAndTranslate,
                ),
              ),
              if (_loading) ...[
                const SizedBox(height: 18),
                const Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: CircularProgressIndicator(),
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                PlanoraCard(
                  backgroundColor: PlanoraColors.dangerSoft,
                  borderColor: PlanoraColors.danger,
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _error!,
                        style: PlanoraTypography.bodySmall
                            .copyWith(color: PlanoraColors.danger),
                      ),
                      if (_picked != null) ...[
                        const SizedBox(height: 8),
                        PlanoraButton(
                          label: 'Retry',
                          icon: LucideIcons.refreshCw,
                          variant: PlanoraButtonVariant.secondary,
                          compact: true,
                          onPressed:
                              _loading ? null : () => _translateImage(_picked!),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              if (_result != null) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    PlanoraStatusTag(
                      label: 'DETECTED: ${_result!.sourceLanguage.toUpperCase()}',
                      tone: PlanoraTagTone.sage,
                    ),
                    const PlanoraStatusTag(
                      label: 'ENGLISH',
                      tone: PlanoraTagTone.neutral,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(_result!.summary, style: PlanoraTypography.bodySmall),
                const SizedBox(height: 12),
                ..._result!.items.map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: PlanoraCard(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.english,
                                  style: PlanoraTypography.titleSmall,
                                ),
                              ),
                              if (item.estimatedPrice != null &&
                                  item.estimatedPrice!.isNotEmpty)
                                Text(
                                  item.estimatedPrice!,
                                  style: PlanoraTypography.monoData.copyWith(
                                    color: PlanoraColors.accentInk,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            item.original,
                            style: PlanoraTypography.monoTag.copyWith(
                              color: PlanoraColors.inkMuted,
                            ),
                          ),
                          if (item.note.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              item.note,
                              style: PlanoraTypography.bodySmall,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                if (_result!.culturalTip.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  PlanoraCard(
                    backgroundColor: PlanoraColors.ochreSoft,
                    borderColor: PlanoraColors.borderStrong,
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          LucideIcons.lightbulb,
                          size: 16,
                          color: PlanoraColors.ochreInk,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _result!.culturalTip,
                            style: PlanoraTypography.bodySmall.copyWith(
                              color: PlanoraColors.inkPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 3. Parse Link -> Geoapify Grounded Stops Modal
// ============================================================================

Future<int?> showParseLinkDialog(
  BuildContext context, {
  Trip? targetTrip,
  List<TripStop> existingStops = const [],
}) {
  return showModalBottomSheet<int>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    enableDrag: true,
    backgroundColor: PlanoraColors.surface,
    constraints: const BoxConstraints(maxWidth: 640),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      side: BorderSide(color: PlanoraColors.border),
    ),
    builder: (modalCtx) => _ParseLinkDialog(
      targetTrip: targetTrip,
      existingStops: existingStops,
    ),
  );
}

class _ParseLinkDialog extends ConsumerStatefulWidget {
  const _ParseLinkDialog({
    this.targetTrip,
    this.existingStops = const [],
  });

  final Trip? targetTrip;
  final List<TripStop> existingStops;

  @override
  ConsumerState<_ParseLinkDialog> createState() => _ParseLinkDialogState();
}

class _ParseLinkDialogState extends ConsumerState<_ParseLinkDialog> {
  final _urlCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  ParseLinkResult? _result;
  final Set<int> _selectedIndices = {};
  String? _selectedTripId;
  bool _parsing = false;
  bool _importing = false;
  String? _urlError;
  String? _error;
  int _urlShakeTrigger = 0;
  int _errorContainerShakeTrigger = 0;

  bool _isValidHttpUrl(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || !uri.hasScheme) return false;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return false;
    final host = uri.host.trim();
    if (host.isEmpty) return false;
    return host.contains('.') || host.toLowerCase() == 'localhost';
  }

  bool _isNetworkOrServerError(Object err) {
    final lower = err.toString().toLowerCase();
    return lower.contains('socketexception') ||
        lower.contains('failed host lookup') ||
        lower.contains('network') ||
        lower.contains('connection') ||
        lower.contains('timed out') ||
        lower.contains('timeout') ||
        lower.contains('could not reach') ||
        lower.contains('unavailable') ||
        lower.contains('server error') ||
        lower.contains('status code 5') ||
        lower.contains('http 50') ||
        lower.contains('502') ||
        lower.contains('503') ||
        lower.contains('504') ||
        lower.contains('500');
  }

  @override
  void initState() {
    super.initState();
    _selectedTripId = widget.targetTrip?.id;
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _runParse(Trip? trip) async {
    final url = _urlCtrl.text.trim();
    final rawText = _notesCtrl.text.trim();
    if (url.isEmpty && rawText.length < 8) {
      setState(() {
        _urlError = 'Please enter a valid travel blog URL.';
        _error = null;
        _urlShakeTrigger++;
      });
      return;
    }
    if (url.isNotEmpty && !_isValidHttpUrl(url)) {
      setState(() {
        _urlError = 'Please enter a valid URL starting with http:// or https://.';
        _error = null;
        _urlShakeTrigger++;
      });
      return;
    }

    setState(() {
      _parsing = true;
      _urlError = null;
      _error = null;
      _result = null;
      _selectedIndices.clear();
    });

    try {
      final parsed = await ref.read(phase4ToolsRepositoryProvider).parseLink(
            url: url.isEmpty ? null : url,
            rawText: rawText.isEmpty ? null : rawText,
            destinationCity: trip?.destination.city,
            destinationCountry: trip?.destination.country,
            destinationLat: trip?.destination.lat,
            destinationLng: trip?.destination.lng,
            maxDays: trip?.totalDays ?? 5,
          );
      if (!mounted) return;
      setState(() {
        _result = parsed;
        _selectedIndices.addAll(
          List.generate(parsed.places.length, (i) => i),
        );
        _parsing = false;
      });
    } catch (e) {
      if (!mounted) return;
      final isNetOrServer = _isNetworkOrServerError(e);
      setState(() {
        _parsing = false;
        _error = e.toString().replaceFirst('Exception: ', '');
        // Shake the error container ONLY for extraction failures, never for
        // network or server errors.
        if (!isNetOrServer) {
          _errorContainerShakeTrigger++;
        }
      });
    }
  }

  Future<void> _importSelected(Trip trip) async {
    if (_result == null || _selectedIndices.isEmpty || _importing) return;
    setState(() {
      _importing = true;
      _error = null;
    });

    try {
      final uid = ref.read(authStateProvider).value?.uid ?? '';
      final repo = ref.read(tripRepositoryProvider);
      final dayRanks = <int, List<double>>{};
      for (final stop in widget.existingStops) {
        dayRanks.putIfAbsent(stop.dayIndex, () => []).add(stop.orderRank);
      }

      int added = 0;
      for (final idx in _selectedIndices) {
        final place = _result!.places[idx];
        final day = place.dayIndex.clamp(1, trip.totalDays);
        final ranks = dayRanks.putIfAbsent(day, () => []);
        final nextRank = OrderRankUtils.computeAppendRank(ranks);
        ranks.add(nextRank);

        await repo.addStop(
          trip.id,
          TripStop(
            id: '',
            dayIndex: day,
            orderRank: nextRank,
            title: place.title,
            category: place.category,
            startTime: place.startTime,
            endTime: place.endTime,
            note: place.note,
            address: place.address,
            lat: place.lat,
            lng: place.lng,
            updatedBy: uid,
          ),
        );
        added += 1;
      }

      if (!mounted) return;
      Navigator.of(context).pop(added);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _importing = false;
        _error = 'Unable to import stops: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final trips = ref.watch(tripsStreamProvider).value ?? const <Trip>[];
    final effectiveTrip = widget.targetTrip ??
        (trips.isEmpty
            ? null
            : trips.firstWhere(
                (t) => t.id == _selectedTripId,
                orElse: () => trips.first,
              ));

    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxSheetHeight = MediaQuery.sizeOf(context).height * 0.85;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          key: const ValueKey('parse-link-bottom-sheet'),
          constraints: BoxConstraints(maxHeight: maxSheetHeight),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top Drag Handle (swipe down to close)
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 8),
                child: Center(
                  child: Container(
                    key: const ValueKey('parse-link-drag-handle'),
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: PlanoraColors.borderStrong,
                      borderRadius: PlanoraRadii.pillBorder,
                    ),
                  ),
                ),
              ),
              // Header Row
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 12),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      padding: const EdgeInsets.all(6),
                      decoration: const BoxDecoration(
                        color: PlanoraColors.accentSoft,
                        borderRadius: PlanoraRadii.smBorder,
                      ),
                      child: Image.asset(
                        PlanoraAssets.icRoute,
                        fit: BoxFit.contain,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Parse Travel Link',
                        style: PlanoraTypography.headlineMedium,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              // Self-sizing scrollable Form & Results Body (fits content, scrolls on overflow)
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                Text(
                  'Paste a travel blog URL.',
                  style: PlanoraTypography.bodySmall,
                ),
                const SizedBox(height: 12),
                ErrorShake(
                  key: const ValueKey('parse-link-url-shake'),
                  trigger: _urlShakeTrigger,
                  child: TextField(
                    key: const ValueKey('parse-link-url-input'),
                    controller: _urlCtrl,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) {
                      if (_urlError != null) {
                        setState(() => _urlError = null);
                      }
                    },
                    onSubmitted: (_) {
                      if (!_parsing) _runParse(effectiveTrip);
                    },
                    decoration: InputDecoration(
                      labelText: 'Travel Blog URL',
                      hintText: 'https://example.com/kyoto-3-day-itinerary',
                      prefixIcon: Icon(
                        LucideIcons.globe,
                        size: 16,
                        color: _urlError != null
                            ? PlanoraColors.danger
                            : PlanoraColors.inkMuted,
                      ),
                      errorText: _urlError,
                      errorMaxLines: 2,
                      fillColor: _urlError != null
                          ? PlanoraColors.dangerSoft
                          : null,
                      errorBorder: const OutlineInputBorder(
                        borderRadius: PlanoraRadii.mdBorder,
                        borderSide: BorderSide(
                          color: PlanoraColors.danger,
                          width: PlanoraStrokes.emphasis,
                        ),
                      ),
                      focusedErrorBorder: const OutlineInputBorder(
                        borderRadius: PlanoraRadii.mdBorder,
                        borderSide: BorderSide(
                          color: PlanoraColors.danger,
                          width: PlanoraStrokes.emphasis,
                        ),
                      ),
                    ),
                  ),
                ),
                /** 
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('parse-link-text-input'),
                  controller: _notesCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Or Paste Itinerary Notes',
                    hintText:
                        'e.g., Day 1: Tiong Bahru Market breakfast, National Gallery, Marina Barrage sunset...',
                  ),
                ),
                */
                const SizedBox(height: 12),
                PlanoraButton(
                  key: const ValueKey('parse-link-extract-btn'),
                  label: 'Extract',
                  icon: LucideIcons.sparkles,
                  variant: PlanoraButtonVariant.primary,
                  fullWidth: true,
                  isLoading: _parsing,
                  onPressed: _parsing ? null : () => _runParse(effectiveTrip),
                ),
                ErrorShake(
                  key: const ValueKey('parse-link-error-shake'),
                  trigger: _errorContainerShakeTrigger,
                  child: _error == null
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: PlanoraCard(
                            backgroundColor: PlanoraColors.dangerSoft,
                            borderColor: PlanoraColors.danger,
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _error!,
                                  style: PlanoraTypography.bodySmall
                                      .copyWith(color: PlanoraColors.danger),
                                ),
                                const SizedBox(height: 8),
                                PlanoraButton(
                                  label: 'Retry',
                                  icon: LucideIcons.refreshCw,
                                  variant: PlanoraButtonVariant.secondary,
                                  compact: true,
                                  onPressed: _parsing
                                      ? null
                                      : () => _runParse(effectiveTrip),
                                ),
                              ],
                            ),
                          ),
                        ),
                ),
                if (_result != null) ...[
                  const SizedBox(height: 14),
                  Text(
                    _result!.sourceTitle,
                    style: PlanoraTypography.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(_result!.summary, style: PlanoraTypography.bodySmall),
                  if (widget.targetTrip == null && trips.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: effectiveTrip?.id,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Add Imported Stops To Trip',
                      ),
                      items: trips
                          .map(
                            (t) => DropdownMenuItem(
                              value: t.id,
                              child: Text(
                                t.title,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (val) => setState(() => _selectedTripId = val),
                    ),
                  ],
                  const SizedBox(height: 10),
                  ...List.generate(_result!.places.length, (i) {
                    final place = _result!.places[i];
                    final checked = _selectedIndices.contains(i);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: InkWell(
                        borderRadius: PlanoraRadii.mdBorder,
                        onTap: () {
                          setState(() {
                            if (checked) {
                              _selectedIndices.remove(i);
                            } else {
                              _selectedIndices.add(i);
                            }
                          });
                        },
                        child: PlanoraCard(
                          padding: const EdgeInsets.all(10),
                          borderColor: checked
                              ? PlanoraColors.accent
                              : PlanoraColors.border,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                checked
                                    ? LucideIcons.squareCheck
                                    : LucideIcons.square,
                                size: 18,
                                color: checked
                                    ? PlanoraColors.accentInk
                                    : PlanoraColors.inkMuted,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            place.title,
                                            style: PlanoraTypography.titleSmall,
                                          ),
                                        ),
                                        PlanoraStatusTag(
                                          label: 'DAY ${place.dayIndex}',
                                          tone: PlanoraTagTone.neutral,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '${place.category} · ${place.startTime}-${place.endTime}${place.verifiedCoordinates ? ' · PIN VERIFIED' : ''}',
                                      style: PlanoraTypography.monoTag.copyWith(
                                        color: place.verifiedCoordinates
                                            ? PlanoraColors.sageInk
                                            : PlanoraColors.inkMuted,
                                      ),
                                    ),
                                    if (place.note.isNotEmpty) ...[
                                      const SizedBox(height: 3),
                                      Text(
                                        place.note,
                                        style: PlanoraTypography.bodySmall,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                ],
                    ],
                  ),
                ),
              ),
              if (_result != null && effectiveTrip != null)
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
                  decoration: const BoxDecoration(
                    color: PlanoraColors.surface,
                    border: Border(top: BorderSide(color: PlanoraColors.border)),
                  ),
                  child: PlanoraButton(
                    key: const ValueKey('parse-link-import-btn'),
                    label: 'Add ${_selectedIndices.length} Stops',
                    icon: LucideIcons.plus,
                    variant: PlanoraButtonVariant.accent,
                    fullWidth: true,
                    isLoading: _importing,
                    onPressed: (_selectedIndices.isEmpty || _importing)
                        ? null
                        : () => _importSelected(effectiveTrip),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 4. Itinerary Judge Scorecard Modal (Pacing, Backtracking & Weather Audit)
// ============================================================================

Future<String?> showItineraryJudgeDialog(
  BuildContext context, {
  required Trip trip,
  required List<TripStop> stops,
}) {
  return showDialog<String>(
    context: context,
    useRootNavigator: true,
    builder: (_) => _ItineraryJudgeDialog(trip: trip, stops: stops),
  );
}

class _ItineraryJudgeDialog extends ConsumerStatefulWidget {
  const _ItineraryJudgeDialog({required this.trip, required this.stops});

  final Trip trip;
  final List<TripStop> stops;

  @override
  ConsumerState<_ItineraryJudgeDialog> createState() =>
      _ItineraryJudgeDialogState();
}

class _ItineraryJudgeDialogState extends ConsumerState<_ItineraryJudgeDialog> {
  RouteJudgeResult? _result;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _evaluate();
    });
  }

  Future<void> _evaluate() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ref.read(phase4ToolsRepositoryProvider).judgeRoute(
            trip: widget.trip,
            stops: widget.stops,
          );
      if (!mounted) return;
      setState(() {
        _result = res;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final res = _result;
    final scoreColor = res == null
        ? PlanoraColors.inkPrimary
        : (res.score >= 80
            ? PlanoraColors.sageInk
            : (res.score >= 60 ? PlanoraColors.ochreInk : PlanoraColors.danger));

    return AlertDialog(
      backgroundColor: PlanoraColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: PlanoraRadii.cardBorder,
        side: BorderSide(color: PlanoraColors.border),
      ),
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            padding: const EdgeInsets.all(6),
            decoration: const BoxDecoration(
              color: PlanoraColors.accentSoft,
              borderRadius: PlanoraRadii.smBorder,
            ),
            child: Image.asset(
              PlanoraAssets.icRoute,
              fit: BoxFit.contain,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Itinerary Judge',
              style: PlanoraTypography.headlineMedium,
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 560),
        child: _loading
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset(
                      PlanoraAssets.mascotAi,
                      width: 84,
                      height: 84,
                      fit: BoxFit.contain,
                    ),
                    const SizedBox(height: 12),
                    const CircularProgressIndicator(),
                    const SizedBox(height: 14),
                    Text(
                      'Auditing pacing, route distance & backtracking...',
                      textAlign: TextAlign.center,
                      style: PlanoraTypography.bodySmall,
                    ),
                  ],
                ),
              )
            : _error != null
                ? PlanoraCard(
                    backgroundColor: PlanoraColors.dangerSoft,
                    borderColor: PlanoraColors.danger,
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _error!,
                          style: PlanoraTypography.bodySmall
                              .copyWith(color: PlanoraColors.danger),
                        ),
                        const SizedBox(height: 10),
                        PlanoraButton(
                          label: 'Retry',
                          icon: LucideIcons.refreshCw,
                          variant: PlanoraButtonVariant.secondary,
                          compact: true,
                          onPressed: _evaluate,
                        ),
                      ],
                    ),
                  )
                : SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Score Header Card
                        PlanoraCard(
                          key: const ValueKey('judge-score-card'),
                          backgroundColor: PlanoraColors.surfaceSecondary,
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            children: [
                              Container(
                                width: 64,
                                height: 64,
                                decoration: BoxDecoration(
                                  color: PlanoraColors.surface,
                                  borderRadius: PlanoraRadii.mdBorder,
                                  border: Border.all(color: scoreColor, width: 1.5),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  '${res!.score}',
                                  style: PlanoraTypography.displayHero.copyWith(
                                    fontSize: 26,
                                    color: scoreColor,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    PlanoraStatusTag(
                                      label: res.verdict.toUpperCase(),
                                      tone: res.score >= 80
                                          ? PlanoraTagTone.sage
                                          : PlanoraTagTone.coral,
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      res.summary,
                                      style: PlanoraTypography.bodySmall.copyWith(
                                        color: PlanoraColors.inkPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        // Metrics Strip
                        Row(
                          children: [
                            Expanded(
                              child: _JudgeStatPill(
                                label: 'STOPS',
                                value: '${res.totalStops}',
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _JudgeStatPill(
                                label: 'AVG / DAY',
                                value: '${res.avgStopsPerDay}',
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _JudgeStatPill(
                                label: 'ROUTE KM',
                                value: '${res.estimatedTotalKm}',
                              ),
                            ),
                          ],
                        ),
                        if (res.weatherWarning != null) ...[
                          const SizedBox(height: 10),
                          PlanoraCard(
                            backgroundColor: PlanoraColors.ochreSoft,
                            borderColor: PlanoraColors.ochre,
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  LucideIcons.cloudRain,
                                  size: 16,
                                  color: PlanoraColors.ochreInk,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    res.weatherWarning!,
                                    style: PlanoraTypography.bodySmall.copyWith(
                                      color: PlanoraColors.inkPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (res.strengths.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          Text('STRENGTHS', style: PlanoraTypography.monoKicker),
                          const SizedBox(height: 6),
                          ...res.strengths.map(
                            (s) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Padding(
                                    padding: EdgeInsets.only(top: 2),
                                    child: Icon(
                                      LucideIcons.circleCheck,
                                      size: 14,
                                      color: PlanoraColors.sageInk,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      s,
                                      style: PlanoraTypography.bodySmall.copyWith(
                                        color: PlanoraColors.inkPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                        if (res.issues.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            'SUGGESTED IMPROVEMENTS',
                            style: PlanoraTypography.monoKicker,
                          ),
                          const SizedBox(height: 8),
                          ...res.issues.map(
                            (issue) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: PlanoraCard(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          flex: 0,
                                          child: PlanoraStatusTag(
                                            label: 'DAY ${issue.dayIndex}',
                                            tone: issue.severity == 'high'
                                                ? PlanoraTagTone.danger
                                                : PlanoraTagTone.coral,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            issue.title,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: PlanoraTypography.titleSmall,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      issue.detail,
                                      style: PlanoraTypography.bodySmall,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Fix: ${issue.fixSuggestion}',
                                      style: PlanoraTypography.bodySmall.copyWith(
                                        color: PlanoraColors.accentInk,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
      ),
      actions: [
        PlanoraButton(
          label: 'Close',
          variant: PlanoraButtonVariant.ghost,
          compact: true,
          onPressed: () => Navigator.of(context).pop(null),
        ),
        if (res != null && res.issues.isNotEmpty)
          PlanoraButton(
            key: const ValueKey('judge-optimize-ai-btn'),
            label: 'Optimize with AI',
            icon: LucideIcons.sparkles,
            variant: PlanoraButtonVariant.accent,
            compact: true,
            onPressed: () {
              final fixNotes = res.issues
                  .map((i) => 'Day ${i.dayIndex}: ${i.fixSuggestion}')
                  .join('; ');
              Navigator.of(context).pop(
                'Please optimize my ${widget.trip.title} itinerary to address these route judge suggestions: $fixNotes',
              );
            },
          ),
      ],
    );
  }
}

class _JudgeStatPill extends StatelessWidget {
  const _JudgeStatPill({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: PlanoraColors.surfaceSecondary,
        borderRadius: PlanoraRadii.smBorder,
        border: Border.all(color: PlanoraColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: PlanoraTypography.monoTag.copyWith(
              fontSize: 9.5,
              color: PlanoraColors.inkMuted,
            ),
          ),
          const SizedBox(height: 2),
          Text(value, style: PlanoraTypography.titleMedium),
        ],
      ),
    );
  }
}
