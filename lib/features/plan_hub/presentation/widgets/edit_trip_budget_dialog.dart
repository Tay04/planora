import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/app_providers.dart';
import '../../../../core/theme/planora_colors.dart';
import '../../../../core/theme/planora_tokens.dart';
import '../../../../core/theme/planora_typography.dart';
import '../../../../core/widgets/error_shake.dart';
import '../../../../core/widgets/loading_button.dart';
import '../../../../core/widgets/planora_button.dart';
import '../../../../core/widgets/planora_sliding_tabs.dart';
import '../../../expense_tracker/domain/expense_models.dart';
import '../../domain/trip_models.dart';

/// Entry point that opened the Edit Budget Bottom Sheet, used to pre-select
/// the matching budget editing scope automatically.
enum EditBudgetEntryMode {
  /// Opened from My Spending → MY BUDGET (defaults to Per Person / My Budget).
  myBudget,

  /// Opened from Shared Spending → GROUP BUDGET (defaults to Whole Group; Owner only).
  groupBudget,

  /// Opened from Trip Overview → Trip Budget (defaults to Whole Group; Owner only).
  tripOverview,
}

/// Opens the Edit Trip Budget Bottom Sheet (aligned with Edit Activity Bottom Sheet).
/// Returns the saved budget amount (in settlement currency minor units) if updated,
/// or `null` when dismissed.
Future<int?> showEditTripBudgetDialog(
  BuildContext context, {
  required Trip trip,
  required int currentSpentMinor,
  EditBudgetEntryMode entryMode = EditBudgetEntryMode.tripOverview,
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
    builder: (_) => EditTripBudgetDialog(
      trip: trip,
      currentSpentMinor: currentSpentMinor,
      entryMode: entryMode,
    ),
  );
}

/// Clean Edit Trip Budget Bottom Sheet:
/// - Top Drag Handle (swipe down or tap backdrop to dismiss without saving)
/// - Entry-mode aware:
///   - My Spending → opens in Per Person (My Budget) mode for any member
///   - Shared Spending / Trip Overview → opens in Whole Group mode for Owner only
/// - All trip members (Owner, Editor, Viewer) can edit their own My Budget
/// - Only Owner can edit Whole Group Budget (shows proportional redistribution preview)
/// - Full-width Save CTA at the bottom (no Cancel button)
class EditTripBudgetDialog extends ConsumerStatefulWidget {
  const EditTripBudgetDialog({
    super.key,
    required this.trip,
    required this.currentSpentMinor,
    this.entryMode = EditBudgetEntryMode.tripOverview,
  });

  final Trip trip;
  final int currentSpentMinor;
  final EditBudgetEntryMode entryMode;

  @override
  ConsumerState<EditTripBudgetDialog> createState() =>
      _EditTripBudgetDialogState();
}

class _EditTripBudgetDialogState extends ConsumerState<EditTripBudgetDialog> {
  late final TextEditingController _controller;
  late final String _currentUid;
  late final TripBudgetBreakdown _initialBreakdown;
  late final int _othersTotalMinor;
  late bool _isPerPerson;
  late int _myBudgetDraftMinor;
  late int _groupBudgetDraftMinor;
  bool _saving = false;
  bool _saveSuccess = false;
  String? _error;
  int _amountShakeTrigger = 0;

  String get _currency => widget.trip.ledgerConfig.settlementCurrency;
  int get _travellers => widget.trip.effectiveTravellerCount;
  bool get _isSolo => widget.trip.isSoloTrip;
  bool get _isOwner => widget.trip.isOwner(_currentUid);
  bool get _isMember =>
      _currentUid.isNotEmpty &&
      (widget.trip.isOwner(_currentUid) ||
          widget.trip.memberIds.contains(_currentUid) ||
          widget.trip.members.containsKey(_currentUid));
  bool get _canEditGroup => _isOwner && !_isSolo;

  String _formatMinorForInput(int minor) {
    if (minor <= 0) return '';
    if (minor % 100 == 0) return (minor ~/ 100).toString();
    return (minor / 100.0).toStringAsFixed(2);
  }

