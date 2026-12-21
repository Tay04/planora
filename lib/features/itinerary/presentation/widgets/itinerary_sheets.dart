import 'dart:async';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/app_providers.dart';
import '../../../../core/theme/planora_colors.dart';
import '../../../../core/theme/planora_tokens.dart';
import '../../../../core/theme/planora_typography.dart';
import '../../../../core/utils/order_rank_utils.dart';
import '../../../../core/widgets/loading_button.dart';
import '../../../../core/widgets/planora_button.dart';
import '../../../../core/widgets/planora_status_tag.dart';
import '../../../ask_ai/presentation/widgets/ask_ai_preference_cards.dart';
import '../../../plan_hub/domain/trip_models.dart';
import '../../data/geo_weather_repository.dart';

/// ============================================================================
/// 1. Wheel Date Picker Bottom Sheet ("Move to" — Image 10)
/// ============================================================================
Future<int?> showMoveStopDaySheet(
  BuildContext context, {
  required Trip trip,
  required int currentDayIndex,
  String title = 'Move to which day?',
}) {
  return showModalBottomSheet<int>(
    context: context,
    backgroundColor: PlanoraColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(PlanoraRadii.card),
      ),
    ),
    builder: (ctx) => _MoveStopDayWheelSheet(
      trip: trip,
      currentDayIndex: currentDayIndex,
      title: title,
    ),
  );
}

class _MoveStopDayWheelSheet extends StatefulWidget {
  const _MoveStopDayWheelSheet({
    required this.trip,
    required this.currentDayIndex,
    required this.title,
  });

  final Trip trip;
  final int currentDayIndex;
  final String title;

  @override
  State<_MoveStopDayWheelSheet> createState() => _MoveStopDayWheelSheetState();
}

class _MoveStopDayWheelSheetState extends State<_MoveStopDayWheelSheet> {
  late final List<({int dayIndex, String label})> _options;
  late final FixedExtentScrollController _wheelCtrl;
  late int _selectedPos;

  @override
  void initState() {
    super.initState();
    _options = [
      for (int d = 1; d <= widget.trip.totalDays; d++)
        (dayIndex: d, label: 'Day $d · ${widget.trip.dayTabLabel(d)}'),
      (dayIndex: 0, label: 'Unscheduled'),
    ];
    final found = _options.indexWhere(
      (o) => o.dayIndex == widget.currentDayIndex,
    );
    _selectedPos = found >= 0 ? found : 0;
    _wheelCtrl = FixedExtentScrollController(initialItem: _selectedPos);
  }

