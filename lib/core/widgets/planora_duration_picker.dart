import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../features/plan_hub/domain/trip_models.dart';
import '../theme/planora_colors.dart';
import '../theme/planora_tokens.dart';
import '../theme/planora_typography.dart';

/// Presentation style for [PlanoraDurationPicker].
enum PlanoraDurationPickerPresentation {
  bottomSheet,
  dialog,
  inlineCard,
}

/// Result returned by [PlanoraDurationPicker] ("How long would you like to stay?").
class PlanoraDurationSelection {
  const PlanoraDurationSelection.specific({
    required DateTime this.startDate,
    required DateTime this.endDate,
  })  : mode = TravelDateMode.specificDates,
        flexibleDays = null;

  const PlanoraDurationSelection.flexible({
    required int days,
  })  : mode = TravelDateMode.flexibleDuration,
        startDate = null,
        endDate = null,
        flexibleDays = days;

  final TravelDateMode mode;
  final DateTime? startDate;
  final DateTime? endDate;
  final int? flexibleDays;

  int get totalDays {
    if (mode == TravelDateMode.flexibleDuration) {
      return (flexibleDays ?? 1).clamp(1, 30);
    }
    if (startDate != null && endDate != null) {
      return (endDate!.difference(startDate!).inDays + 1).clamp(1, 30);
    }
    return 1;
  }

  String get displayLabel {
    if (mode == TravelDateMode.flexibleDuration) {
      final d = totalDays;
      return d == 1 ? '1 day' : '$d days';
    }
    final fmt = DateFormat('MMM d E');
    if (startDate != null && endDate != null) {
      if (DateUtils.isSameDay(startDate, endDate)) {
        return '${fmt.format(startDate!)} · 1 day';
      }
      return '${fmt.format(startDate!)} – ${fmt.format(endDate!)}';
    }
    return 'Start Date – End Date';
  }
}

/// Shared Planora travel date / duration selector reused across New Trip and Ask AI.
///
/// Supports both:
/// - **Specific Dates**: multi-month scrollable calendar (blocks past dates and
///   ranges > 30 days, highlights Today and continuous rounded range pills).
/// - **Flexible Days**: 1–30 day scroll wheel with accessible +/- buttons,
///   toggled via the top-right "Flexible Days" pill switch.
class PlanoraDurationPicker extends StatefulWidget {
  const PlanoraDurationPicker({
    super.key,
    required this.onConfirm,
    this.initialSelection,
    this.initialFlexible = false,
    this.presentation = PlanoraDurationPickerPresentation.bottomSheet,
  });

  final PlanoraDurationSelection? initialSelection;
  final bool initialFlexible;
  final PlanoraDurationPickerPresentation presentation;
  final ValueChanged<PlanoraDurationSelection> onConfirm;

  @override
  State<PlanoraDurationPicker> createState() => _PlanoraDurationPickerState();
}

class _PlanoraDurationPickerState extends State<PlanoraDurationPicker> {
  late bool _isFlexible;
  DateTime? _startDate;
  DateTime? _endDate;
  late int _flexibleDays;
  String? _rangeError;

  late final FixedExtentScrollController _wheelCtrl;
  late final DateTime _today;
  late final List<DateTime> _months;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _today = DateTime(now.year, now.month, now.day);
    _months = List.generate(
      12,
      (i) => DateTime(_today.year, _today.month + i, 1),
    );

