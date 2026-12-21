import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/widgets/error_shake.dart';
import '../../../core/widgets/planora_sliding_tabs.dart';
import '../../../core/widgets/planora_user_avatar.dart';
import '../../plan_hub/domain/trip_models.dart';
import '../domain/expense_models.dart';

/// Confirmed split payload returned from [ParticipantsScreen] to [LogExpenseModal].
/// Returning `null` (via Back) leaves the caller's existing split untouched.
class ParticipantsSplitResult {
  const ParticipantsSplitResult({
    required this.splitMode,
    required this.visibility,
    required this.paidBy,
    required this.participants,
    required this.manualAmountsByUid,
  });

  final ExpenseSplitMode splitMode;
  final ExpenseVisibility visibility;
  final String? paidBy;
  final Set<String> participants;
  final Map<String, String> manualAmountsByUid;
}

/// Standalone Participants & Split Screen pushed with Planora's iOS Parallax
/// Screen Transition from Log / Edit Expense:
/// - Top AppBar displays ONLY top-left Back button and `Participants` title.
/// - Works on a local draft copy so tapping Back discards unconfirmed edits,
///   while tapping Confirm validates and commits back to Log Expense.
class ParticipantsScreen extends StatefulWidget {
  const ParticipantsScreen({
    super.key,
    required this.trip,
    required this.currentUid,
    required this.currency,
    required this.amountMinor,
    required this.formattedTotalDisplay,
    required this.initialSplitMode,
    required this.initialVisibility,
    required this.initialPaidBy,
    required this.initialParticipants,
    required this.initialManualAmountsByUid,
    this.initialError,
    this.initialShakeManual = false,
  });

  final Trip trip;
  final String currentUid;
  final String currency;
  final int amountMinor;
  final String formattedTotalDisplay;
  final ExpenseSplitMode initialSplitMode;
  final ExpenseVisibility initialVisibility;
  final String? initialPaidBy;
  final Set<String> initialParticipants;
  final Map<String, String> initialManualAmountsByUid;
  final String? initialError;
  final bool initialShakeManual;

  @override
  State<ParticipantsScreen> createState() => _ParticipantsScreenState();
}

class _ParticipantsScreenState extends State<ParticipantsScreen> {
  late ExpenseSplitMode _splitMode;
  late ExpenseVisibility _visibility;
  String? _paidBy;
  late Set<String> _participants;
  String? _error;
  int _manualSplitShakeTrigger = 0;

  final Map<String, TextEditingController> _exactControllers = {};
  final Map<String, FocusNode> _exactFocusNodes = {};
  final Map<String, GlobalKey> _exactRowKeys = {};
  final ScrollController _scrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    _splitMode = widget.trip.isSoloTrip
        ? ExpenseSplitMode.personal
        : widget.initialSplitMode;
    _visibility = _splitMode == ExpenseSplitMode.personal
        ? ExpenseVisibility.private
        : widget.initialVisibility;
    _paidBy = widget.initialPaidBy;
    _participants = Set<String>.from(widget.initialParticipants);
    _error = widget.initialError;
    if (widget.initialShakeManual) {
      _manualSplitShakeTrigger = 1;
    }

