import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/app_providers.dart';
import '../../../../core/theme/planora_colors.dart';
import '../../../../core/theme/planora_tokens.dart';
import '../../../../core/theme/planora_typography.dart';
import '../../../../core/utils/order_rank_utils.dart';
import '../../../../core/utils/planora_image_picker.dart';
import '../../../../core/widgets/planora_button.dart';
import '../../../../core/widgets/planora_card.dart';
import '../../../../core/widgets/planora_status_tag.dart';
import '../../../expense_tracker/domain/expense_models.dart';
import '../../../plan_hub/domain/trip_models.dart';
import '../../data/phase4_tools_repository.dart';

// ============================================================================
// 1. Receipt OCR Scanner Modal (Gemini Vision + Cloudinary Signed Upload)
// ============================================================================

Future<ReceiptScanResult?> showReceiptScannerDialog(
  BuildContext context, {
  required String defaultCurrency,
}) {
  return showDialog<ReceiptScanResult>(
    context: context,
    useRootNavigator: true,
    builder: (_) => _ReceiptScannerDialog(defaultCurrency: defaultCurrency),
  );
}

class _ReceiptScannerDialog extends ConsumerStatefulWidget {
  const _ReceiptScannerDialog({required this.defaultCurrency});

  final String defaultCurrency;

  @override
  ConsumerState<_ReceiptScannerDialog> createState() =>
      _ReceiptScannerDialogState();
}

class _ReceiptScannerDialogState extends ConsumerState<_ReceiptScannerDialog> {
  PickedImageData? _picked;
  ReceiptScanResult? _result;
  bool _scanning = false;
  String? _statusText;
  String? _error;