    final init = widget.initialSelection;
    _isFlexible = init != null
        ? init.mode == TravelDateMode.flexibleDuration
        : widget.initialFlexible;
    _startDate = init?.startDate;
    _endDate = init?.endDate;
    _flexibleDays = (init?.flexibleDays ?? 5).clamp(1, 30);
    _wheelCtrl = FixedExtentScrollController(initialItem: _flexibleDays - 1);
  }

  @override
  void dispose() {
    _wheelCtrl.dispose();
    super.dispose();
  }

  String _formatLocalTimezone() {
    final now = DateTime.now();
    final offset = now.timeZoneOffset;
    final sign = offset.isNegative ? '-' : '+';
    final hours = offset.inHours.abs();
    final mins = (offset.inMinutes.abs() % 60).toString().padLeft(2, '0');
    final tz = now.timeZoneName.trim();
    return tz.isNotEmpty
        ? 'Timezone: $tz (GMT$sign$hours:$mins)'
        : 'Timezone: Local (GMT$sign$hours:$mins)';
  }

  void _onDateTapped(DateTime date) {
    if (date.isBefore(_today)) return;

    setState(() {
      _rangeError = null;
      if (_startDate == null || (_startDate != null && _endDate != null)) {
        _startDate = date;
        _endDate = null;
        return;
      }

      if (date.isBefore(_startDate!)) {
        _startDate = date;
        _endDate = null;
        return;
      }

      final days = date.difference(_startDate!).inDays + 1;
      if (days > 30) {
        _rangeError = 'Please choose a trip duration between 1 and 30 days.';
        return;
      }

      _endDate = date;
    });
  }

  void _stepFlexibleDays(int delta) {
    final next = (_flexibleDays + delta).clamp(1, 30);
    if (next == _flexibleDays) return;
    setState(() => _flexibleDays = next);
    if (_wheelCtrl.hasClients) {
      _wheelCtrl.animateToItem(
        next - 1,
        duration: PlanoraDurations.fast,
        curve: Curves.easeOut,
      );
    }
  }

  void _setFlexibleMode(bool val) {
    setState(() {
      _isFlexible = val;
      _rangeError = null;
    });
    if (val) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_wheelCtrl.hasClients) return;
        _wheelCtrl.jumpToItem(_flexibleDays - 1);
      });
    }
  }

  void _confirm() {
    if (_isFlexible) {
      widget.onConfirm(PlanoraDurationSelection.flexible(days: _flexibleDays));
      return;
    }
    if (_startDate == null) return;
    final end = _endDate ?? _startDate!;
    widget.onConfirm(
      PlanoraDurationSelection.specific(startDate: _startDate!, endDate: end),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canConfirm = _isFlexible || _startDate != null;
    final selectedSpecificDays = (_startDate != null)
        ? ((_endDate ?? _startDate!).difference(_startDate!).inDays + 1)
        : 0;

    final isBottomSheet =
        widget.presentation == PlanoraDurationPickerPresentation.bottomSheet;
    final isInline =
        widget.presentation == PlanoraDurationPickerPresentation.inlineCard;

    final containerRadius = switch (widget.presentation) {
      PlanoraDurationPickerPresentation.bottomSheet =>
        const BorderRadius.vertical(top: Radius.circular(28)),
      PlanoraDurationPickerPresentation.dialog => BorderRadius.circular(24),
      PlanoraDurationPickerPresentation.inlineCard => PlanoraRadii.cardBorder,
    };

    final double containerHeight = switch (widget.presentation) {
      PlanoraDurationPickerPresentation.bottomSheet =>
        MediaQuery.sizeOf(context).height * 0.82,
      PlanoraDurationPickerPresentation.dialog => 640.0,
      PlanoraDurationPickerPresentation.inlineCard =>
        _isFlexible ? 452.0 : 500.0,
    };

    final confirmButton = Padding(
      padding: EdgeInsets.fromLTRB(
        isInline ? 16 : 22,
        10,
        isInline ? 16 : 22,
        isInline ? 16 : 18,
      ),
      child: Center(
        child: SizedBox(
          width: 196,
          height: 48,
          child: Material(
            color: canConfirm
                ? PlanoraColors.ctaDark
                : PlanoraColors.surfaceTertiary,
            shape: const StadiumBorder(),
            child: InkWell(
              key: const ValueKey('duration-confirm-btn'),
              customBorder: const StadiumBorder(),
              onTap: canConfirm ? _confirm : null,
              child: Center(
                child: Text(
                  _isFlexible
                      ? 'Confirm'
                      : (selectedSpecificDays > 0
                          ? 'Confirm · $selectedSpecificDays ${selectedSpecificDays == 1 ? 'day' : 'days'}'
                          : 'Confirm'),
                  style: PlanoraTypography.labelLarge.copyWith(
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
    );

    return Container(
      height: containerHeight,
      constraints: isInline ? const BoxConstraints(maxWidth: 460) : null,
      decoration: BoxDecoration(
        color: PlanoraColors.surface,
        borderRadius: containerRadius,
        border: isBottomSheet
            ? null
            : Border.all(
                color: isInline
                    ? PlanoraColors.accentBorder
                    : PlanoraColors.border,
              ),
        boxShadow: isInline ? PlanoraShadows.card : null,
      ),
      child: Column(
        children: [
          // Drag handle (mobile bottom sheet only)
          if (isBottomSheet) ...[
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: PlanoraColors.borderStrong,
                borderRadius: PlanoraRadii.pillBorder,
              ),
            ),
          ],

          // Header row: "How long would you like to stay?" + Flexible Days toggle
          Padding(
            padding: EdgeInsets.fromLTRB(
              isInline ? 18 : 22,
              isInline ? 16 : 18,
              isInline ? 16 : 18,
              10,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'How long would you like to stay?',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: PlanoraTypography.headlineMedium.copyWith(
                      fontSize: isInline ? 18 : 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                InkWell(
                  key: const ValueKey('flexible-days-toggle'),
                  borderRadius: PlanoraRadii.pillBorder,
                  onTap: () => _setFlexibleMode(!_isFlexible),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
                    decoration: BoxDecoration(
                      color: _isFlexible
                          ? PlanoraColors.accentSoft
                          : PlanoraColors.surfaceSecondary,
                      borderRadius: PlanoraRadii.pillBorder,
                      border: Border.all(
                        color: _isFlexible
                            ? PlanoraColors.accentBorder
                            : PlanoraColors.border,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Transform.scale(
                          scale: 0.75,
                          child: Switch(
                            value: _isFlexible,
                            activeThumbColor: Colors.white,
                            activeTrackColor: PlanoraColors.accent,
                            inactiveThumbColor: Colors.white,
                            inactiveTrackColor: PlanoraColors.borderStrong,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            onChanged: _setFlexibleMode,
                          ),
                        ),
                        Text(
                          'Flexible Days',
                          style: PlanoraTypography.labelLarge.copyWith(
                            fontSize: 12,
                            color: _isFlexible
                                ? PlanoraColors.accentInk
                                : PlanoraColors.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Body: Specific Dates Calendar OR Flexible Days Wheel
          Expanded(
            child: _isFlexible
                ? _buildFlexibleWheelBody()
                : _buildSpecificCalendarBody(isInline: isInline),
          ),

          // Inline range error if user tries > 30 days
          if (_rangeError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: PlanoraColors.dangerSoft,
                  borderRadius: PlanoraRadii.smBorder,
                  border: Border.all(
                    color: PlanoraColors.danger.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      LucideIcons.circleAlert,
                      size: 15,
                      color: PlanoraColors.danger,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _rangeError!,
                        style: PlanoraTypography.bodySmall.copyWith(
                          color: PlanoraColors.danger,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // Pinned Bottom Confirm CTA
          if (isInline)
            confirmButton
          else
            SafeArea(top: false, child: confirmButton),
        ],
      ),
    );
  }

  Widget _buildFlexibleWheelBody() {
    final nights = _flexibleDays > 1 ? _flexibleDays - 1 : 0;
    final subtitle = _flexibleDays == 1
        ? '1 day · Day trip'
        : '$_flexibleDays days · $nights ${nights == 1 ? 'night' : 'nights'}';

    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  height: 224,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Center rounded highlight pill matching New Trip reference
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Container(
                  height: 64,
                  decoration: BoxDecoration(
                    color: PlanoraColors.accentSoft,
                    borderRadius: PlanoraRadii.pillBorder,
                    border: Border.all(color: PlanoraColors.accentBorder),
                  ),
                ),
              ),
              ListWheelScrollView.useDelegate(
                key: const ValueKey('flexible-days-wheel'),
                controller: _wheelCtrl,
                itemExtent: 64,
                perspective: 0.003,
                diameterRatio: 1.5,
                physics: const FixedExtentScrollPhysics(),
                onSelectedItemChanged: (idx) {
                  setState(() => _flexibleDays = idx + 1);
                },
                childDelegate: ListWheelChildBuilderDelegate(
                  childCount: 30,
                  builder: (context, index) {
                    final day = index + 1;
                    final isSelected = day == _flexibleDays;
                    return Center(
                      child: AnimatedDefaultTextStyle(
                        duration: PlanoraDurations.fast,
                        style: PlanoraTypography.displayHero.copyWith(
                          fontSize: isSelected ? 36 : 25,
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected
                              ? PlanoraColors.inkPrimary
                              : PlanoraColors.inkMuted.withValues(alpha: 0.65),
                        ),
                        child: Text('$day'),
                      ),
                    );
                  },
                ),
              ),
              // Accessible +/- controls overlaid at left/right edges for Desktop Web
              Positioned(
                left: 38,
                child: IconButton(
                  key: const ValueKey('flexible-days-minus'),
                  tooltip: 'Decrease days',
                  onPressed:
                      _flexibleDays > 1 ? () => _stepFlexibleDays(-1) : null,
                  icon: Icon(
                    LucideIcons.minus,
                    size: 18,
                    color: _flexibleDays > 1
                        ? PlanoraColors.inkSecondary
                        : PlanoraColors.borderStrong,
                  ),
                ),
              ),
              Positioned(
                right: 38,
                child: IconButton(
                  key: const ValueKey('flexible-days-plus'),
                  tooltip: 'Increase days',
                  onPressed:
                      _flexibleDays < 30 ? () => _stepFlexibleDays(1) : null,
                  icon: Icon(
                    LucideIcons.plus,
                    size: 18,
                    color: _flexibleDays < 30
                        ? PlanoraColors.inkSecondary
                        : PlanoraColors.borderStrong,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          subtitle,
          style: PlanoraTypography.monoTag.copyWith(
            fontSize: 12,
            color: PlanoraColors.inkSecondary,
          ),
        ),
                const SizedBox(height: 4),
                Text(
                  'Scroll or tap + / − to choose 1–30 days',
                  style: PlanoraTypography.bodySmall.copyWith(
                    color: PlanoraColors.inkMuted,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSpecificCalendarBody({required bool isInline}) {
    final horizontalPad = isInline ? 18.0 : 22.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(horizontalPad, 0, horizontalPad, 12),
          child: Text(
            _formatLocalTimezone(),
            style: PlanoraTypography.bodySmall.copyWith(
              color: PlanoraColors.inkMuted,
              fontSize: 12,
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.fromLTRB(
              isInline ? 14 : 18,
              14,
              isInline ? 14 : 18,
              20,
            ),
            itemCount: _months.length,
            itemBuilder: (context, idx) {
              final monthStart = _months[idx];
              return Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: _MonthCalendarGrid(
                  monthStart: monthStart,
                  today: _today,
                  startDate: _startDate,
                  endDate: _endDate,
                  onDateTap: _onDateTapped,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Renders one month grid with continuous rounded range pills.
class _MonthCalendarGrid extends StatelessWidget {
  const _MonthCalendarGrid({
    required this.monthStart,
    required this.today,
    required this.startDate,
    required this.endDate,
    required this.onDateTap,
  });

  final DateTime monthStart;
  final DateTime today;
  final DateTime? startDate;
  final DateTime? endDate;
  final ValueChanged<DateTime> onDateTap;

  static const List<String> _weekdays = [
    'Sun',
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
  ];

  @override
  Widget build(BuildContext context) {
    final daysInMonth =
        DateUtils.getDaysInMonth(monthStart.year, monthStart.month);
    // DateTime.weekday: Mon=1..Sun=7 -> convert so Sun=0..Sat=6
    final leadingBlanks = monthStart.weekday % 7;
    final totalCells = leadingBlanks + daysInMonth;
    final rowCount = (totalCells / 7).ceil();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 12),
          child: Text(
            DateFormat('MMMM yyyy').format(monthStart),
            style: PlanoraTypography.headlineMedium.copyWith(
              fontSize: 19,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Row(
          children: _weekdays
              .map(
                (w) => Expanded(
                  child: Center(
                    child: Text(
                      w,
                      style: PlanoraTypography.monoTag.copyWith(
                        fontSize: 11,
                        color: PlanoraColors.inkMuted,
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 8),
        ...List.generate(rowCount, (row) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: List.generate(7, (col) {
                final cellIndex = row * 7 + col;
                final dayNumber = cellIndex - leadingBlanks + 1;
                if (dayNumber < 1 || dayNumber > daysInMonth) {
                  return const Expanded(child: SizedBox(height: 44));
                }

                final date = DateTime(
                  monthStart.year,
                  monthStart.month,
                  dayNumber,
                );
                final isPast = date.isBefore(today);
                final isToday = DateUtils.isSameDay(date, today);
                final isStart =
                    startDate != null && DateUtils.isSameDay(date, startDate);
                final isEnd =
                    endDate != null && DateUtils.isSameDay(date, endDate);
                final hasRange = startDate != null &&
                    endDate != null &&
                    !DateUtils.isSameDay(startDate, endDate);
                final isBetween = hasRange &&
                    date.isAfter(startDate!) &&
                    date.isBefore(endDate!);

                final showLeftBand =
                    hasRange && (isEnd || isBetween) && col > 0;
                final showRightBand =
                    hasRange && (isStart || isBetween) && col < 6;
                final bandColor = PlanoraColors.accentSoft;

                return Expanded(
                  child: SizedBox(
                    height: 44,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        // Continuous range connector band
                        if (hasRange && (isStart || isEnd || isBetween))
                          Positioned.fill(
                            child: Row(
                              children: [
                                Expanded(
                                  child: Container(
                                    margin: const EdgeInsets.symmetric(
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: (isEnd || isBetween)
                                          ? bandColor
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.horizontal(
                                        left: !showLeftBand && isBetween
                                            ? const Radius.circular(20)
                                            : Radius.zero,
                                      ),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Container(
                                    margin: const EdgeInsets.symmetric(
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: (isStart || isBetween)
                                          ? bandColor
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.horizontal(
                                        right: !showRightBand && isBetween
                                            ? const Radius.circular(20)
                                            : Radius.zero,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                        // Interactive day circle
                        InkWell(
                          key: ValueKey(
                            'cal-${date.year}-${date.month}-${date.day}',
                          ),
                          customBorder: const CircleBorder(),
                          onTap: isPast ? null : () => onDateTap(date),
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: (isStart || isEnd)
                                  ? PlanoraColors.ctaDark
                                  : (isToday && !isBetween
                                      ? PlanoraColors.accentSoft
                                      : Colors.transparent),
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    '$dayNumber',
                                    style: PlanoraTypography.labelLarge.copyWith(
                                      fontSize: 14,
                                      fontWeight: (isStart || isEnd || isToday)
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: (isStart || isEnd)
                                          ? PlanoraColors.ctaDarkInk
                                          : (isBetween
                                              ? PlanoraColors.accentInk
                                              : (isPast
                                                  ? PlanoraColors.inkMuted
                                                      .withValues(alpha: 0.45)
                                                  : (isToday
                                                      ? PlanoraColors.accentInk
                                                      : PlanoraColors
                                                          .inkPrimary))),
                                    ),
                                  ),
                                  if (isToday &&
                                      !isStart &&
                                      !isEnd &&
                                      !isBetween)
                                    Text(
                                      'Today',
                                      style: PlanoraTypography.monoTag.copyWith(
                                        fontSize: 8,
                                        height: 1.0,
                                        color: PlanoraColors.accentInk,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ),
          );
        }),
      ],
    );
  }
}