    for (final m in _orderedMembers()) {
      _exactControllers[m.uid] = TextEditingController(
        text: widget.initialManualAmountsByUid[m.uid] ?? '',
      );
    }
    _reconcilePayerForSelection();
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    for (final c in _exactControllers.values) {
      c.dispose();
    }
    for (final f in _exactFocusNodes.values) {
      f.dispose();
    }
    super.dispose();
  }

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

  List<String> _checkedParticipantsOrdered() {
    return _orderedMembers()
        .map((m) => m.uid)
        .where(_participants.contains)
        .toList();
  }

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

  FocusNode _focusNodeFor(String uid) {
    return _exactFocusNodes.putIfAbsent(uid, () {
      final node = FocusNode();
      node.addListener(() {
        if (node.hasFocus) {
          _ensureMemberRowVisible(uid);
        }
      });
      return node;
    });
  }

  GlobalKey _rowKeyFor(String uid) {
    return _exactRowKeys.putIfAbsent(uid, () => GlobalKey());
  }

  void _ensureMemberRowVisible(String uid) {
    void scrollNow() {
      if (!mounted) return;
      final rowCtx = _exactRowKeys[uid]?.currentContext;
      if (rowCtx != null) {
        Scrollable.ensureVisible(
          rowCtx,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          alignment: 0.30,
        );
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => scrollNow());
    Future<void>.delayed(const Duration(milliseconds: 260), scrollNow);
  }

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
    final valid = !hasNegative &&
        widget.amountMinor > 0 &&
        ExpenseMath.validateExactShares(widget.amountMinor, map);
    return (
      valid: valid,
      hasNegative: hasNegative,
      sumMinor: sum,
      recordingShares: map,
    );
  }

  ({
    bool valid,
    bool hasEnoughParticipants,
    bool hasValidPayer,
    bool manualValid,
    bool manualHasNegative,
    int manualSumMinor,
    String? errorMessage,
  }) _validateSplitState() {
    if (_splitMode == ExpenseSplitMode.personal) {
      return (
        valid: true,
        hasEnoughParticipants: true,
        hasValidPayer: true,
        manualValid: true,
        manualHasNegative: false,
        manualSumMinor: widget.amountMinor,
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
        manualSumMinor: widget.amountMinor,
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
          'Manual shares must sum to ${ExpenseMath.formatMinor(widget.amountMinor, widget.currency)}.';
    }
    return (
      valid: hasEnough && hasPayer && eval.valid,
      hasEnoughParticipants: hasEnough,
      hasValidPayer: hasPayer,
      manualValid: eval.valid,
      manualHasNegative: eval.hasNegative,
      manualSumMinor: eval.sumMinor,
      errorMessage: msg,
    );
  }

  void _handleConfirm() {
    _reconcilePayerForSelection();
    final validation = _validateSplitState();
    if (!validation.valid) {
      setState(() {
        _error = validation.errorMessage;
        if (_splitMode == ExpenseSplitMode.exact) {
          _manualSplitShakeTrigger++;
        }
      });
      return;
    }

    FocusScope.of(context).unfocus();
    final manualAmounts = <String, String>{};
    for (final m in _orderedMembers()) {
      manualAmounts[m.uid] = _participants.contains(m.uid)
          ? (_exactControllers[m.uid]?.text.trim() ?? '')
          : '';
    }

    Navigator.of(context).pop(
      ParticipantsSplitResult(
        splitMode: _splitMode,
        visibility: _visibility,
        paidBy: _paidBy,
        participants: Set<String>.from(_participants),
        manualAmountsByUid: manualAmounts,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final members = _orderedMembers();
    final activeParticipants = _checkedParticipantsOrdered();
    final equalRecordingShares = activeParticipants.isNotEmpty
        ? ExpenseMath.computeEqualShares(widget.amountMinor, activeParticipants)
        : const <String, int>{};
    final recordingSymbol = currencySymbolFor(widget.currency);
    final isManual = _splitMode == ExpenseSplitMode.exact;
    final splitValidation = _validateSplitState();
    final manualInvalid = isManual && !splitValidation.manualValid;
    final manualRemainingMinor =
        isManual ? (widget.amountMinor - splitValidation.manualSumMinor) : 0;
    final displayedError = splitValidation.errorMessage ?? _error;
    final canConfirm = splitValidation.valid;

    return Scaffold(
      key: const ValueKey('participants-screen'),
      backgroundColor: PlanoraColors.canvas,
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        backgroundColor: PlanoraColors.canvas,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        automaticallyImplyLeading: false,
        leading: IconButton(
          key: const ValueKey('participants-back-btn'),
          tooltip: 'Back',
          icon: const Icon(LucideIcons.chevronLeft),
          onPressed: () {
            FocusScope.of(context).unfocus();
            Navigator.of(context).pop();
          },
        ),
        title: Text('Participants', style: PlanoraTypography.headlineMedium),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Compact Expense Total strip
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Container(
                  key: const ValueKey('participants-total-summary-bar'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: PlanoraColors.accentSoft,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: PlanoraColors.accentBorder),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Expense Total (${widget.currency})',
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
                        '$recordingSymbol ${widget.formattedTotalDisplay}',
                        style: PlanoraTypography.titleMedium.copyWith(
                          fontSize: 16,
                          color: PlanoraColors.inkPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Main White Surface: Split Mode Tabs + Scrollable Member Rows + Pinned Confirm
              Expanded(
                child: Container(
                  decoration: const BoxDecoration(
                    color: PlanoraColors.surface,
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(24)),
                    border: Border(
                      top: BorderSide(color: PlanoraColors.border),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          controller: _scrollCtrl,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Split Mode Sliding Switcher + Live Manual Balance Pill
                              Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                alignment: WrapAlignment.spaceBetween,
                                children: [
                                  Builder(
                                    builder: (context) {
                                      final modes = widget.trip.isSoloTrip
                                          ? const [ExpenseSplitMode.personal]
                                          : ExpenseSplitMode.values;
                                      final selectedIdx =
                                          modes.indexOf(_splitMode);
                                      return PlanoraSlidingTabs(
                                        key: const ValueKey(
                                          'expense-split-mode-sliding-tabs',
                                        ),
                                        indicatorKey: const ValueKey(
                                          'expense-split-mode-sliding-indicator',
                                        ),
                                        expand: false,
                                        scrollable: true,
                                        trackColor: PlanoraColors.canvas,
                                        trackBorderColor: PlanoraColors.border,
                                        trackPadding: const EdgeInsets.all(3),
                                        indicatorColor:
                                            PlanoraColors.accentSoft,
                                        indicatorBorderColor:
                                            PlanoraColors.accentBorder,
                                        activeTextColor:
                                            PlanoraColors.accentInk,
                                        inactiveTextColor:
                                            PlanoraColors.inkSecondary,
                                        tabPadding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 7,
                                        ),
                                        tabSpacing: 4,
                                        textStyle: PlanoraTypography.labelLarge
                                            .copyWith(fontSize: 12),
                                        items: modes
                                            .map(
                                              (m) => PlanoraSlidingTabItem(
                                                label: m.label,
                                              ),
                                            )
                                            .toList(),
                                        selectedIndex:
                                            selectedIdx >= 0 ? selectedIdx : 0,
                                        onSelected: (index) {
                                          final mode = modes[index];
                                          setState(() {
                                            _splitMode = mode;
                                            _visibility = mode ==
                                                    ExpenseSplitMode.personal
                                                ? ExpenseVisibility.private
                                                : ExpenseVisibility.group;
                                            _error = null;
                                            if (mode !=
                                                ExpenseSplitMode.personal) {
                                              _reconcilePayerForSelection();
                                              for (final m in members) {
                                                if (!_participants
                                                    .contains(m.uid)) {
                                                  _exactControllers[m.uid]
                                                      ?.text = '';
                                                }
                                              }
                                            }
                                          });
                                        },
                                      );
                                    },
                                  ),
                                  if (isManual &&
                                      splitValidation.hasEnoughParticipants &&
                                      widget.amountMinor > 0)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: !manualInvalid
                                            ? PlanoraColors.sageSoft
                                            : PlanoraColors.ochreSoft,
                                        borderRadius: PlanoraRadii.pillBorder,
                                      ),
                                      child: Text(
                                        !manualInvalid
                                            ? 'Matched'
                                            : (manualRemainingMinor > 0
                                                ? 'Left ${ExpenseMath.formatMinor(manualRemainingMinor, widget.currency)}'
                                                : 'Over ${ExpenseMath.formatMinor(-manualRemainingMinor, widget.currency)}'),
                                        style: PlanoraTypography.monoTag
                                            .copyWith(
                                          color: !manualInvalid
                                              ? PlanoraColors.sageInk
                                              : PlanoraColors.ochreInk,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 12),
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
                                if (displayedError != null) ...[
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: Text(
                                      displayedError,
                                      key: const ValueKey(
                                        'manual-split-error-text',
                                      ),
                                      style:
                                          PlanoraTypography.bodySmall.copyWith(
                                        color: PlanoraColors.danger,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                                // Member rows
                                ...members.asMap().entries.map((entry) {
                                  final idx = entry.key;
                                  final m = entry.value;
                                  final isMe = m.uid == widget.currentUid;
                                  final isIncluded =
                                      _participants.contains(m.uid);
                                  final isPayer =
                                      isIncluded && _paidBy == m.uid;
                                  final shareMinor = isIncluded
                                      ? (equalRecordingShares[m.uid] ?? 0)
                                      : 0;
                                  final exactCtrl = _exactControllers
                                      .putIfAbsent(
                                    m.uid,
                                    () => TextEditingController(),
                                  );
                                  final focusNode = _focusNodeFor(m.uid);
                                  final rowKey = _rowKeyFor(m.uid);
                                  final isLastMember =
                                      idx == members.length - 1;

                                  return Container(
                                    key: rowKey,
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: Row(
                                      children: [
                                        InkWell(
                                          key: ValueKey(
                                            'participant-checkbox-${m.uid}',
                                          ),
                                          borderRadius: PlanoraRadii.pillBorder,
                                          onTap: () {
                                            setState(() {
                                              if (isIncluded) {
                                                _participants.remove(m.uid);
                                                _exactControllers[m.uid]
                                                    ?.text = '';
                                              } else {
                                                _participants.add(m.uid);
                                              }
                                              _reconcilePayerForSelection();
                                              _error = null;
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
                                                    : PlanoraColors
                                                        .borderStrong,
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
                                        const SizedBox(width: 8),
                                        PlanoraUserAvatar(
                                          uid: m.uid,
                                          initials: m.initials,
                                          fallbackPhotoUrl: m.photoUrl,
                                          size: 30,
                                          backgroundColor:
                                              PlanoraColors.sageSoft,
                                          textColor: PlanoraColors.sageInk,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            isMe
                                                ? '${m.name.split(' ').first} (Me)'
                                                : m.name,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: PlanoraTypography.titleSmall,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        ErrorShake(
                                          key: ValueKey(
                                            'manual-share-shake-${m.uid}',
                                          ),
                                          trigger: isManual &&
                                                  isIncluded &&
                                                  manualInvalid
                                              ? _manualSplitShakeTrigger
                                              : 0,
                                          child: Container(
                                            width: isManual ? 108 : 92,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 9,
                                              vertical: 7,
                                            ),
                                            decoration: BoxDecoration(
                                              color: isManual &&
                                                      isIncluded &&
                                                      manualInvalid &&
                                                      _manualSplitShakeTrigger >
                                                          0
                                                  ? PlanoraColors.dangerSoft
                                                  : PlanoraColors
                                                      .surfaceSecondary,
                                              borderRadius:
                                                  PlanoraRadii.pillBorder,
                                              border: Border.all(
                                                color: isManual &&
                                                        isIncluded &&
                                                        manualInvalid &&
                                                        _manualSplitShakeTrigger >
                                                            0
                                                    ? PlanoraColors.danger
                                                    : (isManual && isIncluded
                                                        ? PlanoraColors
                                                            .accentBorder
                                                        : PlanoraColors.border),
                                              ),
                                            ),
                                            child: _splitMode ==
                                                        ExpenseSplitMode
                                                            .exact &&
                                                    isIncluded
                                                ? Row(
                                                    children: [
                                                      Text(
                                                        recordingSymbol,
                                                        style: PlanoraTypography
                                                            .monoTag
                                                            .copyWith(
                                                          color: PlanoraColors
                                                              .inkMuted,
                                                        ),
                                                      ),
                                                      const SizedBox(width: 4),
                                                      Expanded(
                                                        child: TextField(
                                                          key: ValueKey(
                                                            'manual-share-${m.uid}',
                                                          ),
                                                          controller: exactCtrl,
                                                          focusNode: focusNode,
                                                          keyboardType:
                                                              const TextInputType
                                                                  .numberWithOptions(
                                                            decimal: true,
                                                            signed: false,
                                                          ),
                                                          textInputAction:
                                                              isLastMember
                                                                  ? TextInputAction
                                                                      .done
                                                                  : TextInputAction
                                                                      .next,
                                                          inputFormatters: [
                                                            _ParticipantsDecimalInputFormatter(),
                                                          ],
                                                          scrollPadding:
                                                              const EdgeInsets
                                                                  .only(
                                                            bottom: 120,
                                                          ),
                                                          textAlign:
                                                              TextAlign.right,
                                                          onTap: () =>
                                                              _ensureMemberRowVisible(
                                                            m.uid,
                                                          ),
                                                          onChanged: (_) =>
                                                              setState(() {
                                                            _error = null;
                                                          }),
                                                          onSubmitted: (_) {
                                                            if (!_validateSplitState()
                                                                .valid) {
                                                              setState(() {
                                                                _manualSplitShakeTrigger++;
                                                              });
                                                            }
                                                          },
                                                          style:
                                                              PlanoraTypography
                                                                  .monoData
                                                                  .copyWith(
                                                            fontSize: 13,
                                                          ),
                                                          decoration:
                                                              const InputDecoration(
                                                            filled: false,
                                                            isDense: true,
                                                            border: InputBorder
                                                                .none,
                                                            enabledBorder:
                                                                InputBorder
                                                                    .none,
                                                            focusedBorder:
                                                                InputBorder
                                                                    .none,
                                                            contentPadding:
                                                                EdgeInsets.zero,
                                                            hintText: '0.00',
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  )
                                                : Text(
                                                    '$recordingSymbol ${(shareMinor / 100.0).toStringAsFixed(2)}',
                                                    textAlign: TextAlign.right,
                                                    style: PlanoraTypography
                                                        .monoData
                                                        .copyWith(
                                                      fontSize: 12,
                                                      color: isIncluded
                                                          ? PlanoraColors
                                                              .inkPrimary
                                                          : PlanoraColors
                                                              .inkMuted,
                                                    ),
                                                  ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        InkWell(
                                          key: ValueKey(
                                            'participant-payer-${m.uid}',
                                          ),
                                          borderRadius: PlanoraRadii.pillBorder,
                                          onTap: isIncluded
                                              ? () => setState(() {
                                                    _paidBy = m.uid;
                                                    _error = null;
                                                  })
                                              : null,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 6,
                                            ),
                                            decoration: BoxDecoration(
                                              color: !isIncluded
                                                  ? PlanoraColors
                                                      .surfaceSecondary
                                                  : (isPayer
                                                      ? PlanoraColors.ctaDark
                                                      : PlanoraColors.surface),
                                              borderRadius:
                                                  PlanoraRadii.pillBorder,
                                              border: Border.all(
                                                color: !isIncluded
                                                    ? PlanoraColors.border
                                                    : (isPayer
                                                        ? PlanoraColors.ctaDark
                                                        : PlanoraColors
                                                            .borderStrong),
                                              ),
                                            ),
                                            child: Text(
                                              'Payer',
                                              style: PlanoraTypography
                                                  .labelLarge
                                                  .copyWith(
                                                fontSize: 11.5,
                                                color: !isIncluded
                                                    ? PlanoraColors.inkMuted
                                                        .withValues(alpha: 0.55)
                                                    : (isPayer
                                                        ? PlanoraColors
                                                            .ctaDarkInk
                                                        : PlanoraColors
                                                            .inkSecondary),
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

                      // Pinned Confirm Button
                      SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
                          child: SizedBox(
                            height: 48,
                            child: Material(
                              color: canConfirm
                                  ? PlanoraColors.ctaDark
                                  : PlanoraColors.surfaceTertiary,
                              shape: const StadiumBorder(),
                              child: InkWell(
                                key: const ValueKey('confirm-participants-btn'),
                                customBorder: const StadiumBorder(),
                                onTap: canConfirm ? _handleConfirm : null,
                                child: Center(
                                  child: Text(
                                    'Confirm',
                                    style:
                                        PlanoraTypography.labelLarge.copyWith(
                                      fontSize: 14.5,
                                      color: canConfirm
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
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ParticipantsDecimalInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final normalized = newValue.text.replaceAll(',', '.');
    if (normalized.isEmpty) {
      return newValue.copyWith(text: '');
    }
    if (!RegExp(r'^\d*\.?\d{0,2}$').hasMatch(normalized)) {
      return oldValue;
    }
    if (normalized.length > 10) {
      return oldValue;
    }
    return newValue.copyWith(
      text: normalized,
      selection: TextSelection.collapsed(
        offset: newValue.selection.end.clamp(0, normalized.length),
      ),
    );
  }
}