  Future<void> _pickAndScan({bool useDemoSample = false}) async {
    setState(() {
      _error = null;
      _result = null;
    });

    final image = useDemoSample
        ? PlanoraImagePicker.sampleDemoImage('sample-receipt.png')
        : await PlanoraImagePicker.pickImage();

    if (image == null || !mounted) return;

    setState(() {
      _picked = image;
      _scanning = true;
      _statusText = 'Uploading receipt securely...';
    });

    try {
      final repo = ref.read(phase4ToolsRepositoryProvider);
      final receiptUrl = await repo.uploadImageToCloudinary(
        image,
        folder: 'receipts',
      );
      if (!mounted) return;
      setState(() => _statusText = 'Reading receipt with Planora Vision...');
      final scanned = await repo.scanReceipt(
        image,
        defaultCurrency: widget.defaultCurrency,
        receiptUrl: receiptUrl,
      );
      if (!mounted) return;
      setState(() {
        _result = scanned;
        _scanning = false;
        _statusText = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _statusText = null;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDemo = ref.watch(offlineDemoModeProvider);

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
              LucideIcons.scanLine,
              size: 17,
              color: PlanoraColors.accentInk,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Scan Receipt (AI Log)',
              style: PlanoraTypography.headlineMedium,
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440, maxHeight: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Upload a receipt photo and Planora Vision will extract the merchant, total amount, currency, and category automatically.',
                style: PlanoraTypography.bodySmall,
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  PlanoraButton(
                    key: const ValueKey('receipt-choose-photo-btn'),
                    label: _picked == null ? 'Choose Receipt Photo' : 'Choose Another Photo',
                    icon: LucideIcons.imagePlus,
                    variant: PlanoraButtonVariant.primary,
                    compact: true,
                    onPressed: _scanning ? null : () => _pickAndScan(),
                  ),
                  if (isDemo)
                    PlanoraButton(
                      key: const ValueKey('receipt-try-sample-btn'),
                      label: 'Try Sample Receipt',
                      icon: LucideIcons.sparkles,
                      variant: PlanoraButtonVariant.softAccent,
                      compact: true,
                      onPressed: _scanning
                          ? null
                          : () => _pickAndScan(useDemoSample: true),
                    ),
                ],
              ),
              if (_scanning) ...[
                const SizedBox(height: 18),
                PlanoraCard(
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
                          _statusText ?? 'Scanning receipt...',
                          style: PlanoraTypography.bodySmall.copyWith(
                            color: PlanoraColors.inkPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                PlanoraCard(
                  backgroundColor: PlanoraColors.dangerSoft,
                  borderColor: PlanoraColors.danger,
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    _error!,
                    style: PlanoraTypography.bodySmall
                        .copyWith(color: PlanoraColors.danger),
                  ),
                ),
              ],
              if (_result != null) ...[
                const SizedBox(height: 14),
                PlanoraCard(
                  key: const ValueKey('receipt-scan-result-card'),
                  backgroundColor: PlanoraColors.sageSoft,
                  borderColor: PlanoraColors.sage,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _result!.merchant,
                              style: PlanoraTypography.titleMedium,
                            ),
                          ),
                          PlanoraStatusTag(
                            label: '${_result!.confidence.toUpperCase()} MATCH',
                            tone: PlanoraTagTone.sage,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        ExpenseMath.formatSymbolMinor(
                          _result!.amountMinor,
                          _result!.currency,
                        ),
                        style: PlanoraTypography.displayHero.copyWith(
                          fontSize: 26,
                          color: PlanoraColors.accentInk,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          PlanoraStatusTag(
                            label: _result!.category,
                            tone: PlanoraTagTone.neutral,
                          ),
                          PlanoraStatusTag(
                            label: _result!.currency,
                            tone: PlanoraTagTone.neutral,
                          ),
                          if (_result!.receiptUrl != null)
                            const PlanoraStatusTag(
                              label: 'SAVED TO CLOUDINARY',
                              tone: PlanoraTagTone.sage,
                            ),
                        ],
                      ),
                      if (_result!.items.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        const Divider(height: 1),
                        const SizedBox(height: 8),
                        ..._result!.items.take(4).map(
                              (item) => Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        item.name,
                                        style: PlanoraTypography.bodySmall,
                                      ),
                                    ),
                                    if (item.amount != null)
                                      Text(
                                        item.amount!.toStringAsFixed(2),
                                        style: PlanoraTypography.monoData
                                            .copyWith(fontSize: 11),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                      ],
                      if (_result!.notes.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          _result!.notes,
                          style: PlanoraTypography.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        PlanoraButton(
          label: 'Cancel',
          variant: PlanoraButtonVariant.ghost,
          compact: true,
          onPressed: () => Navigator.of(context).pop(null),
        ),
        if (_result != null)
          PlanoraButton(
            key: const ValueKey('receipt-use-expense-btn'),
            label: 'Review & Save Expense',
            icon: LucideIcons.check,
            variant: PlanoraButtonVariant.accent,
            compact: true,
            onPressed: () => Navigator.of(context).pop(_result),
          ),
      ],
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
  PhotoTranslationResult? _result;
  bool _loading = false;
  String? _error;

  Future<void> _pickAndTranslate({bool useDemoSample = false}) async {
    setState(() {
      _error = null;
      _result = null;
    });

    final image = useDemoSample
        ? PlanoraImagePicker.sampleDemoImage('sample-menu.png')
        : await PlanoraImagePicker.pickImage();
    if (image == null || !mounted) return;

    setState(() => _loading = true);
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
    final isDemo = ref.watch(offlineDemoModeProvider);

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
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 540),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Translate restaurant menus, street signs, and transit notices into clear English with dietary and local etiquette notes.',
                style: PlanoraTypography.bodySmall,
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  PlanoraButton(
                    key: const ValueKey('translate-choose-photo-btn'),
                    label: 'Upload Menu / Sign Photo',
                    icon: LucideIcons.camera,
                    variant: PlanoraButtonVariant.primary,
                    compact: true,
                    onPressed: _loading ? null : () => _pickAndTranslate(),
                  ),
                  if (isDemo)
                    PlanoraButton(
                      key: const ValueKey('translate-try-sample-btn'),
                      label: 'Try Sample Menu',
                      icon: LucideIcons.sparkles,
                      variant: PlanoraButtonVariant.softAccent,
                      compact: true,
                      onPressed: _loading
                          ? null
                          : () => _pickAndTranslate(useDemoSample: true),
                    ),
                ],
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
                  child: Text(
                    _error!,
                    style: PlanoraTypography.bodySmall
                        .copyWith(color: PlanoraColors.danger),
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
      actions: [
        PlanoraButton(
          label: 'Close',
          variant: PlanoraButtonVariant.secondary,
          compact: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

// ============================================================================
// 3. Parse Link / Itinerary Text -> Geoapify Grounded Stops Modal
// ============================================================================

Future<int?> showParseLinkDialog(
  BuildContext context, {
  Trip? targetTrip,
  List<TripStop> existingStops = const [],
}) {
  return showDialog<int>(
    context: context,
    useRootNavigator: true,
    builder: (_) => _ParseLinkDialog(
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
  String? _error;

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
      setState(
        () => _error = 'Paste a travel URL or at least a few words of itinerary notes.',
      );
      return;
    }

    setState(() {
      _parsing = true;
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
      setState(() {
        _parsing = false;
        _error = e.toString();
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
              LucideIcons.link2,
              size: 17,
              color: PlanoraColors.accentInk,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Parse Travel Link / Notes',
              style: PlanoraTypography.headlineMedium,
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 560),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Paste a travel blog URL or itinerary text to extract stops with verified Geoapify map pins.',
                style: PlanoraTypography.bodySmall,
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('parse-link-url-input'),
                controller: _urlCtrl,
                decoration: const InputDecoration(
                  labelText: 'Travel Blog URL (Optional)',
                  hintText: 'https://example.com/kyoto-3-day-itinerary',
                  prefixIcon: Icon(LucideIcons.globe, size: 16),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('parse-link-text-input'),
                controller: _notesCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Or Paste Itinerary Notes',
                  hintText: 'e.g., Day 1: Tiong Bahru Market breakfast, National Gallery, Marina Barrage sunset...',
                ),
              ),
              const SizedBox(height: 12),
              PlanoraButton(
                key: const ValueKey('parse-link-extract-btn'),
                label: 'Extract & Ground Places',
                icon: LucideIcons.sparkles,
                variant: PlanoraButtonVariant.primary,
                fullWidth: true,
                isLoading: _parsing,
                onPressed: _parsing ? null : () => _runParse(effectiveTrip),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                PlanoraCard(
                  backgroundColor: PlanoraColors.dangerSoft,
                  borderColor: PlanoraColors.danger,
                  padding: const EdgeInsets.all(10),
                  child: Text(
                    _error!,
                    style: PlanoraTypography.bodySmall
                        .copyWith(color: PlanoraColors.danger),
                  ),
                ),
              ],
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
                        borderColor:
                            checked ? PlanoraColors.accent : PlanoraColors.border,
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
      actions: [
        PlanoraButton(
          label: 'Cancel',
          variant: PlanoraButtonVariant.ghost,
          compact: true,
          onPressed: () => Navigator.of(context).pop(null),
        ),
        if (_result != null && effectiveTrip != null)
          PlanoraButton(
            key: const ValueKey('parse-link-import-btn'),
            label: 'Add ${_selectedIndices.length} Stops',
            icon: LucideIcons.plus,
            variant: PlanoraButtonVariant.accent,
            compact: true,
            isLoading: _importing,
            onPressed: (_selectedIndices.isEmpty || _importing)
                ? null
                : () => _importSelected(effectiveTrip),
          ),
      ],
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
    WidgetsBinding.instance.addPostFrameCallback((_) => _evaluate());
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
            width: 34,
            height: 34,
            decoration: const BoxDecoration(
              color: PlanoraColors.ctaDark,
              borderRadius: PlanoraRadii.smBorder,
            ),
            child: const Icon(
              LucideIcons.gauge,
              size: 17,
              color: Colors.white,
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
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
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