  @override
  void initState() {
    super.initState();
    _currentUid = ref.read(authStateProvider).value?.uid ?? '';
    final fxBundle = ref.read(fxRatesProvider(_currency)).value;
    _initialBreakdown = widget.trip.resolveBudgetBreakdown(
      fxRateToSettlement:
          fxBundle?.strictRateToBase(widget.trip.effectiveBudgetCurrency),
      currentUid: _currentUid,
    );

    _myBudgetDraftMinor = _initialBreakdown.personalBudgetMinor;
    _groupBudgetDraftMinor = _initialBreakdown.groupBudgetMinor;
    _othersTotalMinor =
        (_initialBreakdown.groupBudgetMinor - _initialBreakdown.personalBudgetMinor)
            .clamp(0, 1000000000);

    if (_isSolo) {
      _isPerPerson = false;
    } else if (!_canEditGroup) {
      // Editors & Viewers can only edit their own personal budget.
      _isPerPerson = true;
    } else {
      // Auto-select based on entry point.
      _isPerPerson = widget.entryMode == EditBudgetEntryMode.myBudget;
    }

    final initialInputMinor =
        _isPerPerson ? _myBudgetDraftMinor : _groupBudgetDraftMinor;
    _controller = TextEditingController(
      text: _formatMinorForInput(initialInputMinor),
    );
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

  /// Switching between Per Person (My Budget) and Whole Group restores each
  /// scope's current value without altering or corrupting any saved budget.
  void _switchBudgetType(bool nextPerPerson) {
    if (_saving || !_canEditGroup || _isPerPerson == nextPerPerson) return;
    final targetInputMinor =
        nextPerPerson ? _myBudgetDraftMinor : _groupBudgetDraftMinor;
    final formatted = _formatMinorForInput(targetInputMinor);
    setState(() {
      _isPerPerson = nextPerPerson;
      _error = null;
      _controller.value = TextEditingValue(
        text: formatted,
        selection: TextSelection.collapsed(offset: formatted.length),
      );
    });
  }

  void _onAmountChanged(String raw) {
    final parsed = _parseInput(raw);
    setState(() {
      if (_error != null) _error = null;
      if (parsed.minor != null) {
        final entered = parsed.minor!;
        if (_isSolo) {
          _myBudgetDraftMinor = entered;
          _groupBudgetDraftMinor = entered;
        } else if (_isPerPerson) {
          _myBudgetDraftMinor = entered;
        } else {
          _groupBudgetDraftMinor = entered;
        }
      } else if (raw.trim().isEmpty) {
        if (_isSolo) {
          _myBudgetDraftMinor = 0;
          _groupBudgetDraftMinor = 0;
        } else if (_isPerPerson) {
          _myBudgetDraftMinor = 0;
        } else {
          _groupBudgetDraftMinor = 0;
        }
      }
    });
  }

  GroupBudgetRedistribution _computeCurrentRedistribution() {
    return ExpenseMath.redistributeGroupBudget(
      newGroupBudgetMinor: _groupBudgetDraftMinor,
      currentMemberBudgetsMinor: _initialBreakdown.memberBudgetsMinor,
      unjoinedCount: _initialBreakdown.unjoinedCount,
      currentUnjoinedSlotMinor: _initialBreakdown.unjoinedSlotBudgetMinor,
    );
  }

  String _memberDisplayName(String uid) {
    final member = widget.trip.members[uid];
    final baseName = (member != null && member.name.trim().isNotEmpty)
        ? member.name.trim()
        : (uid == widget.trip.createdBy ? 'Trip Owner' : 'Member');
    return uid == _currentUid ? '$baseName (You)' : baseName;
  }

  Future<void> _save() async {
    if (!_isMember) {
      setState(
        () => _error = 'You do not have permission to edit this trip budget.',
      );
      return;
    }
    if ((_isSolo || !_isPerPerson) && !_isOwner) {
      setState(
        () => _error = 'Only the trip owner can edit the group budget.',
      );
      return;
    }

    final parsed = _parseInput(_controller.text);
    if (parsed.error != null || parsed.minor == null) {
      setState(() {
        _error = parsed.error;
        _amountShakeTrigger++;
      });
      return;
    }

    final enteredMinor = parsed.minor!;

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final repo = ref.read(tripRepositoryProvider);
      if (_isSolo) {
        await repo.updateWholeGroupBudget(
          tripId: widget.trip.id,
          ownerUid: _currentUid,
          newGroupBudgetMinor: enteredMinor,
          memberBudgetsMinor: {_currentUid: enteredMinor},
          unjoinedSlotBudgetMinor: enteredMinor,
          budgetCurrency: _currency,
        );
      } else if (_isPerPerson) {
        // Any trip member (Owner, Editor, Viewer) saves only their own budget.
        await repo.updateMyMemberBudget(
          tripId: widget.trip.id,
          uid: _currentUid,
          myBudgetMinor: enteredMinor,
        );
      } else {
        // Owner updates Whole Group Budget with proportional member redistribution.
        final redistributed = ExpenseMath.redistributeGroupBudget(
          newGroupBudgetMinor: enteredMinor,
          currentMemberBudgetsMinor: _initialBreakdown.memberBudgetsMinor,
          unjoinedCount: _initialBreakdown.unjoinedCount,
          currentUnjoinedSlotMinor: _initialBreakdown.unjoinedSlotBudgetMinor,
        );
        await repo.updateWholeGroupBudget(
          tripId: widget.trip.id,
          ownerUid: _currentUid,
          newGroupBudgetMinor: redistributed.groupBudgetMinor,
          memberBudgetsMinor: redistributed.memberBudgetsMinor,
          unjoinedSlotBudgetMinor: redistributed.unjoinedSlotBudgetMinor,
          budgetCurrency: _currency,
        );
      }
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveSuccess = true;
      });
      await showBriefButtonSuccessBeat(context);
      if (!mounted) return;
      Navigator.of(context).pop(enteredMinor);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveSuccess = false;
        _error = 'Unable to save trip budget right now. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final sym = currencySymbolFor(_currency);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.85;

