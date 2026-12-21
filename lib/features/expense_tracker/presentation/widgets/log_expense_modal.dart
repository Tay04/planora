import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/app_providers.dart';
import '../../../../core/network/planora_api_client.dart';
import '../../../../core/theme/planora_assets.dart';
import '../../../../core/theme/planora_colors.dart';
import '../../../../core/theme/planora_page_transitions.dart';
import '../../../../core/theme/planora_tokens.dart';
import '../../../../core/theme/planora_typography.dart';
import '../../../../core/utils/planora_image_picker.dart';
import '../../../../core/widgets/animated_navigation_arrow.dart';
import '../../../../core/widgets/animated_number_pop_in.dart';
import '../../../../core/widgets/error_shake.dart';
import '../../../../core/widgets/loading_button.dart';
import '../../../../core/widgets/planora_button.dart';
import '../../../../core/widgets/planora_image_source_sheet.dart';
import '../../../../core/widgets/planora_menu_dropdown.dart';
import '../../../../core/widgets/planora_pricing_row.dart';
import '../../../../core/widgets/planora_user_avatar.dart';
import '../../../plan_hub/domain/trip_models.dart';
import '../../domain/expense_models.dart';
import '../participants_screen.dart';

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
    case 'Other':
    default:
      return LucideIcons.wallet;
  }
}

/// Adaptive Log/Edit Expense Modal featuring:
/// - Outlined amount card with animated Menu Dropdown currency selector & live 24h FX preview
/// - 2-row unified category pill grid
/// - Nested [Navigator] so standalone [ParticipantsScreen] slides in/out with
///   Planora's 300ms 100%-opaque iOS Parallax transition inside the EXACT same
///   sheet/dialog height, width, top position, rounded corners, and dimmed
///   Expense backdrop.
/// - Date picker pill for `spentAt`
/// - Full 4x4 2-decimal calculator keypad (+, -, =, AC, Backspace)
class LogExpenseModal extends StatefulWidget {
  const LogExpenseModal({
    super.key,
    required this.trip,
    required this.currentUid,
    this.existing,
    this.initialLinkedStop,
    this.initialTitle,
    this.initialAmountInput,
    this.initialCurrency,
    this.initialCategory,
    this.initialSpentAt,
    this.initialReceiptUrl,
  });

  final Trip trip;
  final String currentUid;
  final ExpenseItem? existing;
  final TripStop? initialLinkedStop;
  final String? initialTitle;
  final String? initialAmountInput;
  final String? initialCurrency;
  final String? initialCategory;
  final DateTime? initialSpentAt;
  final String? initialReceiptUrl;

  @override
  State<LogExpenseModal> createState() => _LogExpenseModalHostState();
}