  @override
  void dispose() {
    _wheelCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: PlanoraColors.borderStrong,
                borderRadius: PlanoraRadii.pillBorder,
              ),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                widget.title,
                style: PlanoraTypography.headlineMedium,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 184,
              child: CupertinoPicker(
                key: const ValueKey('move-day-wheel-picker'),
                scrollController: _wheelCtrl,
                itemExtent: 46,
                useMagnifier: true,
                magnification: 1.06,
                squeeze: 1.15,
                selectionOverlay: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: PlanoraColors.accentSoft.withValues(alpha: 0.65),
                    borderRadius: PlanoraRadii.mdBorder,
                    border: Border.all(color: PlanoraColors.accentBorder),
                  ),
                ),
                onSelectedItemChanged: (idx) =>
                    setState(() => _selectedPos = idx),
                children: _options.asMap().entries.map((entry) {
                  final isSelected = entry.key == _selectedPos;
                  return Center(
                    child: Text(
                      entry.value.label,
                      style: (isSelected
                              ? PlanoraTypography.titleMedium
                              : PlanoraTypography.bodyMedium)
                          .copyWith(
                        color: isSelected
                            ? PlanoraColors.accentInk
                            : PlanoraColors.inkMuted,
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: 54,
              height: 54,
              child: FilledButton(
                key: const ValueKey('move-day-confirm-btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: PlanoraColors.ctaDark,
                  foregroundColor: Colors.white,
                  shape: const CircleBorder(),
                  padding: EdgeInsets.zero,
                ),
                onPressed: () =>
                    Navigator.of(context).pop(_options[_selectedPos].dayIndex),
                child: const Icon(LucideIcons.check, size: 22),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// ============================================================================
/// 2. Add Stop Place Search Bottom Sheet (Image 13)
/// ============================================================================
Future<TripStop?> showPlaceSearchSheet(
  BuildContext context, {
  required Trip trip,
  required int initialDayIndex,
  required List<TripStop> allStops,
}) {
  return showModalBottomSheet<TripStop>(
    context: context,
    isScrollControlled: true,
    isDismissible: true,
    enableDrag: true,
    backgroundColor: PlanoraColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(PlanoraRadii.card),
      ),
    ),
    builder: (ctx) => _AddStopSearchBottomSheet(
      trip: trip,
      initialDayIndex: initialDayIndex,
      allStops: allStops,
    ),
  );
}

class _AddStopSearchBottomSheet extends ConsumerStatefulWidget {
  const _AddStopSearchBottomSheet({
    required this.trip,
    required this.initialDayIndex,
    required this.allStops,
  });

  final Trip trip;
  final int initialDayIndex;
  final List<TripStop> allStops;

  @override
  ConsumerState<_AddStopSearchBottomSheet> createState() =>
      _AddStopSearchBottomSheetState();
}

class _AddStopSearchBottomSheetState
    extends ConsumerState<_AddStopSearchBottomSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  late int _targetDayIndex;
  Timer? _debounce;
  List<PlaceSuggestion> _results = const [];
  bool _searching = false;
  bool _adding = false;
  final Set<String> _addingPlaceKeys = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _targetDayIndex =
        widget.initialDayIndex < 0 ? 1 : widget.initialDayIndex;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  String _dayPillLabel() {
    if (_targetDayIndex == 0) return 'Adding to Unscheduled';
    return 'Adding to ${widget.trip.dayTabLabel(_targetDayIndex)}';
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final q = value.trim();
    if (q.length < 2) {
      setState(() {
        _results = const [];
        _searching = false;
        _error = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 320), () async {
      if (!mounted) return;
      setState(() {
        _searching = true;
        _error = null;
      });
      try {
        final found = await ref
            .read(geoWeatherRepositoryProvider)
            .searchPlaces(
              query: q,
              lat: widget.trip.destination.lat != 0
                  ? widget.trip.destination.lat
                  : null,
              lng: widget.trip.destination.lng != 0
                  ? widget.trip.destination.lng
                  : null,
            );
        if (!mounted) return;
        setState(() {
          _results = found;
          _searching = false;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _searching = false;
          _error = 'Unable to search places right now. Please try again.';
        });
      }
    });
  }

  Future<void> _switchTargetDay() async {
    final chosen = await showMoveStopDaySheet(
      context,
      trip: widget.trip,
      currentDayIndex: _targetDayIndex,
      title: 'Add stop to which day?',
    );
    if (chosen != null && mounted) {
      setState(() => _targetDayIndex = chosen);
    }
  }

  Future<void> _addPlaceDirectly(PlaceSuggestion place) async {
    final dedupeKey =
        '${place.placeId}:${place.title.toLowerCase()}:${place.lat}:${place.lng}';
    if (_adding || _addingPlaceKeys.contains(dedupeKey)) return;

    setState(() {
      _adding = true;
      _addingPlaceKeys.add(dedupeKey);
      _error = null;
    });

    try {
      final dayStops = widget.allStops
          .where((s) => s.dayIndex == _targetDayIndex)
          .toList();
      final nextRank = OrderRankUtils.computeAppendRank(
        dayStops.map((s) => s.orderRank).toList(),
      );
      final uid = ref.read(authStateProvider).value?.uid ?? '';

      // Pick a sensible non-overlapping default start/end time based on existing stops
      final baseHour = (9 + dayStops.length * 2).clamp(9, 20);
      final endHour = (baseHour + 1).clamp(10, 21);
      final startTime = '${baseHour.toString().padLeft(2, '0')}:00';
      final endTime = '${endHour.toString().padLeft(2, '0')}:00';

      final created = await ref.read(tripRepositoryProvider).addStop(
            widget.trip.id,
            TripStop(
              id: '',
              dayIndex: _targetDayIndex,
              orderRank: nextRank,
              title: place.title,
              category: place.category.isNotEmpty ? place.category : 'Landmark',
              startTime: startTime,
              endTime: endTime,
              note: '',
              address: place.address,
              lat: place.lat,
              lng: place.lng,
              updatedBy: uid,
            ),
          );
      if (!mounted) return;
      Navigator.of(context).pop(created);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _adding = false;
        _addingPlaceKeys.remove(dedupeKey);
        _error = 'Unable to add "${place.title}": $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.78;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: PlanoraColors.borderStrong,
                      borderRadius: PlanoraRadii.pillBorder,
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Target Day Selector Pill (sheet dismisses via drag handle, outside tap, or Back)
                InkWell(
                  key: const ValueKey('place-search-day-selector'),
                  borderRadius: PlanoraRadii.pillBorder,
                  onTap: _switchTargetDay,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: PlanoraColors.accentSoft,
                      borderRadius: PlanoraRadii.pillBorder,
                      border: Border.all(color: PlanoraColors.accentBorder),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _dayPillLabel(),
                          style: PlanoraTypography.labelLarge.copyWith(
                            fontSize: 12.5,
                            color: PlanoraColors.accentInk,
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          LucideIcons.chevronDown,
                          size: 14,
                          color: PlanoraColors.accentInk,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Search Places Input (auto-focus opens keyboard immediately)
                TextField(
                  key: const ValueKey('place-search-input'),
                  controller: _searchCtrl,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onChanged: _onQueryChanged,
                  style: PlanoraTypography.bodyMedium,
                  decoration: InputDecoration(
                    hintText: 'Search places',
                    hintStyle: PlanoraTypography.bodyMedium.copyWith(
                      color: PlanoraColors.inkMuted,
                    ),
                    prefixIcon: const Icon(
                      LucideIcons.search,
                      size: 18,
                      color: PlanoraColors.accentInk,
                    ),
                    suffixIcon: _searching
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : (_searchCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(LucideIcons.x, size: 16),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  _onQueryChanged('');
                                },
                              )
                            : null),
                    filled: true,
                    fillColor: PlanoraColors.surfaceSecondary,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: PlanoraRadii.mdBorder,
                      borderSide: const BorderSide(color: PlanoraColors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: PlanoraRadii.mdBorder,
                      borderSide: const BorderSide(color: PlanoraColors.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: PlanoraRadii.mdBorder,
                      borderSide: const BorderSide(
                        color: PlanoraColors.accent,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),

                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: PlanoraTypography.bodySmall.copyWith(
                      color: PlanoraColors.danger,
                    ),
                  ),
                ],
                const SizedBox(height: 10),

                // Live Search Results List (tap once -> instant add)
                if (_results.isNotEmpty)
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: _results.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, idx) {
                        final place = _results[idx];
                        return InkWell(
                          key: ValueKey('place-search-result-${place.placeId}'),
                          onTap: _adding ? null : () => _addPlaceDirectly(place),
                          borderRadius: PlanoraRadii.smBorder,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 10,
                              horizontal: 4,
                            ),
                            child: Row(
                              children: [
                                PlanoraStopThumbnail(
                                  imageUrl: null,
                                  category: place.category,
                                  size: 46,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        place.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PlanoraTypography.titleSmall,
                                      ),
                                      const SizedBox(height: 2),
                                      Row(
                                        children: [
                                          PlanoraStatusTag(
                                            label: place.category.isNotEmpty
                                                ? place.category
                                                : 'Place',
                                            tone: PlanoraTagTone.sage,
                                          ),
                                          if (place.address.isNotEmpty) ...[
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: Text(
                                                place.address,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style:
                                                    PlanoraTypography.bodySmall,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  width: 30,
                                  height: 30,
                                  decoration: const BoxDecoration(
                                    color: PlanoraColors.accentSoft,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    LucideIcons.plus,
                                    size: 16,
                                    color: PlanoraColors.accentInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  )
                else if (!_searching && _searchCtrl.text.trim().length >= 2)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Center(
                      child: Text(
                        'No places found for "${_searchCtrl.text.trim()}". Try another landmark, neighborhood, or restaurant name.',
                        textAlign: TextAlign.center,
                        style: PlanoraTypography.bodySmall,
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      'Type a landmark, cafe, or attraction in ${widget.trip.destination.city} and tap a result to add it right away.',
                      style: PlanoraTypography.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// ============================================================================
/// 3. Edit Activity Bottom Sheet (Images 14–15)
/// ============================================================================
Future<TripStop?> showEditActivitySheet(
  BuildContext context, {
  required Trip trip,
  required TripStop stop,
}) {
  return showModalBottomSheet<TripStop>(
    context: context,
    isScrollControlled: true,
    isDismissible: true,
    enableDrag: true,
    backgroundColor: PlanoraColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(PlanoraRadii.card),
      ),
    ),
    builder: (ctx) => _EditActivityBottomSheet(trip: trip, stop: stop),
  );
}

class _EditActivityBottomSheet extends ConsumerStatefulWidget {
  const _EditActivityBottomSheet({
    required this.trip,
    required this.stop,
  });

  final Trip trip;
  final TripStop stop;

  @override
  ConsumerState<_EditActivityBottomSheet> createState() =>
      _EditActivityBottomSheetState();
}

class _EditActivityBottomSheetState
    extends ConsumerState<_EditActivityBottomSheet> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _notesCtrl;
  late final FixedExtentScrollController _startHourCtrl;
  late final FixedExtentScrollController _startMinCtrl;
  late final FixedExtentScrollController _endHourCtrl;
  late final FixedExtentScrollController _endMinCtrl;

  bool _hasTime = true;
  late int _startHour;
  late int _startMin;
  late int _endHour;
  late int _endMin;
  bool _showTimePicker = false;
  bool _saving = false;
  bool _saveSuccess = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.stop.title);
    _notesCtrl = TextEditingController(text: widget.stop.note);

    final startParsed = _parseHm(widget.stop.startTime);
    final endParsed = _parseHm(widget.stop.endTime);
    if (startParsed == null && endParsed == null) {
      _hasTime = false;
      _startHour = 9;
      _startMin = 0;
      _endHour = 10;
      _endMin = 30;
    } else {
      _hasTime = true;
      _startHour = startParsed?.$1 ?? 9;
      _startMin = startParsed?.$2 ?? 0;
      _endHour = endParsed?.$1 ?? ((_startHour + 1) % 24);
      _endMin = endParsed?.$2 ?? _startMin;
    }

    _startHourCtrl = FixedExtentScrollController(initialItem: _startHour.clamp(0, 23));
    _startMinCtrl = FixedExtentScrollController(initialItem: (_startMin ~/ 5).clamp(0, 11));
    _endHourCtrl = FixedExtentScrollController(initialItem: _endHour.clamp(0, 23));
    _endMinCtrl = FixedExtentScrollController(initialItem: (_endMin ~/ 5).clamp(0, 11));
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _notesCtrl.dispose();
    _startHourCtrl.dispose();
    _startMinCtrl.dispose();
    _endHourCtrl.dispose();
    _endMinCtrl.dispose();
    super.dispose();
  }

  (int, int)? _parseHm(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final parts = trimmed.split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
      return null;
    }
    return (h, m);
  }

  String _fmtHm(int h, int m) =>
      '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';

  bool get _isTimeOrderValid {
    if (!_hasTime) return true;
    final startTotal = _startHour * 60 + _startMin;
    final endTotal = _endHour * 60 + _endMin;
    return endTotal >= startTotal;
  }

  Future<void> _save() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Activity title cannot be empty.');
      return;
    }
    if (!_isTimeOrderValid) {
      setState(() => _error = 'End time cannot be earlier than start time.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final uid = ref.read(authStateProvider).value?.uid ?? widget.stop.updatedBy;
      // Preserve original address, lat, lng, and imageUrl untouched!
      final updated = widget.stop.copyWith(
        title: title,
        note: _notesCtrl.text.trim(),
        startTime: _hasTime ? _fmtHm(_startHour, _startMin) : '',
        endTime: _hasTime ? _fmtHm(_endHour, _endMin) : '',
        updatedBy: uid,
      );
      await ref
          .read(tripRepositoryProvider)
          .updateStop(widget.trip.id, updated);
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveSuccess = true;
      });
      await showBriefButtonSuccessBeat(context);
      if (!mounted) return;
      Navigator.of(context).pop(updated);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Unable to save activity: $e';
        _saving = false;
        _saveSuccess = false;
      });
    }
  }

  Widget _miniWheel({
    required FixedExtentScrollController controller,
    required int count,
    required ValueChanged<int> onChanged,
    int step = 1,
    required Key key,
  }) {
    final items = List.generate(count, (i) => i * step);
    return SizedBox(
      width: 48,
      height: 112,
      child: CupertinoPicker(
        key: key,
        scrollController: controller,
        itemExtent: 34,
        selectionOverlay: Container(
          decoration: BoxDecoration(
            color: PlanoraColors.accentSoft.withValues(alpha: 0.7),
            borderRadius: PlanoraRadii.smBorder,
          ),
        ),
        onSelectedItemChanged: (idx) => onChanged(items[idx]),
        children: items
            .map(
              (v) => Center(
                child: Text(
                  v.toString().padLeft(2, '0'),
                  style: PlanoraTypography.monoData.copyWith(fontSize: 15),
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final timeChipLabel = _hasTime
        ? '${_fmtHm(_startHour, _startMin)} – ${_fmtHm(_endHour, _endMin)}'
        : 'Add time';

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: PlanoraColors.borderStrong,
                    borderRadius: PlanoraRadii.pillBorder,
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Editable Activity Title (tap directly to edit; preserves address & coords)
              TextField(
                key: const ValueKey('edit-activity-title-input'),
                controller: _titleCtrl,
                style: PlanoraTypography.headlineMedium,
                decoration: InputDecoration(
                  hintText: 'Activity name',
                  hintStyle: PlanoraTypography.headlineMedium.copyWith(
                    color: PlanoraColors.inkMuted,
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 6,
                  ),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: const UnderlineInputBorder(
                    borderSide: BorderSide(
                      color: PlanoraColors.accent,
                      width: 1.5,
                    ),
                  ),
                ),
              ),
              if (widget.stop.address.isNotEmpty) ...[
                const SizedBox(height: 2),
                Row(
                  children: [
                    const Icon(
                      LucideIcons.mapPin,
                      size: 12,
                      color: PlanoraColors.inkMuted,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        widget.stop.address,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PlanoraTypography.bodySmall.copyWith(
                          color: PlanoraColors.inkMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),

              // Multi-line Notes field ("Add notes...")
              TextField(
                key: const ValueKey('edit-activity-notes-input'),
                controller: _notesCtrl,
                minLines: 3,
                maxLines: 5,
                style: PlanoraTypography.bodyMedium,
                decoration: InputDecoration(
                  hintText: 'Add notes...',
                  hintStyle: PlanoraTypography.bodyMedium.copyWith(
                    color: PlanoraColors.inkMuted,
                  ),
                  filled: true,
                  fillColor: PlanoraColors.surfaceSecondary,
                  contentPadding: const EdgeInsets.all(14),
                  border: OutlineInputBorder(
                    borderRadius: PlanoraRadii.mdBorder,
                    borderSide: const BorderSide(color: PlanoraColors.border),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: PlanoraRadii.mdBorder,
                    borderSide: const BorderSide(color: PlanoraColors.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: PlanoraRadii.mdBorder,
                    borderSide: const BorderSide(
                      color: PlanoraColors.accent,
                      width: 1.5,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Time Pill Row (toggles inline Start / End Time Picker)
              Row(
                children: [
                  InkWell(
                    key: const ValueKey('edit-activity-time-chip'),
                    borderRadius: PlanoraRadii.pillBorder,
                    onTap: () {
                      setState(() {
                        if (!_hasTime) _hasTime = true;
                        _showTimePicker = !_showTimePicker;
                        _error = null;
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: _showTimePicker
                            ? PlanoraColors.accentSoft
                            : PlanoraColors.surface,
                        borderRadius: PlanoraRadii.pillBorder,
                        border: Border.all(
                          color: _showTimePicker
                              ? PlanoraColors.accent
                              : PlanoraColors.borderStrong,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            LucideIcons.clock,
                            size: 14,
                            color: PlanoraColors.accentInk,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            timeChipLabel,
                            style: PlanoraTypography.labelLarge.copyWith(
                              fontSize: 12.5,
                              color: PlanoraColors.inkPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_hasTime) ...[
                    const SizedBox(width: 8),
                    TextButton(
                      key: const ValueKey('edit-activity-clear-time-btn'),
                      onPressed: () => setState(() {
                        _hasTime = false;
                        _showTimePicker = false;
                        _error = null;
                      }),
                      child: Text(
                        'Clear time',
                        style: PlanoraTypography.bodySmall.copyWith(
                          color: PlanoraColors.inkMuted,
                        ),
                      ),
                    ),
                  ],
                ],
              ),

              // Inline Start & End Time Picker (Image 15 style, Planora palette)
              if (_showTimePicker && _hasTime) ...[
                const SizedBox(height: 10),
                Container(
                  key: const ValueKey('edit-activity-time-picker-panel'),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: PlanoraColors.surfaceSecondary,
                    borderRadius: PlanoraRadii.cardBorder,
                    border: Border.all(color: PlanoraColors.borderStrong),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'SET TIME RANGE',
                            style: PlanoraTypography.monoKicker,
                          ),
                          Text(
                            '${_fmtHm(_startHour, _startMin)} to ${_fmtHm(_endHour, _endMin)}',
                            style: PlanoraTypography.monoTag.copyWith(
                              color: _isTimeOrderValid
                                  ? PlanoraColors.accentInk
                                  : PlanoraColors.danger,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _miniWheel(
                            key: const ValueKey('start-hour-wheel'),
                            controller: _startHourCtrl,
                            count: 24,
                            onChanged: (v) => setState(() {
                              _startHour = v;
                              _error = null;
                            }),
                          ),
                          Text(':', style: PlanoraTypography.titleMedium),
                          _miniWheel(
                            key: const ValueKey('start-min-wheel'),
                            controller: _startMinCtrl,
                            count: 12,
                            step: 5,
                            onChanged: (v) => setState(() {
                              _startMin = v;
                              _error = null;
                            }),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Text(
                              'to',
                              style: PlanoraTypography.bodySmall.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          _miniWheel(
                            key: const ValueKey('end-hour-wheel'),
                            controller: _endHourCtrl,
                            count: 24,
                            onChanged: (v) => setState(() {
                              _endHour = v;
                              _error = null;
                            }),
                          ),
                          Text(':', style: PlanoraTypography.titleMedium),
                          _miniWheel(
                            key: const ValueKey('end-min-wheel'),
                            controller: _endMinCtrl,
                            count: 12,
                            step: 5,
                            onChanged: (v) => setState(() {
                              _endMin = v;
                              _error = null;
                            }),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],

              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: PlanoraTypography.bodySmall.copyWith(
                    color: PlanoraColors.danger,
                  ),
                ),
              ],

              const SizedBox(height: 16),
              LoadingButton(
                key: const ValueKey('edit-activity-save-btn'),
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
    );
  }
}

/// ============================================================================
/// 4. Smooth Left-Swipe Action Wrapper ("Move to" & "Delete" ONLY — Image 9)
/// ============================================================================
class SwipeableActivityRow extends StatefulWidget {
  const SwipeableActivityRow({
    super.key,
    required this.stopId,
    required this.child,
    required this.onMoveTo,
    required this.onDelete,
    this.enabled = true,
  });

  final String stopId;
  final Widget child;
  final VoidCallback onMoveTo;
  final VoidCallback onDelete;
  final bool enabled;

  @override
  State<SwipeableActivityRow> createState() => _SwipeableActivityRowState();
}

class _SwipeableActivityRowState extends State<SwipeableActivityRow> {
  static const double _maxReveal = 132.0;
  double _offset = 0.0;

  void _close() {
    if (_offset != 0) setState(() => _offset = 0);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return widget.child;
    }
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: (details) {
        setState(() {
          _offset = (_offset + details.delta.dx).clamp(-_maxReveal, 0.0);
        });
      },
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        setState(() {
          if (velocity < -250 || _offset < -_maxReveal * 0.45) {
            _offset = -_maxReveal;
          } else {
            _offset = 0.0;
          }
        });
      },
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          // Revealed Swipe Actions (Move to + Delete ONLY)
          Positioned.fill(
            child: Align(
              alignment: Alignment.centerRight,
              child: Opacity(
                opacity: (_offset.abs() / _maxReveal).clamp(0.0, 1.0),
                child: Padding(
                  padding: const EdgeInsets.only(right: 4, bottom: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _SwipeActionCircle(
                        key: ValueKey('stop-swipe-move-${widget.stopId}'),
                        icon: LucideIcons.arrowRightCircle,
                        label: 'Move to',
                        backgroundColor: PlanoraColors.inkPrimary,
                        onTap: () {
                          _close();
                          widget.onMoveTo();
                        },
                      ),
                      const SizedBox(width: 10),
                      _SwipeActionCircle(
                        key: ValueKey('stop-swipe-delete-${widget.stopId}'),
                        icon: LucideIcons.trash2,
                        label: 'Delete',
                        backgroundColor: PlanoraColors.danger,
                        onTap: () {
                          _close();
                          widget.onDelete();
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Foreground Card
          AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOut,
            transform: Matrix4.translationValues(_offset, 0, 0),
            child: GestureDetector(
              onTap: _offset < 0 ? _close : null,
              child: widget.child,
            ),
          ),
        ],
      ),
    );
  }
}

class _SwipeActionCircle extends StatelessWidget {
  const _SwipeActionCircle({
    super.key,
    required this.icon,
    required this.label,
    required this.backgroundColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color backgroundColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: backgroundColor,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 18, color: Colors.white),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: PlanoraTypography.bodySmall.copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: PlanoraColors.inkSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