    final int previewPersonalMinor;
    final int previewGroupMinor;
    GroupBudgetRedistribution? redistribution;

    if (_isSolo) {
      previewPersonalMinor = _myBudgetDraftMinor;
      previewGroupMinor = _myBudgetDraftMinor;
    } else if (_isPerPerson) {
      previewPersonalMinor = _myBudgetDraftMinor;
      previewGroupMinor = _myBudgetDraftMinor + _othersTotalMinor;
    } else {
      redistribution = _computeCurrentRedistribution();
      previewGroupMinor = redistribution.groupBudgetMinor;
      previewPersonalMinor =
          redistribution.memberBudgetsMinor[_currentUid] ??
              _initialBreakdown.personalBudgetMinor;
    }

    final showRedistributionPreview = !_isSolo &&
        !_isPerPerson &&
        _canEditGroup &&
        redistribution != null &&
        (_initialBreakdown.memberBudgetsMinor.length > 1 ||
            _initialBreakdown.unjoinedCount > 0);
    final groupTotalChanged =
        !_isSolo && !_isPerPerson && _groupBudgetDraftMinor != _initialBreakdown.groupBudgetMinor;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          key: const ValueKey('edit-trip-budget-sheet'),
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Drag Handle (swipe down to close without saving)
                Center(
                  child: Container(
                    key: const ValueKey('edit-budget-drag-handle'),
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: PlanoraColors.borderStrong,
                      borderRadius: PlanoraRadii.pillBorder,
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // Header: Title + Number of Travellers
                Text(
                  _canEditGroup || _isSolo
                      ? 'Edit Trip Budget'
                      : 'Edit My Budget',
                  style: PlanoraTypography.headlineMedium,
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Icon(
                      LucideIcons.users,
                      size: 14,
                      color: PlanoraColors.inkMuted,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _isSolo
                            ? '1 traveller · Solo Trip'
                            : (_canEditGroup
                                ? '$_travellers travellers'
                                : '$_travellers travellers · Your personal budget'),
                        key: const ValueKey('edit-budget-travellers-label'),
                        style: PlanoraTypography.bodySmall.copyWith(
                          color: PlanoraColors.inkSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),

                // Budget Type Sliding Toggle (Owner on Group Trips only: Per Person vs Whole Group)
                if (_canEditGroup) ...[
                  const SizedBox(height: 16),
                  PlanoraSlidingTabs(
                    key: const ValueKey('budget-type-sliding-tabs'),
                    indicatorKey: const ValueKey(
                      'budget-type-sliding-indicator',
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
                    textStyle:
                        PlanoraTypography.labelLarge.copyWith(fontSize: 13),
                    items: const [
                      PlanoraSlidingTabItem(
                        key: ValueKey('budget-type-per-person'),
                        label: 'Per Person',
                      ),
                      PlanoraSlidingTabItem(
                        key: ValueKey('budget-type-total-group'),
                        label: 'Whole Group',
                      ),
                    ],
                    selectedIndex: _isPerPerson ? 0 : 1,
                    onSelected: (index) => _switchBudgetType(index == 0),
                  ),
                ],
                const SizedBox(height: 16),

                // Budget Amount Input
                ErrorShake(
                  key: const ValueKey('edit-trip-budget-shake'),
                  trigger: _amountShakeTrigger,
                  child: TextField(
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
                    onChanged: _onAmountChanged,
                    onSubmitted: (_) {
                      if (!_saving) _save();
                    },
                    style:
                        PlanoraTypography.headlineMedium.copyWith(fontSize: 20),
                    decoration: InputDecoration(
                      labelText: _isSolo
                          ? 'Trip Budget'
                          : (_isPerPerson
                              ? 'My Budget'
                              : 'Whole Group Budget'),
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
                      fillColor: _error != null ? PlanoraColors.dangerSoft : null,
                    ),
                  ),
                ),

                // Auto-calculated Personal Budget & Group Budget summary (Group Trips)
                if (!_isSolo) ...[
                  const SizedBox(height: 14),
                  Container(
                    key: const ValueKey('edit-budget-breakdown-box'),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: PlanoraColors.surfaceSecondary,
                      borderRadius: PlanoraRadii.mdBorder,
                      border: Border.all(color: PlanoraColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                'My Budget',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PlanoraTypography.bodySmall.copyWith(
                                  color: PlanoraColors.inkSecondary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              ExpenseMath.formatSymbolMinor(
                                previewPersonalMinor,
                                _currency,
                              ),
                              key: const ValueKey('edit-budget-personal-value'),
                              style: PlanoraTypography.monoData.copyWith(
                                color: PlanoraColors.inkPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Divider(height: 1),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                'Group Budget ($_travellers travellers)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PlanoraTypography.bodySmall.copyWith(
                                  color: PlanoraColors.inkSecondary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              ExpenseMath.formatSymbolMinor(
                                previewGroupMinor,
                                _currency,
                              ),
                              key: const ValueKey('edit-budget-group-value'),
                              style: PlanoraTypography.monoData.copyWith(
                                color: PlanoraColors.accentInk,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        if (showRedistributionPreview) ...[
                          const SizedBox(height: 10),
                          const Divider(height: 1),
                          const SizedBox(height: 10),
                          Text(
                            groupTotalChanged
                                ? (_initialBreakdown.groupBudgetMinor > 0
                                    ? 'Proportional member budget adjustment'
                                    : 'Equal member budget split')
                                : 'Member budget breakdown',
                            key: const ValueKey(
                              'edit-budget-redistribution-title',
                            ),
                            style: PlanoraTypography.monoTag.copyWith(
                              fontSize: 10,
                              color: PlanoraColors.inkMuted,
                            ),
                          ),
                          const SizedBox(height: 6),
                          ...redistribution.memberBudgetsMinor.entries.map(
                            (entry) {
                              final before =
                                  _initialBreakdown.memberBudgetsMinor[entry.key] ??
                                      0;
                              final after = entry.value;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        _memberDisplayName(entry.key),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PlanoraTypography.bodySmall
                                            .copyWith(
                                          fontSize: 12,
                                          color: PlanoraColors.inkSecondary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      groupTotalChanged && before != after
                                          ? '${ExpenseMath.formatSymbolMinor(before, _currency)} → ${ExpenseMath.formatSymbolMinor(after, _currency)}'
                                          : ExpenseMath.formatSymbolMinor(
                                              after,
                                              _currency,
                                            ),
                                      key: ValueKey(
                                        'edit-budget-member-${entry.key}',
                                      ),
                                      style: PlanoraTypography.monoData.copyWith(
                                        fontSize: 11.5,
                                        color: groupTotalChanged &&
                                                before != after
                                            ? PlanoraColors.accentInk
                                            : PlanoraColors.inkPrimary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                          if (_initialBreakdown.unjoinedCount > 0)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${_initialBreakdown.unjoinedCount} unjoined ${_initialBreakdown.unjoinedCount == 1 ? 'traveller' : 'travellers'}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PlanoraTypography.bodySmall.copyWith(
                                        fontSize: 12,
                                        color: PlanoraColors.inkMuted,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    ExpenseMath.formatSymbolMinor(
                                      redistribution.unjoinedSlotBudgetMinor *
                                          _initialBreakdown.unjoinedCount,
                                      _currency,
                                    ),
                                    style: PlanoraTypography.monoData.copyWith(
                                      fontSize: 11.5,
                                      color: PlanoraColors.inkSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),

                // Full-width Save CTA (no Cancel button; swipe down to dismiss)
                LoadingButton(
                  key: const ValueKey('edit-trip-budget-save'),
                  label: 'Save',
                  loadingLabel: 'Saving...',
                  successLabel: 'Saved!',
                  icon: LucideIcons.check,
                  variant: PlanoraButtonVariant.primary,
                  fullWidth: true,
                  state: _saving
                      ? LoadingButtonState.loading
                      : (_saveSuccess
                          ? LoadingButtonState.success
                          : LoadingButtonState.idle),
                  onPressed: _saving ? null : _save,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