class _LogExpenseModalHostState extends State<LogExpenseModal> {
  final GlobalKey<NavigatorState> _sheetNavKey = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      key: const ValueKey('log-expense-modal-frame'),
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(PlanoraRadii.card),
      ),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          final innerNav = _sheetNavKey.currentState;
          if (innerNav != null && innerNav.canPop()) {
            innerNav.pop();
          } else {
            Navigator.of(context).pop(false);
          }
        },
        child: Navigator(
          key: _sheetNavKey,
          onGenerateRoute: (settings) {
            return PlanoraParallaxPageRoute<void>(
              settings: settings,
              builder: (_) => _LogExpenseFormPage(
                trip: widget.trip,
                currentUid: widget.currentUid,
                existing: widget.existing,
                initialLinkedStop: widget.initialLinkedStop,
                initialTitle: widget.initialTitle,
                initialAmountInput: widget.initialAmountInput,
                initialCurrency: widget.initialCurrency,
                initialCategory: widget.initialCategory,
                initialSpentAt: widget.initialSpentAt,
                initialReceiptUrl: widget.initialReceiptUrl,
                onCloseModal: (saved) {
                  if (mounted) Navigator.of(context).pop(saved);
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

class _LogExpenseFormPage extends ConsumerStatefulWidget {
  const _LogExpenseFormPage({
    required this.trip,
    required this.currentUid,
    required this.onCloseModal,
    this.existing,
    this.initialLinkedStop,
    this.initialTitle,
    this.initialAmountInput,
    this.initialCurrency,
    this.initialCategory,
    this.initialSpentAt,
    this.initialReceiptUrl,
  });

  final Trip trip;
  final String currentUid;
  final ValueChanged<bool> onCloseModal;
  final ExpenseItem? existing;
  final TripStop? initialLinkedStop;
  final String? initialTitle;
  final String? initialAmountInput;
  final String? initialCurrency;
  final String? initialCategory;
  final DateTime? initialSpentAt;
  final String? initialReceiptUrl;

  @override
  ConsumerState<_LogExpenseFormPage> createState() =>
      _LogExpenseFormPageState();
}

class _LogExpenseFormPageState extends ConsumerState<_LogExpenseFormPage> {
  late final TextEditingController _titleCtrl;
  late String _amountInput; // current operand, e.g. "0", "42.50"
  double? _pendingOperand;
  String? _pendingOp; // '+' | '-'
  late String _category;
  late String _currency;
  String? _paidBy;
  late ExpenseSplitMode _splitMode;
  late ExpenseVisibility _visibility;
  late Set<String> _participants;
  late DateTime _spentAt;
  String? _receiptUrl;
  PickedImageData? _pendingReceiptImage;
  bool _scanningReceipt = false;
  bool _receiptScanned = false;
  String? _receiptScanNotice;
  int _receiptAmountPopInToken = 0;
  String? _activityId;
  String? _activityName;
  String? _activityCategory;
  String? _activityDate;
  ReferencePriceSnapshot? _referenceSnapshot;
  final Map<String, TextEditingController> _exactControllers = {};
  final ScrollController _bodyScrollCtrl = ScrollController();
  bool _isSaving = false;
  bool _saveSuccess = false;
  String? _error;
  bool _amountHasError = false;
  int _amountShakeTrigger = 0;

  static const int _maxExpenseTitleLength = 120;

  String _clampExpenseTitle(String raw) {
    final trimmed = raw.trim();
    if (trimmed.length <= _maxExpenseTitleLength) return trimmed;
    return trimmed.substring(0, _maxExpenseTitleLength).trim();
  }

  Future<void> _openParticipantsScreen({
    String? initialError,
    bool shakeManual = false,
  }) async {
    FocusScope.of(context).unfocus();
    final initialManual = <String, String>{};
    for (final m in _orderedMembers()) {
      initialManual[m.uid] = _exactControllers[m.uid]?.text ?? '';
    }

    final result = await Navigator.of(context).push<ParticipantsSplitResult>(
      PlanoraParallaxPageRoute<ParticipantsSplitResult>(
        builder: (_) => ParticipantsScreen(
          trip: widget.trip,
          currentUid: widget.currentUid,
          currency: _currency,
          amountMinor: _amountMinor,
          formattedTotalDisplay: _formattedExpressionDisplay,
          initialSplitMode: _splitMode,
          initialVisibility: _visibility,
          initialPaidBy: _paidBy,
          initialParticipants: Set<String>.from(_participants),
          initialManualAmountsByUid: initialManual,
          initialError: initialError,
          initialShakeManual: shakeManual,
          inModalSheet: true,
        ),
      ),
    );

    if (result == null || !mounted) return;
    setState(() {
      _splitMode = result.splitMode;
      _visibility = result.visibility;
      _paidBy = result.paidBy;
      _participants = Set<String>.from(result.participants);
      for (final entry in result.manualAmountsByUid.entries) {
        final ctrl = _exactControllers.putIfAbsent(
          entry.key,
          () => TextEditingController(),
        );
        ctrl.text = entry.value;
      }
      _error = null;
    });
  }

  String _friendlySaveExpenseError(Object err) {
    final lower = err.toString().toLowerCase();
    if (lower.contains('permission-denied') ||
        lower.contains('insufficient permissions')) {
      return 'Unable to save this expense due to trip permissions. Your details and receipt are preserved — please tap Save Expense to retry.';
    }
    if (lower.contains('network') ||
        lower.contains('unavailable') ||
        lower.contains('timeout') ||
        lower.contains('socketexception')) {
      return 'Network issue while saving expense. Your details and receipt are preserved — please tap Save Expense to retry.';
    }
    return 'Could not save expense right now. Your details are preserved — please tap Save Expense to retry.';
  }

  String get _recordingCurrency => widget.trip.ledgerConfig.baseCurrency;
  String get _settlementCurrency => widget.trip.ledgerConfig.settlementCurrency;

  DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  DateTime? get _minTripDate => widget.trip.isFlexible
      ? null
      : (widget.trip.startDate != null
          ? _dateOnly(widget.trip.startDate!)
          : null);

  DateTime? get _maxTripDate {
    if (widget.trip.isFlexible) return null;
    if (widget.trip.endDate != null) return _dateOnly(widget.trip.endDate!);
    if (widget.trip.startDate != null) {
      return _dateOnly(
        widget.trip.startDate!.add(Duration(days: widget.trip.totalDays - 1)),
      );
    }
    return null;
  }

  DateTime? get _minAllowedPaymentDate => _minTripDate;

  bool _isWithinTripBounds(DateTime dt) {
    final d = _dateOnly(dt);
    final minD = _minAllowedPaymentDate;
    final maxD = _maxTripDate;
    if (minD != null && d.isBefore(minD)) return false;
    if (maxD != null && d.isAfter(maxD)) return false;
    return true;
  }

  DateTime _clampToTripBounds(DateTime dt) {
    final d = _dateOnly(dt);
    final minD = _minAllowedPaymentDate;
    final maxD = _maxTripDate;
    if (minD != null && d.isBefore(minD)) {
      return DateTime(minD.year, minD.month, minD.day, dt.hour, dt.minute);
    }
    if (maxD != null && d.isAfter(maxD)) {
      return DateTime(maxD.year, maxD.month, maxD.day, dt.hour, dt.minute);
    }
    return dt;
  }

  DateTime? _scheduledDateForStop(TripStop stop) {
    if (widget.trip.isFlexible ||
        widget.trip.startDate == null ||
        stop.dayIndex < 1) {
      return null;
    }
    return widget.trip.startDate!.add(Duration(days: stop.dayIndex - 1));
  }

  String _tripDateBoundsError() {
    final minD = _minAllowedPaymentDate;
    final maxD = _maxTripDate;
    if (minD != null && maxD != null) {
      return 'Expense date must be between ${DateFormat('MMM d, yyyy').format(minD)} and ${DateFormat('MMM d, yyyy').format(maxD)}.';
    }
    return 'Selected expense date is outside the allowed date range.';
  }

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final linked = e == null ? widget.initialLinkedStop : null;
    final linkedStopDate =
        linked != null ? _scheduledDateForStop(linked) : null;
    final linkedLocalCurrency = (linked?.pricing?.currency != null &&
            linked!.pricing!.currency!.trim().length >= 3)
        ? linked.pricing!.currency!.trim().toUpperCase()
        : null;
    final linkedExpenseCat = linked != null
        ? mapStopCategoryToExpenseCategory(linked.category)
        : null;

    _titleCtrl = TextEditingController(
      text: e?.title ?? widget.initialTitle ?? linked?.title ?? '',
    );
    // Actual Amount NEVER auto-fills from Reference Price (always defaults to '0' on new log)
    _amountInput = e != null
        ? (e.amountMinor / 100.0).toStringAsFixed(2)
        : (widget.initialAmountInput ?? '0');
    _category = normalizeExpenseCategory(
      e?.category ?? widget.initialCategory ?? linkedExpenseCat ?? 'Food',
    );
    _currency = e?.currency ??
        widget.initialCurrency ??
        linkedLocalCurrency ??
        _recordingCurrency;
    final isSoloTrip = widget.trip.isSoloTrip;
    _paidBy = e?.paidBy ?? widget.currentUid;
    _splitMode = e?.splitMode ??
        (isSoloTrip ? ExpenseSplitMode.personal : ExpenseSplitMode.equal);
    _visibility = e?.visibility ??
        (isSoloTrip ? ExpenseVisibility.private : ExpenseVisibility.group);

    _activityId = e?.activityId ?? linked?.id;
    _activityName = e?.activityName ?? linked?.title;
    _activityCategory = e?.activityCategory ?? linkedExpenseCat;
    _activityDate = e?.activityDate ??
        (linkedStopDate != null
            ? DateFormat('yyyy-MM-dd').format(linkedStopDate)
            : null);
    _referenceSnapshot =
        e?.referencePriceSnapshot ?? linked?.pricing?.toReferenceSnapshot();

    final rawInitialDate =
        e?.effectivePaymentDate ?? widget.initialSpentAt ?? linkedStopDate;
    _spentAt = _clampToTripBounds(rawInitialDate ?? DateTime.now());
    _receiptUrl = e?.receiptUrl ?? widget.initialReceiptUrl;
    _participants = Set<String>.from(
      e?.participants ??
          (widget.trip.memberIds.isNotEmpty
              ? widget.trip.memberIds
              : [widget.currentUid]),
    );

    for (final uid in widget.trip.memberIds) {
      final storedShare = e?.shares[uid] ?? 0;
      int initialRecordingShare = storedShare;
      if (e != null &&
          storedShare > 0 &&
          e.baseAmountMinor > 0 &&
          e.currency.toUpperCase() !=
              (e.settlementCurrency ?? _settlementCurrency).toUpperCase()) {
        initialRecordingShare =
            ((storedShare / e.baseAmountMinor) * e.amountMinor).round();
      }
      _exactControllers[uid] = TextEditingController(
        text: initialRecordingShare > 0
            ? (initialRecordingShare / 100.0).toStringAsFixed(2)
            : '',
      );
    }
    _reconcilePayerForSelection();
  }

  @override
  void didUpdateWidget(covariant _LogExpenseFormPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trip.id != widget.trip.id ||
        oldWidget.trip.startDate != widget.trip.startDate ||
        oldWidget.trip.endDate != widget.trip.endDate) {
      _spentAt = _clampToTripBounds(_spentAt);
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyScrollCtrl.dispose();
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
      _amountHasError = false;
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
    final minDate = _minAllowedPaymentDate ?? DateTime(2020);
    final maxDate = _maxTripDate ?? DateTime(2035);
    final safeInitial = _clampToTripBounds(_spentAt);
    final picked = await showDatePicker(
      context: context,
      initialDate: _dateOnly(safeInitial),
      firstDate: minDate,
      lastDate: maxDate,
      helpText: _minTripDate != null && _maxTripDate != null
          ? 'Trip dates: ${DateFormat('MMM d').format(_minTripDate!)} – ${DateFormat('MMM d, yyyy').format(_maxTripDate!)}'
          : null,
    );
    if (picked != null && mounted) {
      if (!_isWithinTripBounds(picked)) {
        setState(() => _error = _tripDateBoundsError());
        return;
      }
      setState(() {
        _error = null;
        _spentAt = DateTime(
          picked.year,
          picked.month,
          picked.day,
          _spentAt.hour,
          _spentAt.minute,
        );
      });
    }
  }

  Future<void> _openLinkPlacePicker(List<TripStop> stops) async {
    final ordered = List<TripStop>.from(stops)
      ..sort((a, b) {
        final da = a.dayIndex == 0 ? 999 : a.dayIndex;
        final db = b.dayIndex == 0 ? 999 : b.dayIndex;
        if (da != db) return da.compareTo(db);
        return a.orderRank.compareTo(b.orderRank);
      });

    final chosen = await showModalBottomSheet<({bool clear, TripStop? stop})>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: PlanoraColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.68,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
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
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Link to Place (Optional)',
                            style: PlanoraTypography.headlineMedium.copyWith(
                              fontSize: 17,
                            ),
                          ),
                          Text(
                            'Connect this expense to an activity in your trip plan',
                            style: PlanoraTypography.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(12),
                  children: [
                    ListTile(
                      key: const ValueKey('link-place-none'),
                      shape: RoundedRectangleBorder(
                        borderRadius: PlanoraRadii.mdBorder,
                      ),
                      leading: const Icon(
                        LucideIcons.circleOff,
                        size: 18,
                        color: PlanoraColors.inkMuted,
                      ),
                      title: Text(
                        'No linked place (General expense)',
                        style: PlanoraTypography.titleSmall,
                      ),
                      trailing: _activityId == null
                          ? const Icon(
                              LucideIcons.check,
                              size: 16,
                              color: PlanoraColors.accentInk,
                            )
                          : null,
                      onTap: () => Navigator.of(ctx).pop((clear: true, stop: null)),
                    ),
                    ...ordered.map((stop) {
                      final selected = _activityId == stop.id;
                      final dayLabel = stop.dayIndex > 0
                          ? 'Day ${stop.dayIndex}'
                          : 'Unscheduled';
                      final refLabel = stop.pricing?.displayLabel;
                      return ListTile(
                        key: ValueKey('link-place-option-${stop.id}'),
                        shape: RoundedRectangleBorder(
                          borderRadius: PlanoraRadii.mdBorder,
                        ),
                        selected: selected,
                        selectedTileColor: PlanoraColors.accentSoft,
                        leading: const Icon(
                          LucideIcons.mapPin,
                          size: 17,
                          color: PlanoraColors.accentInk,
                        ),
                        title: Text(
                          stop.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PlanoraTypography.titleSmall,
                        ),
                        subtitle: Text(
                          refLabel != null
                              ? '$dayLabel · ${stop.category} · $refLabel'
                              : '$dayLabel · ${stop.category}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: PlanoraTypography.bodySmall.copyWith(
                            fontSize: 11.5,
                          ),
                        ),
                        trailing: selected
                            ? const Icon(
                                LucideIcons.check,
                                size: 16,
                                color: PlanoraColors.accentInk,
                              )
                            : null,
                        onTap: () =>
                            Navigator.of(ctx).pop((clear: false, stop: stop)),
                      );
                    }),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (chosen == null || !mounted) return;
    if (chosen.clear) {
      setState(() {
        _activityId = null;
        _activityName = null;
        _activityCategory = null;
        _activityDate = null;
        _referenceSnapshot = null;
      });
      return;
    }
    final stop = chosen.stop;
    if (stop == null) return;
    final stopDate = _scheduledDateForStop(stop);
    final mappedCat = mapStopCategoryToExpenseCategory(stop.category);
    setState(() {
      _activityId = stop.id;
      _activityName = stop.title;
      _activityCategory = mappedCat;
      _activityDate = stopDate != null
          ? DateFormat('yyyy-MM-dd').format(stopDate)
          : null;
      _referenceSnapshot = stop.pricing?.toReferenceSnapshot();
      if (_titleCtrl.text.trim().isEmpty) {
        _titleCtrl.text = stop.title;
      }
      _category = mappedCat;
      if (stop.pricing?.currency != null &&
          stop.pricing!.currency!.trim().length >= 3 &&
          widget.existing == null) {
        final localCur = stop.pricing!.currency!.trim().toUpperCase();
        if (kExpenseCurrencies.contains(localCur)) {
          _currency = localCur;
        }
      }
    });
  }

  /// Ordered list of trip members (always has at least the current user).
  List<TripMember> _orderedMembers() {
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
    return members;
  }

  /// Checked participant UIDs in deterministic display order.
  List<String> _checkedParticipantsOrdered() {
    return _orderedMembers()
        .map((m) => m.uid)
        .where(_participants.contains)
        .toList();
  }

  /// Ensures Payer is always a checked member (auto-switching to the first
  /// checked member when the current Payer is unchecked, or clearing Payer
  /// when no members are checked).
  void _reconcilePayerForSelection() {
    if (_splitMode == ExpenseSplitMode.personal) return;
    final checked = _checkedParticipantsOrdered();
    if (checked.isEmpty) {
      _paidBy = null;
      return;
    }
    if (_paidBy == null || !_participants.contains(_paidBy)) {
      _paidBy = checked.first;
    }
  }

  /// Unified validation for Equal, Manual, and Personal split modes.
  /// Enforced both in the Participants UI and before Firestore writes.
  ({
    bool valid,
    bool hasEnoughParticipants,
    bool hasValidPayer,
    bool manualValid,
    bool manualHasNegative,
    int manualSumMinor,
    Map<String, int> manualRecordingShares,
    String? errorMessage,
  }) _validateSplitState() {
    if (_splitMode == ExpenseSplitMode.personal) {
      return (
        valid: true,
        hasEnoughParticipants: true,
        hasValidPayer: true,
        manualValid: true,
        manualHasNegative: false,
        manualSumMinor: _amountMinor,
        manualRecordingShares: {widget.currentUid: _amountMinor},
        errorMessage: null,
      );
    }

    final checked = _checkedParticipantsOrdered();
    final hasEnough = checked.length >= 2;
    final hasPayer = _paidBy != null && checked.contains(_paidBy);

    if (_splitMode == ExpenseSplitMode.equal) {
      String? msg;
      if (!hasEnough) {
        msg = 'Select at least 2 participants to split the expense.';
      } else if (!hasPayer) {
        msg = 'Select a payer among the checked participants.';
      }
      return (
        valid: hasEnough && hasPayer,
        hasEnoughParticipants: hasEnough,
        hasValidPayer: hasPayer,
        manualValid: true,
        manualHasNegative: false,
        manualSumMinor: _amountMinor,
        manualRecordingShares: const {},
        errorMessage: msg,
      );
    }

    final eval = _evaluateManualShares(checked);
    String? msg;
    if (!hasEnough) {
      msg = 'Select at least 2 participants to split the expense.';
    } else if (!hasPayer) {
      msg = 'Select a payer among the checked participants.';
    } else if (eval.hasNegative) {
      msg = 'Manual share amounts cannot be negative.';
    } else if (!eval.valid) {
      msg =
          'Manual shares must sum to ${ExpenseMath.formatMinor(_amountMinor, _currency)}.';
    }
    return (
      valid: hasEnough && hasPayer && eval.valid,
      hasEnoughParticipants: hasEnough,
      hasValidPayer: hasPayer,
      manualValid: eval.valid,
      manualHasNegative: eval.hasNegative,
      manualSumMinor: eval.sumMinor,
      manualRecordingShares: eval.recordingShares,
      errorMessage: msg,
    );
  }

  /// Parses manual split entries in the active Recording Currency (`_currency`)
  /// and validates non-negativity and exact sum against `_amountMinor`.
  ({
    bool valid,
    bool hasNegative,
    int sumMinor,
    Map<String, int> recordingShares,
  }) _evaluateManualShares(List<String> participants) {
    final map = <String, int>{};
    var sum = 0;
    var hasNegative = false;
    for (final uid in participants) {
      final raw = _exactControllers[uid]?.text.trim() ?? '';
      if (raw.isEmpty) {
        map[uid] = 0;
        continue;
      }
      final parsed = double.tryParse(raw.replaceAll(',', ''));
      if (parsed == null || parsed.isNaN || parsed.isInfinite || parsed < 0) {
        hasNegative = true;
        map[uid] = -1;
        continue;
      }
      final minor = (parsed * 100).round();
      map[uid] = minor;
      sum += minor;
    }
    final valid =
        !hasNegative && _amountMinor > 0 && ExpenseMath.validateExactShares(_amountMinor, map);
    return (
      valid: valid,
      hasNegative: hasNegative,
      sumMinor: sum,
      recordingShares: map,
    );
  }

  /// Converts validated Recording Currency manual shares into Settlement Currency
  /// using a single [fxRate] with remainder-cent reconciliation so the converted
  /// shares always sum exactly to [settledAmountMinor].
  Map<String, int> _convertManualSharesToSettlement({
    required List<String> participants,
    required Map<String, int> recordingShares,
    required double fxRate,
    required int settledAmountMinor,
  }) {
    final converted = <String, int>{};
    var sumConverted = 0;
    for (final uid in participants) {
      final recMinor = recordingShares[uid] ?? 0;
      final settled = ExpenseMath.convertMinor(recMinor, fxRate);
      converted[uid] = settled;
      sumConverted += settled;
    }
    final diff = settledAmountMinor - sumConverted;
    if (diff != 0 && participants.isNotEmpty) {
      final targetUid = participants.reduce(
        (a, b) => (converted[a] ?? 0) >= (converted[b] ?? 0) ? a : b,
      );
      converted[targetUid] = (converted[targetUid] ?? 0) + diff;
    }
    return converted;
  }

  Future<void> _pickAndScanReceipt() async {
    if (_isSaving || _scanningReceipt) return;
    setState(() {
      _error = null;
      _receiptScanNotice = null;
    });
    try {
      final picked = await showPlanoraImageSourceSheet(
        context,
        title: 'Scan Receipt',
        subtitle: 'Choose a receipt photo or take one to auto-fill details.',
      );
      if (picked == null || !mounted) return;
      // Show receipt photo preview immediately before AI scanning.
      setState(() {
        _pendingReceiptImage = picked;
        _receiptScanned = false;
        _receiptScanNotice = null;
        _error = null;
      });
      await _analyzePendingReceipt(picked);
    } on PlanoraCameraException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _analyzePendingReceipt(PickedImageData photo) async {
    if (!mounted) return;
    setState(() {
      _scanningReceipt = true;
      _receiptScanNotice = null;
    });
    try {
      final scanned = await ref.read(phase4ToolsRepositoryProvider).scanReceipt(
            photo,
            defaultCurrency: _currency,
          );
      if (!mounted || _pendingReceiptImage != photo) return;

      final cleanMerchant = scanned.merchant.trim();
      final cleanNotes = scanned.notes.trim();
      String composedNote = '';
      if (cleanMerchant.isNotEmpty &&
          cleanNotes.isNotEmpty &&
          cleanNotes.toLowerCase() != cleanMerchant.toLowerCase()) {
        final combined = '$cleanMerchant · $cleanNotes';
        composedNote = combined.length <= _maxExpenseTitleLength
            ? combined
            : _clampExpenseTitle(cleanMerchant);
      } else if (cleanMerchant.isNotEmpty) {
        composedNote = _clampExpenseTitle(cleanMerchant);
      } else if (cleanNotes.isNotEmpty) {
        composedNote = _clampExpenseTitle(cleanNotes);
      }

      DateTime? detectedDate;
      String? dateNotice;
      if (scanned.dateYmd != null && scanned.dateYmd!.isNotEmpty) {
        final parsed = DateTime.tryParse(scanned.dateYmd!);
        if (parsed != null) {
          final d = _dateOnly(parsed);
          final minTrip = _minTripDate;
          final maxTrip = _maxTripDate;
          if ((minTrip != null && d.isBefore(minTrip)) ||
              (maxTrip != null && d.isAfter(maxTrip))) {
            dateNotice =
                'Receipt date (${DateFormat('MMM d, yyyy').format(d)}) is outside this trip\'s dates. Please confirm the expense date.';
          } else {
            detectedDate = parsed;
          }
        }
      }

      final previousAmountDisplay = _formattedExpressionDisplay;
      setState(() {
        if (composedNote.isNotEmpty) {
          _titleCtrl.text = composedNote;
        }
        if (scanned.amountMinor > 0) {
          _amountInput = scanned.formattedMajorInput;
          _pendingOperand = null;
          _pendingOp = null;
          _amountHasError = false;
          if (_formattedExpressionDisplay != previousAmountDisplay) {
            _receiptAmountPopInToken++;
          }
        }
        final detCur = scanned.currency.trim().toUpperCase();
        if (kExpenseCurrencies.contains(detCur)) {
          _currency = detCur;
        }
        final normalizedCat = normalizeExpenseCategory(scanned.category);
        if (kExpenseCategories.contains(normalizedCat)) {
          _category = normalizedCat;
        }
        if (detectedDate != null) {
          _spentAt = detectedDate;
        }
        if (scanned.receiptUrl != null && scanned.receiptUrl!.trim().isNotEmpty) {
          _receiptUrl = scanned.receiptUrl!.trim();
        }
        _scanningReceipt = false;
        _receiptScanned = true;
        _receiptScanNotice = dateNotice;
        _error = null;
      });
    } catch (_) {
      if (!mounted || _pendingReceiptImage != photo) return;
      setState(() {
        _scanningReceipt = false;
        _receiptScanned = false;
        _receiptScanNotice =
            'Could not read receipt automatically. Enter details manually or retry.';
      });
    }
  }

  void _openFullScreenReceiptPreview() {
    final bytes = _pendingReceiptImage?.bytes;
    final url = _receiptUrl?.trim();
    if (bytes == null && (url == null || url.isEmpty)) return;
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
                        'Receipt Photo',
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
                    child: bytes != null
                        ? Image.memory(bytes, fit: BoxFit.contain)
                        : Image.network(
                            url!,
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

  Future<void> _save(
    double? strictFxRateToSettlement,
    String? fxRateTimestamp,
  ) async {
    if (_isSaving || _scanningReceipt) return;
    _evaluatePending();
    final rawTitle = _titleCtrl.text.trim();
    final title = _clampExpenseTitle(rawTitle.isEmpty ? _category : rawTitle);
    final amountMinor = _amountMinor;

    if (amountMinor <= 0) {
      setState(() {
        _error = 'Enter an amount greater than 0 using the keypad.';
        _amountHasError = true;
        _amountShakeTrigger++;
      });
      return;
    }

    if (!_isWithinTripBounds(_spentAt)) {
      setState(() => _error = _tripDateBoundsError());
      return;
    }

    final needsFx =
        _currency.toUpperCase() != _settlementCurrency.toUpperCase();
    if (needsFx && (strictFxRateToSettlement == null || strictFxRateToSettlement <= 0)) {
      setState(() {
        _error =
            'Exchange rate unavailable for $_currency to $_settlementCurrency. Please retry.';
      });
      return;
    }

    final effectiveFxRate = needsFx ? strictFxRateToSettlement! : 1.0;
    final settledAmountMinor =
        ExpenseMath.convertMinor(amountMinor, effectiveFxRate);
    final effectiveVisibility = _splitMode == ExpenseSplitMode.personal
        ? ExpenseVisibility.private
        : _visibility;

    final List<String> participants;
    final Map<String, int> shares;

    // Re-validate split rules right before persisting so invalid splits
    // (fewer than 2 participants, unchecked payer, or invalid manual sum)
    // can never be written to Firestore.
    _reconcilePayerForSelection();
    final splitValidation = _validateSplitState();
    if (!splitValidation.valid) {
      final msg = splitValidation.errorMessage ??
          'Select at least 2 participants to split the expense.';
      setState(() => _error = msg);
      await _openParticipantsScreen(
        initialError: msg,
        shakeManual: _splitMode == ExpenseSplitMode.exact,
      );
      return;
    }

    if (_splitMode == ExpenseSplitMode.personal) {
      participants = [widget.currentUid];
      shares = {widget.currentUid: settledAmountMinor};
    } else if (_splitMode == ExpenseSplitMode.equal) {
      participants = _checkedParticipantsOrdered();
      shares = ExpenseMath.computeEqualShares(settledAmountMinor, participants);
    } else {
      participants = _checkedParticipantsOrdered();
      shares = needsFx
          ? _convertManualSharesToSettlement(
              participants: participants,
              recordingShares: splitValidation.manualRecordingShares,
              fxRate: effectiveFxRate,
              settledAmountMinor: settledAmountMinor,
            )
          : splitValidation.manualRecordingShares;
    }

    setState(() {
      _isSaving = true;
      _error = null;
    });

    try {
      // Upload newly attached receipt photo to Cloudinary only when saving Expense.
      String? effectiveReceiptUrl = _receiptUrl;
      if (_pendingReceiptImage != null) {
        try {
          effectiveReceiptUrl = await ref
              .read(phase4ToolsRepositoryProvider)
              .uploadImageStrict(_pendingReceiptImage!, folder: 'receipts');
          if (!mounted) return;
          _receiptUrl = effectiveReceiptUrl;
          _pendingReceiptImage = null;
        } on ApiException catch (e) {
          if (!mounted) return;
          setState(() {
            _isSaving = false;
            _error = '${e.message} Tap Save Expense to retry.';
          });
          return;
        } catch (_) {
          if (!mounted) return;
          setState(() {
            _isSaving = false;
            _error =
                'Unable to upload receipt photo right now. Your details are kept — please tap Save Expense to retry.';
          });
          return;
        }
      }

      final repo = ref.read(expenseRepositoryProvider);
      final item = ExpenseItem(
        id: widget.existing?.id ?? '',
        title: title,
        category: normalizeExpenseCategory(_category),
        amountMinor: amountMinor,
        currency: _currency,
        baseAmountMinor: settledAmountMinor,
        settlementCurrency: _settlementCurrency,
        fxRateUsed: effectiveFxRate,
        fxRateTimestamp: fxRateTimestamp ?? DateTime.now().toUtc().toIso8601String(),
        paidBy: _splitMode == ExpenseSplitMode.personal
            ? widget.currentUid
            : (_paidBy ?? widget.currentUid),
        splitMode: _splitMode,
        participants: participants,
        shares: shares,
        visibility: effectiveVisibility,
        spentAt: _spentAt,
        receiptUrl: effectiveReceiptUrl,
        createdBy: widget.existing?.createdBy ?? widget.currentUid,
        activityId: _activityId,
        activityName: _activityName,
        activityCategory: _activityCategory,
        activityDate: _activityDate,
        actualPaymentDate: _spentAt,
        referencePriceSnapshot: _referenceSnapshot,
      );

      if (widget.existing == null) {
        await repo.addExpense(widget.trip.id, item);
      } else {
        await repo.updateExpense(widget.trip.id, widget.existing!, item);
      }
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _saveSuccess = true;
      });
      await showBriefButtonSuccessBeat(context);
      if (mounted) widget.onCloseModal(true);
    } catch (e, st) {
      debugPrint('[LogExpenseModal] Save expense failed: $e\n$st');
      if (mounted) {
        setState(() {
          _error = _friendlySaveExpenseError(e);
          _isSaving = false;
          _saveSuccess = false;
        });
      }
    }
  }

  String _participantsSummaryLabel() {
    final members = widget.trip.members;
    if (_splitMode == ExpenseSplitMode.personal) {
      return 'Personal · Private';
    }
    final payerLabel = _paidBy == null
        ? 'No payer'
        : (_paidBy == widget.currentUid
            ? 'Paid by Me'
            : 'Paid by ${(members[_paidBy]?.name ?? 'Member').split(' ').first}');
    final count = _checkedParticipantsOrdered().length;
    final modeText =
        _splitMode == ExpenseSplitMode.exact ? 'Manual ($count)' : '$count split';
    return '$payerLabel · $modeText';
  }

  @override
  Widget build(BuildContext context) {
    final needsFx =
        _currency.toUpperCase() != _settlementCurrency.toUpperCase();
    final fxAsync = ref.watch(fxRatesProvider(_settlementCurrency));
    final fxBundle = fxAsync.value;
    final double? strictFxRate =
        needsFx ? fxBundle?.strictRateToBase(_currency) : 1.0;
    final bool fxLoading = needsFx && fxAsync.isLoading && strictFxRate == null;
    final bool fxUnavailable = needsFx && !fxLoading && strictFxRate == null;
    final settledAmountMinor = strictFxRate != null
        ? ExpenseMath.convertMinor(_amountMinor, strictFxRate)
        : 0;
    final isEdit = widget.existing != null;
    final currencyList = kExpenseCurrencies.contains(_currency)
        ? kExpenseCurrencies
        : [_currency, ...kExpenseCurrencies];
    final symbol = currencySymbolFor(_currency);

    return Material(
      key: const ValueKey('log-expense-page'),
      color: PlanoraColors.canvas,
      child: Column(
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
                  onPressed: () => widget.onCloseModal(false),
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
                  onTap: () => widget.onCloseModal(false),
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

          // ── Main Content: Unified Scrollable Expense Form ──
          Expanded(
            child: SingleChildScrollView(
                controller: _bodyScrollCtrl,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ── Top Inputs: Outlined Amount Box + Note Pill + Receipt Preview ──
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Large Soft Sky-Blue Amount Card (shakes only on invalid <= 0 submit)
                          ErrorShake(
                              key: const ValueKey('log-expense-amount-shake'),
                              trigger: _amountShakeTrigger,
                              child: Container(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 10, 16, 14),
                                decoration: BoxDecoration(
                                  color: _amountHasError
                                      ? PlanoraColors.dangerSoft
                                      : PlanoraColors.accentSoft,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: _amountHasError
                                        ? PlanoraColors.danger
                                        : PlanoraColors.accentBorder,
                                    width: 1.4,
                                  ),
                                ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  PlanoraMenuDropdown<String>(
                                    key: const ValueKey(
                                      'log-expense-currency-dropdown',
                                    ),
                                    menuKey: const ValueKey(
                                      'log-expense-currency-menu',
                                    ),
                                    value: _currency,
                                    menuAlignRight: false,
                                    menuMinWidth: 236,
                                    menuMaxWidth: 280,
                                    menuMaxHeight: 340,
                                    triggerBackgroundColor: Colors.transparent,
                                    triggerBorderColor: null,
                                    triggerPadding: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                      vertical: 3,
                                    ),
                                    triggerBorderRadius: PlanoraRadii.smBorder,
                                    triggerIconColor:
                                        PlanoraColors.inkSecondary,
                                    triggerTextStyle:
                                        PlanoraTypography.bodySmall.copyWith(
                                      color: PlanoraColors.inkSecondary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    items: currencyList.map((code) {
                                      final name = kCurrencyNames[code] ?? code;
                                      return PlanoraMenuDropdownItem<String>(
                                        itemKey: ValueKey(
                                          'log-expense-currency-$code',
                                        ),
                                        value: code,
                                        label: '$name ($code)',
                                      );
                                    }).toList(),
                                    onChanged: (v) {
                                      setState(() {
                                        _currency = v;
                                        _error = null;
                                      });
                                    },
                                  ),
                                  const SizedBox(height: 6),
                                  if (_referenceSnapshot != null) ...[
                                    Container(
                                      key: const ValueKey(
                                        'log-expense-reference-banner',
                                      ),
                                      margin: const EdgeInsets.only(bottom: 8),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: PlanoraColors.surface,
                                        borderRadius: PlanoraRadii.smBorder,
                                        border: Border.all(
                                          color: PlanoraColors.accentBorder,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            _referenceSnapshot!.isFree
                                                ? LucideIcons.badgeCheck
                                                : LucideIcons.tag,
                                            size: 13,
                                            color: _referenceSnapshot!.isFree
                                                ? PlanoraColors.sageInk
                                                : PlanoraColors.accentInk,
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              'Reference: ${_referenceSnapshot!.displayLabel} · Enter actual paid',
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: PlanoraTypography.bodySmall
                                                  .copyWith(
                                                fontSize: 11.5,
                                                color:
                                                    PlanoraColors.inkSecondary,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.baseline,
                                    textBaseline: TextBaseline.alphabetic,
                                    children: [
                                      Text(
                                        symbol,
                                        key: const ValueKey(
                                          'log-expense-currency-symbol',
                                        ),
                                        style: PlanoraTypography.headlineLarge
                                            .copyWith(
                                          fontSize: 28,
                                          color: PlanoraColors.inkPrimary,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: AnimatedNumberPopIn(
                                          key: const ValueKey(
                                            'log-expense-amount-number',
                                          ),
                                          value: _formattedExpressionDisplay,
                                          triggerToken:
                                              _receiptAmountPopInToken,
                                          alignment: Alignment.centerLeft,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: PlanoraTypography.displayHero
                                              .copyWith(
                                            fontSize: 34,
                                            color: PlanoraColors.inkPrimary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (needsFx) ...[
                                    const SizedBox(height: 6),
                                    if (fxLoading)
                                      Row(
                                        children: [
                                          const SizedBox(
                                            width: 12,
                                            height: 12,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 1.8,
                                              color: PlanoraColors.accentInk,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              'Fetching live rate ($_currency → $_settlementCurrency)...',
                                              style: PlanoraTypography.monoTag
                                                  .copyWith(
                                                color: PlanoraColors.accentInk,
                                              ),
                                            ),
                                          ),
                                        ],
                                      )
                                    else if (fxUnavailable)
                                      Row(
                                        key: const ValueKey(
                                          'fx-unavailable-banner',
                                        ),
                                        children: [
                                          Expanded(
                                            child: Text(
                                              'Exchange rate unavailable ($_currency → $_settlementCurrency).',
                                              style: PlanoraTypography.bodySmall
                                                  .copyWith(
                                                color: PlanoraColors.danger,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          InkWell(
                                            key: const ValueKey('fx-retry-btn'),
                                            borderRadius:
                                                PlanoraRadii.pillBorder,
                                            onTap: () => ref.invalidate(
                                              fxRatesProvider(
                                                _settlementCurrency,
                                              ),
                                            ),
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 4,
                                              ),
                                              decoration: BoxDecoration(
                                                color: PlanoraColors.surface,
                                                borderRadius:
                                                    PlanoraRadii.pillBorder,
                                                border: Border.all(
                                                  color: PlanoraColors.danger,
                                                ),
                                              ),
                                              child: Text(
                                                'Retry',
                                                style: PlanoraTypography
                                                    .labelLarge
                                                    .copyWith(
                                                  fontSize: 11.5,
                                                  color: PlanoraColors.danger,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      )
                                    else if (strictFxRate != null)
                                      Text(
                                        '≈ ${ExpenseMath.formatMinor(settledAmountMinor, _settlementCurrency)}  (1 $_currency = ${strictFxRate.toStringAsFixed(4)} $_settlementCurrency)',
                                        key: const ValueKey('fx-preview-text'),
                                        style: PlanoraTypography.monoTag
                                            .copyWith(
                                          color: PlanoraColors.accentInk,
                                        ),
                                      ),
                                  ],
                                ],
                              ),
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
                                      maxLength: _maxExpenseTitleLength,
                                      maxLengthEnforcement:
                                          MaxLengthEnforcement.enforced,
                                      buildCounter: (
                                        _, {
                                        required currentLength,
                                        required isFocused,
                                        required maxLength,
                                      }) =>
                                          null,
                                      style:
                                          PlanoraTypography.bodyMedium.copyWith(
                                        color: PlanoraColors.inkPrimary,
                                      ),
                                      decoration: InputDecoration(
                                        filled: false,
                                        isDense: true,
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                          vertical: 10,
                                        ),
                                        hintText: 'Add a note',
                                        hintStyle: PlanoraTypography.bodyMedium
                                            .copyWith(
                                          color: PlanoraColors.inkMuted,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Tooltip(
                                    message: (_pendingReceiptImage != null ||
                                            (_receiptUrl != null &&
                                                _receiptUrl!.isNotEmpty))
                                        ? 'Receipt attached · Replace photo'
                                        : 'Scan receipt photo',
                                    child: InkWell(
                                      key: const ValueKey(
                                        'log-expense-scan-receipt-btn',
                                      ),
                                      borderRadius: PlanoraRadii.pillBorder,
                                      onTap: (_isSaving || _scanningReceipt)
                                          ? null
                                          : _pickAndScanReceipt,
                                      child: Container(
                                        width: 34,
                                        height: 34,
                                        decoration: BoxDecoration(
                                          color: (_pendingReceiptImage !=
                                                      null ||
                                                  (_receiptUrl != null &&
                                                      _receiptUrl!.isNotEmpty))
                                              ? PlanoraColors.accentSoft
                                              : PlanoraColors.surfaceSecondary,
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          LucideIcons.imagePlus,
                                          size: 16,
                                          color: (_pendingReceiptImage !=
                                                      null ||
                                                  (_receiptUrl != null &&
                                                      _receiptUrl!.isNotEmpty))
                                              ? PlanoraColors.accentInk
                                              : PlanoraColors.inkSecondary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (_pendingReceiptImage != null ||
                                (_receiptUrl != null &&
                                    _receiptUrl!.trim().isNotEmpty)) ...[
                              const SizedBox(height: 8),
                              Container(
                                key: const ValueKey(
                                  'log-expense-receipt-preview',
                                ),
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: PlanoraColors.surface,
                                  borderRadius: BorderRadius.circular(14),
                                  border:
                                      Border.all(color: PlanoraColors.border),
                                ),
                                child: Row(
                                  children: [
                                    InkWell(
                                      key: const ValueKey(
                                        'log-expense-receipt-thumb-btn',
                                      ),
                                      borderRadius: PlanoraRadii.smBorder,
                                      onTap: _openFullScreenReceiptPreview,
                                      child: ClipRRect(
                                        borderRadius: PlanoraRadii.smBorder,
                                        child: SizedBox(
                                          width: 46,
                                          height: 46,
                                          child: _pendingReceiptImage != null
                                              ? Image.memory(
                                                  _pendingReceiptImage!.bytes,
                                                  key: const ValueKey(
                                                    'log-expense-receipt-memory-img',
                                                  ),
                                                  fit: BoxFit.cover,
                                                )
                                              : Image.network(
                                                  _receiptUrl!,
                                                  key: const ValueKey(
                                                    'log-expense-receipt-network-img',
                                                  ),
                                                  fit: BoxFit.cover,
                                                  errorBuilder: (_, _, _) =>
                                                      Container(
                                                    color: PlanoraColors
                                                        .surfaceSecondary,
                                                    child: const Icon(
                                                      LucideIcons.receiptText,
                                                      size: 20,
                                                      color: PlanoraColors
                                                          .inkMuted,
                                                    ),
                                                  ),
                                                ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          if (_scanningReceipt)
                                            Row(
                                              key: const ValueKey(
                                                'log-expense-receipt-scanning',
                                              ),
                                              children: [
                                                const SizedBox(
                                                  width: 13,
                                                  height: 13,
                                                  child:
                                                      CircularProgressIndicator(
                                                    strokeWidth: 2,
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Expanded(
                                                  child: Text(
                                                    'Scanning receipt...',
                                                    style: PlanoraTypography
                                                        .labelLarge
                                                        .copyWith(
                                                      fontSize: 12,
                                                      color: PlanoraColors
                                                          .accentInk,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            )
                                          else if (_receiptScanNotice != null)
                                            Text(
                                              _receiptScanNotice!,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: PlanoraTypography.bodySmall
                                                  .copyWith(
                                                fontSize: 11.5,
                                                color: PlanoraColors.ochreInk,
                                              ),
                                            )
                                          else
                                            Text(
                                              _receiptScanned
                                                  ? 'Receipt scanned · Review & tap Save'
                                                  : 'Receipt attached · Tap to view',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: PlanoraTypography
                                                  .labelLarge
                                                  .copyWith(
                                                fontSize: 12,
                                                color: _receiptScanned
                                                    ? PlanoraColors.sageInk
                                                    : PlanoraColors
                                                        .inkSecondary,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (!_scanningReceipt &&
                                        _receiptScanNotice != null &&
                                        _pendingReceiptImage != null) ...[
                                      const SizedBox(width: 4),
                                      TextButton(
                                        key: const ValueKey(
                                          'log-expense-receipt-retry-btn',
                                        ),
                                        style: TextButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          minimumSize: Size.zero,
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        onPressed: () => _analyzePendingReceipt(
                                          _pendingReceiptImage!,
                                        ),
                                        child: Text(
                                          'Retry',
                                          style: PlanoraTypography.labelLarge
                                              .copyWith(
                                            fontSize: 11.5,
                                            color: PlanoraColors.accentInk,
                                          ),
                                        ),
                                      ),
                                    ],
                                    const SizedBox(width: 2),
                                    IconButton(
                                      key: const ValueKey(
                                        'log-expense-remove-receipt-btn',
                                      ),
                                      tooltip: 'Remove receipt',
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(
                                        LucideIcons.x,
                                        size: 16,
                                        color: PlanoraColors.inkMuted,
                                      ),
                                      onPressed: _isSaving
                                          ? null
                                          : () => setState(() {
                                                _pendingReceiptImage = null;
                                                _receiptUrl = null;
                                                _scanningReceipt = false;
                                                _receiptScanned = false;
                                                _receiptScanNotice = null;
                                              }),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // ── Bottom White Sheet Panel: Categories + Participants Row + Keypad ──
                      Container(
                        decoration: const BoxDecoration(
                          color: PlanoraColors.surface,
                          borderRadius:
                              BorderRadius.vertical(top: Radius.circular(24)),
                          border: Border(
                            top: BorderSide(color: PlanoraColors.border),
                          ),
                        ),
                        child: _buildKeypadPaneBody(),
                      ),
                    ],
                  ),
                ),
              ),
              // Pinned Save CTA Footer
              Container(
                color: PlanoraColors.surface,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
                    child: _buildSaveCtaButton(
                      isEdit: isEdit,
                      strictFxRate: strictFxRate,
                      fxRateTimestamp: fxBundle?.fetchedAt,
                      fxBlocked: fxLoading || fxUnavailable,
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildSaveCtaButton({
    required bool isEdit,
    required double? strictFxRate,
    required String? fxRateTimestamp,
    required bool fxBlocked,
  }) {
    final canSave =
        _amountMinor > 0 && !_isSaving && !_scanningReceipt && !fxBlocked;
    final buttonState = _isSaving
        ? LoadingButtonState.loading
        : (_saveSuccess
            ? LoadingButtonState.success
            : LoadingButtonState.idle);
    return LoadingButton(
      key: const ValueKey('save-expense-btn'),
      label: isEdit ? 'Save Changes' : 'Save Expense',
      loadingLabel: 'Saving...',
      successLabel: 'Saved!',
      variant: PlanoraButtonVariant.primary,
      fullWidth: true,
      height: 48,
      borderRadius: PlanoraRadii.pillBorder,
      backgroundColor: canSave || _isSaving || _saveSuccess
          ? PlanoraColors.ctaDark
          : PlanoraColors.surfaceTertiary,
      foregroundColor: canSave || _isSaving || _saveSuccess
          ? PlanoraColors.ctaDarkInk
          : PlanoraColors.inkMuted,
      disabledBackgroundColor: PlanoraColors.surfaceTertiary,
      disabledForegroundColor: PlanoraColors.inkMuted,
      state: buttonState,
      onPressed: (_isSaving || fxBlocked)
          ? null
          : () => _save(strictFxRate, fxRateTimestamp),
    );
  }

  Widget _buildCategoryPillGrid() {
    final topRow = kExpenseCategories.take(4).toList();
    final bottomRow = kExpenseCategories.skip(4).toList();

    Widget buildRow(List<String> cats) {
      return Row(
        children: [
          for (var i = 0; i < cats.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: _buildCategoryPill(cats[i])),
          ],
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        buildRow(topRow),
        if (bottomRow.isNotEmpty) ...[
          const SizedBox(height: 8),
          buildRow(bottomRow),
        ],
      ],
    );
  }

  Widget _buildCategoryPill(String cat) {
    final selected = _category == cat;
    return InkWell(
      key: ValueKey('expense-cat-$cat'),
      borderRadius: BorderRadius.circular(20),
      onTap: () => setState(() => _category = cat),
      child: AnimatedContainer(
        duration: PlanoraDurations.fast,
        height: 54,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? PlanoraColors.accentSoft : PlanoraColors.canvas,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? PlanoraColors.accent : PlanoraColors.border,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Image.asset(
              PlanoraAssets.expenseCategoryAsset(cat),
              width: 22,
              height: 22,
              fit: BoxFit.contain,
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
  }

  Widget _buildKeypadPaneBody() {
    final currentMember = widget.trip.members[_paidBy];
    final initials = currentMember?.initials ?? 'ME';
    final tripStops =
        ref.watch(tripStopsProvider(widget.trip.id)).value ?? const <TripStop>[];
    final linkedStopMissing = _activityId != null &&
        tripStops.isNotEmpty &&
        !tripStops.any((s) => s.id == _activityId);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
                // Full-width optional Link to Place selector
                if (tripStops.isNotEmpty || _activityName != null) ...[
                  InkWell(
                    key: const ValueKey('log-expense-link-place-btn'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: tripStops.isEmpty
                        ? null
                        : () => _openLinkPlacePicker(tripStops),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: _activityName != null
                            ? PlanoraColors.accentSoft.withValues(alpha: 0.65)
                            : PlanoraColors.surfaceSecondary,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _activityName != null
                              ? PlanoraColors.accentBorder
                              : PlanoraColors.border,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            LucideIcons.mapPin,
                            size: 14,
                            color: _activityName != null
                                ? PlanoraColors.accentInk
                                : PlanoraColors.inkMuted,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _activityName != null
                                  ? (linkedStopMissing
                                      ? '${_activityName!} (Removed from plan)'
                                      : _activityName!)
                                  : 'Link to Place (Optional)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PlanoraTypography.labelLarge.copyWith(
                                fontSize: 12,
                                color: _activityName != null
                                    ? PlanoraColors.accentInk
                                    : PlanoraColors.inkSecondary,
                              ),
                            ),
                          ),
                          if (_activityName != null)
                            InkWell(
                              key: const ValueKey('log-expense-unlink-place-btn'),
                              onTap: () => setState(() {
                                _activityId = null;
                                _activityName = null;
                                _activityCategory = null;
                                _activityDate = null;
                                _referenceSnapshot = null;
                              }),
                              child: const Padding(
                                padding: EdgeInsets.only(left: 4),
                                child: Icon(
                                  LucideIcons.x,
                                  size: 14,
                                  color: PlanoraColors.inkMuted,
                                ),
                              ),
                            )
                          else
                            const Icon(
                              LucideIcons.chevronDown,
                              size: 14,
                              color: PlanoraColors.inkMuted,
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                // Balanced 2-row Category Pill Layout (4 top + 3 bottom)
                _buildCategoryPillGrid(),
                const SizedBox(height: 12),

                // Participants Row (Group Trips) + Date Pill
                Row(
                  children: [
                    if (!widget.trip.isSoloTrip) ...[
                      Expanded(
                        child: NavigationArrowInteraction(
                          child: InkWell(
                            key: const ValueKey('open-participants-btn'),
                            borderRadius: BorderRadius.circular(14),
                            onTap: _openParticipantsScreen,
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
                                  PlanoraUserAvatar(
                                    uid: currentMember?.uid ??
                                        _paidBy ??
                                        widget.currentUid,
                                    initials: initials,
                                    fallbackPhotoUrl: currentMember?.photoUrl,
                                    size: 24,
                                    backgroundColor: PlanoraColors.accent,
                                    textColor: Colors.white,
                                    textStyle:
                                        PlanoraTypography.monoTag.copyWith(
                                      fontSize: 9.5,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _participantsSummaryLabel(),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style:
                                          PlanoraTypography.labelLarge.copyWith(
                                        fontSize: 12.5,
                                        color: PlanoraColors.inkPrimary,
                                      ),
                                    ),
                                  ),
                                  const AnimatedNavigationArrow(
                                    icon: LucideIcons.chevronRight,
                                    size: 15,
                                    color: PlanoraColors.inkMuted,
                                    slideDistance: 4.5,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ] else ...[
                      Expanded(
                        child: Container(
                          key: const ValueKey('solo-personal-badge'),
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
                            children: [
                              const Icon(
                                LucideIcons.lock,
                                size: 14,
                                color: PlanoraColors.inkSecondary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Personal Expense',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: PlanoraTypography.labelLarge.copyWith(
                                    fontSize: 12.5,
                                    color: PlanoraColors.inkPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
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
