import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../../../core/network/planora_api_client.dart';
import '../../../core/responsive/planora_breakpoints.dart';
import '../../../core/theme/planora_assets.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/utils/planora_image_picker.dart';
import '../../../core/widgets/animated_image_preview.dart';
import '../../../core/widgets/animated_navigation_arrow.dart';
import '../../../core/widgets/animated_number_pop_in.dart';
import '../../../core/widgets/error_shake.dart';
import '../../../core/widgets/loading_button.dart';
import '../../../core/widgets/planora_button.dart';
import '../../../core/widgets/planora_card.dart';
import '../../../core/widgets/planora_duration_picker.dart';
import '../../../core/widgets/planora_image_source_sheet.dart';
import '../../../core/widgets/planora_menu_dropdown.dart';
import '../../../core/widgets/planora_status_tag.dart';
import '../../../core/widgets/planora_text_field.dart';
import '../../../core/widgets/planora_user_avatar.dart';
import '../../expense_tracker/domain/expense_models.dart';
import '../../plan_hub/domain/trip_models.dart';
import 'widgets/invite_companions_dialog.dart';

/// Plan Settings screen (`/plan/:tripId/settings`):
/// - Sticky AppBar: Back | Plan Settings (centered) | Save (enabled only with valid edits)
/// - Compact two-square Cover Photo section (+ upload tile & Cover thumbnail) with progress & retry
/// - Plan Title & Trip Dates (overflow stops moved safely to Unscheduled)
/// - Dedicated Version History entry row (`/plan/:tripId/versions`)
/// - Manage Members & Owner-only Move Trip to Trash (removes invited members & revokes invite links)
class PlanSettingsScreen extends ConsumerStatefulWidget {
  const PlanSettingsScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<PlanSettingsScreen> createState() => _PlanSettingsScreenState();
}

class _PlanSettingsScreenState extends ConsumerState<PlanSettingsScreen> {
  final TextEditingController _titleCtrl = TextEditingController();
  bool _hydrated = false;
  bool _saving = false;
  bool _saveSuccess = false;
  bool _uploadingCover = false;
  double _uploadProgress = 0;
  String? _error;
  String? _titleError;
  int _titleShakeTrigger = 0;

  String? _coverPhotoUrl;
  bool _coverRemoved = false;
  Uint8List? _pendingPreviewBytes;
  PickedImageData? _pendingCoverImage;
  PickedImageData? _lastPickedImage;
  bool _canRetryUpload = false;

  late TravelDateMode _dateMode;
  DateTime? _startDate;
  DateTime? _endDate;
  int _tripDuration = 1;
  int _groupSize = 1;
  int _travellersPopInToken = 0;
  final Map<String, String> _draftMemberRoles = {};

  @override
  void initState() {
    super.initState();
    _titleCtrl.addListener(_onFieldChanged);
  }

  void _onFieldChanged() {
    if (!mounted) return;
    if (_titleError != null && _titleCtrl.text.trim().isNotEmpty) {
      _titleError = null;
    }
    setState(() {});
  }

  @override
  void dispose() {
    _titleCtrl.removeListener(_onFieldChanged);
    _titleCtrl.dispose();
    super.dispose();
  }

  void _hydrateFromTrip(Trip trip) {
    if (_hydrated) return;
    _hydrated = true;
    _titleCtrl.text = trip.title;
    _coverPhotoUrl = trip.coverPhotoUrl;
    _coverRemoved = false;
    _pendingPreviewBytes = null;
    _dateMode = trip.travelDateMode;
    _startDate = trip.startDate;
    _endDate = trip.endDate;
    _tripDuration = trip.totalDays;
    _groupSize = trip.effectiveTravellerCount;
  }

  bool _sameDate(DateTime? a, DateTime? b) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  bool _hasPlanContentChanges(Trip trip) {
    final trimmedTitle = _titleCtrl.text.trim();
    final titleChanged = trimmedTitle != trip.title.trim();
    final effectiveCover = _coverRemoved ? null : _coverPhotoUrl;
    final coverChanged =
        effectiveCover != trip.coverPhotoUrl || _pendingCoverImage != null;
    final dateModeChanged = _dateMode != trip.travelDateMode;
    final durationChanged = _tripDuration != trip.totalDays;
    final travellersChanged = _groupSize != trip.effectiveTravellerCount;
    final datesChanged = _dateMode == TravelDateMode.specificDates &&
        (!_sameDate(_startDate, trip.startDate) ||
            !_sameDate(_endDate, trip.endDate));
    return titleChanged ||
        coverChanged ||
        dateModeChanged ||
        durationChanged ||
        travellersChanged ||
        datesChanged;
  }

  bool _hasMemberRoleChanges(Trip trip) {
    for (final entry in _draftMemberRoles.entries) {
      final live = trip.members[entry.key];
      if (live == null || entry.key == trip.createdBy) continue;
      if (live.role.trim().toLowerCase() != entry.value.trim().toLowerCase()) {
        return true;
      }
    }
    return false;
  }

  bool _hasChanges(Trip trip) =>
      _hasPlanContentChanges(trip) || _hasMemberRoleChanges(trip);

  bool _canSave(Trip trip, String? currentUid) {
    if (!trip.canEdit(currentUid)) return false;
    return !_saving &&
        !_uploadingCover &&
        _titleCtrl.text.trim().isNotEmpty &&
        _hasChanges(trip);
  }

  String _formattedDraftDates() {
    if (_dateMode == TravelDateMode.flexibleDuration ||
        _startDate == null ||
        _endDate == null) {
      return 'Flexible · $_tripDuration ${_tripDuration == 1 ? 'Day' : 'Days'}';
    }
    final fmt = DateFormat('MMM d, yyyy');
    if (_tripDuration == 1) {
      return '${fmt.format(_startDate!)} · 1 Day';
    }
    return '${DateFormat('MMM d').format(_startDate!)} – ${fmt.format(_endDate!)} · $_tripDuration Days';
  }

  Future<void> _pickCoverPhoto() async {
    if (_uploadingCover || _saving) return;
    setState(() {
      _error = null;
      _canRetryUpload = false;
    });
    try {
      final picked = await showPlanoraImageSourceSheet(
        context,
        title: 'Cover Photo',
        subtitle: 'Choose a cover photo from your library or take a new one.',
      );
      if (picked == null || !mounted) return;
      // Show local preview immediately; upload to Cloudinary only on Save.
      setState(() {
        _pendingCoverImage = picked;
        _lastPickedImage = picked;
        _pendingPreviewBytes = picked.bytes;
        _coverRemoved = false;
        _error = null;
        _canRetryUpload = false;
      });
    } on PlanoraCameraException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _canRetryUpload = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _canRetryUpload = false;
      });
    }
  }

  Future<String?> _uploadPickedCover(PickedImageData picked) async {
    setState(() {
      _uploadingCover = true;
      _uploadProgress = 0.08;
      _error = null;
      _canRetryUpload = false;
      _lastPickedImage = picked;
      _pendingPreviewBytes = picked.bytes;
    });
    try {
      final url = await ref
          .read(phase4ToolsRepositoryProvider)
          .uploadImageStrict(
            picked,
            folder: 'covers',
            onProgress: (p) {
              if (!mounted) return;
              setState(() => _uploadProgress = p.clamp(0.08, 0.98));
            },
          );
      if (!mounted) return null;
      setState(() {
        _coverPhotoUrl = url;
        _pendingCoverImage = null;
        _coverRemoved = false;
        _uploadingCover = false;
        _uploadProgress = 1.0;
        _canRetryUpload = false;
      });
      return url;
    } on ApiException catch (e) {
      if (!mounted) return null;
      setState(() {
        _uploadingCover = false;
        _uploadProgress = 0;
        _error = e.message;
        _canRetryUpload = true;
      });
      return null;
    } catch (e) {
      if (!mounted) return null;
      setState(() {
        _uploadingCover = false;
        _uploadProgress = 0;
        _error = 'Unable to upload cover photo: $e';
        _canRetryUpload = true;
      });
      return null;
    }
  }

  Future<void> _openDatePicker() async {
    final initial = _dateMode == TravelDateMode.flexibleDuration ||
            _startDate == null ||
            _endDate == null
        ? PlanoraDurationSelection.flexible(days: _tripDuration.clamp(1, 30))
        : PlanoraDurationSelection.specific(
            startDate: _startDate!,
            endDate: _endDate!,
          );

    final isWide = MediaQuery.sizeOf(context).width >= 640;
    PlanoraDurationSelection? picked;

    if (isWide) {
      picked = await showDialog<PlanoraDurationSelection>(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: PlanoraColors.surface,
          shape: const RoundedRectangleBorder(
            borderRadius: PlanoraRadii.cardBorder,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460, maxHeight: 620),
            child: PlanoraDurationPicker(
              presentation: PlanoraDurationPickerPresentation.dialog,
              initialFlexible: _dateMode == TravelDateMode.flexibleDuration,
              initialSelection: initial,
              onConfirm: (sel) => Navigator.of(ctx).pop(sel),
            ),
          ),
        ),
      );
    } else {
      picked = await showModalBottomSheet<PlanoraDurationSelection>(
        context: context,
        isScrollControlled: true,
        backgroundColor: PlanoraColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(PlanoraRadii.card),
          ),
        ),
        builder: (ctx) => SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.78,
          child: PlanoraDurationPicker(
            presentation: PlanoraDurationPickerPresentation.bottomSheet,
            initialFlexible: _dateMode == TravelDateMode.flexibleDuration,
            initialSelection: initial,
            onConfirm: (sel) => Navigator.of(ctx).pop(sel),
          ),
        ),
      );
    }

    if (picked == null || !mounted) return;
    setState(() {
      _dateMode = picked!.mode;
      _startDate = picked.startDate;
      _endDate = picked.endDate;
      _tripDuration = picked.totalDays;
    });
  }

  String _buildChangeSummary(Trip trip) {
    final parts = <String>[];
    final effectiveCover = _coverRemoved ? null : _coverPhotoUrl;
    if (effectiveCover != trip.coverPhotoUrl) {
      parts.add(
        effectiveCover == null
            ? 'Removed the cover photo.'
            : 'Updated the cover photo.',
      );
    }
    if (_titleCtrl.text.trim() != trip.title.trim()) {
      parts.add('Changed the trip title to "${_titleCtrl.text.trim()}".');
    }
    final dateChanged = _dateMode != trip.travelDateMode ||
        _tripDuration != trip.totalDays ||
        (_dateMode == TravelDateMode.specificDates &&
            (!_sameDate(_startDate, trip.startDate) ||
                !_sameDate(_endDate, trip.endDate)));
    if (dateChanged) {
      parts.add('Changed trip dates to ${_formattedDraftDates()}.');
    }
    if (_groupSize != trip.effectiveTravellerCount) {
      parts.add(
        'Updated travellers to $_groupSize ${_groupSize == 1 ? 'traveller' : 'travellers'}.',
      );
    }
    return parts.isEmpty ? 'Updated plan settings.' : parts.join(' · ');
  }

  Future<void> _refreshDateDependentPrices(
    Trip updatedTrip,
    List<TripStop> affectedStops,
  ) async {
    if (affectedStops.isEmpty) return;
    try {
      final places = affectedStops.map((s) {
        String? travelDate;
        if (!updatedTrip.isFlexible &&
            updatedTrip.startDate != null &&
            s.dayIndex >= 1) {
          travelDate = DateFormat('yyyy-MM-dd').format(
            updatedTrip.startDate!.add(Duration(days: s.dayIndex - 1)),
          );
        }
        return <String, dynamic>{
          'placeId': s.id,
          'placeName': s.title.trim(),
          'city': updatedTrip.destination.city.trim(),
          'country': updatedTrip.destination.country.trim(),
          'category': s.category.trim(),
          'travelDate': ?travelDate,
          'ticketType': 'adult',
        };
      }).toList();

      final researched = await ref
          .read(askAiRepositoryProvider)
          .researchPlacePricing(places: places);
      if (researched.isEmpty) return;

      final repo = ref.read(tripRepositoryProvider);
      for (final s in affectedStops) {
        final nextPricing =
            researched[s.id] ?? researched[s.title.trim().toLowerCase()];
        if (nextPricing != null) {
          await repo.updateStop(
            updatedTrip.id,
            s.copyWith(pricing: nextPricing),
          );
        }
      }
    } catch (_) {
      // Non-fatal: trip date update is already persisted.
    }
  }

  Future<void> _saveChanges(Trip trip, List<TripStop> allStops) async {
    final currentUid = ref.read(authStateProvider).value?.uid;
    if (_saving || !_canSave(trip, currentUid)) return;
    final newTitle = _titleCtrl.text.trim();
    if (newTitle.isEmpty) {
      setState(() {
        _titleError = 'Please enter a valid plan title.';
        _titleShakeTrigger++;
      });
      return;
    }

    // If Owner changed Number of Travellers and a trip budget is set,
    // preview the recalculated Personal/Group budget and require explicit confirmation
    // so group budget is never silently altered.
    final travellersChanged = _groupSize != trip.effectiveTravellerCount;
    if (travellersChanged && trip.isOwner(currentUid)) {
      final currency = trip.ledgerConfig.settlementCurrency;
      final fxBundle = ref.read(fxRatesProvider(currency)).value;
      final fxRate = fxBundle?.strictRateToBase(trip.effectiveBudgetCurrency);
      final currentBreakdown = trip.resolveBudgetBreakdown(
        fxRateToSettlement: fxRate,
      );
      if (currentBreakdown.enteredBudgetMinor > 0) {
        final nextBreakdown = ExpenseMath.computeTripBudgetBreakdown(
          enteredBudgetMinor: trip.effectiveEnteredBudgetMinor,
          enteredCurrency: trip.effectiveBudgetCurrency,
          settlementCurrency: currency,
          isPerPerson: _groupSize > 1 && trip.isPerPersonBudget,
          travellerCount: _groupSize,
          fxRateToSettlement: fxRate,
        );
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: PlanoraColors.surface,
            shape: const RoundedRectangleBorder(
              borderRadius: PlanoraRadii.cardBorder,
              side: BorderSide(color: PlanoraColors.border),
            ),
            title: Text(
              'Confirm Budget Recalculation',
              style: PlanoraTypography.headlineMedium,
            ),
            content: Text(
              'Changing travellers from ${trip.effectiveTravellerCount} to $_groupSize updates your budget allocation:\n\n'
              'Personal Budget: ${ExpenseMath.formatSymbolMinor(nextBreakdown.personalBudgetMinor, currency)}\n'
              'Group Budget: ${ExpenseMath.formatSymbolMinor(nextBreakdown.groupBudgetMinor, currency)}\n\n'
              'Existing expenses and split records will remain untouched.',
              style: PlanoraTypography.bodySmall,
            ),
            actions: [
              PlanoraButton(
                label: 'Cancel',
                variant: PlanoraButtonVariant.ghost,
                compact: true,
                onPressed: () => Navigator.of(ctx).pop(false),
              ),
              PlanoraButton(
                key: const ValueKey('confirm-travellers-budget-btn'),
                label: 'Confirm',
                variant: PlanoraButtonVariant.primary,
                compact: true,
                onPressed: () => Navigator.of(ctx).pop(true),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
      }
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      // Upload pending cover photo to Cloudinary only when user clicks Save.
      if (!_coverRemoved && _pendingCoverImage != null) {
        final uploadedUrl = await _uploadPickedCover(_pendingCoverImage!);
        if (uploadedUrl == null || !mounted) {
          if (mounted) setState(() => _saving = false);
          return;
        }
      }

      final repo = ref.read(tripRepositoryProvider);
      final actor = await resolveVersionActor(ref, trip);
      final actorUid = actor.uid;
      final actorName = actor.name;
      final actorInitials = actor.initials;
      final actorPhotoUrl = actor.photoUrl;
      final isOwner = trip.isOwner(actorUid);
      final planContentChanged = _hasPlanContentChanges(trip);
      final memberRolesChanged = isOwner && _hasMemberRoleChanges(trip);

      // Never delete stops if trip duration shortened — move overflow stops to Unscheduled (day 0)
      final overflowStops =
          allStops.where((s) => s.dayIndex > _tripDuration).toList();
      final updatedStopsList = allStops
          .map(
            (s) => s.dayIndex > _tripDuration
                ? s.copyWith(dayIndex: 0, updatedBy: actorUid)
                : s,
          )
          .toList();

      if (overflowStops.isNotEmpty) {
        final movedStops = overflowStops
            .map((s) => s.copyWith(dayIndex: 0, updatedBy: actorUid))
            .toList();
        await repo.batchCommitItineraryEdits(
          tripId: trip.id,
          updatedStops: movedStops,
          deletedStopIds: const [],
        );
      }

      // Build updated members map atomically if Owner edited any member roles
      Map<String, TripMember> updatedMembers = trip.members;
      if (memberRolesChanged) {
        updatedMembers = Map<String, TripMember>.from(trip.members);
        for (final entry in _draftMemberRoles.entries) {
          final existing = updatedMembers[entry.key];
          if (existing == null || entry.key == trip.createdBy) continue;
          final normalizedRole =
              entry.value.trim().toLowerCase() == 'viewer' ? 'viewer' : 'editor';
          updatedMembers[entry.key] = TripMember(
            uid: existing.uid,
            name: existing.name,
            initials: existing.initials,
            role: normalizedRole,
            photoUrl: existing.photoUrl,
          );
        }
      }

      final updatedTrip = trip.copyWith(
        title: newTitle,
        travelDateMode: _dateMode,
        startDate:
            _dateMode == TravelDateMode.specificDates ? _startDate : null,
        endDate: _dateMode == TravelDateMode.specificDates ? _endDate : null,
        clearDates: _dateMode == TravelDateMode.flexibleDuration,
        tripDuration: _tripDuration,
        groupSize: isOwner ? _groupSize : trip.groupSize,
        coverPhotoUrl: _coverRemoved ? null : _coverPhotoUrl,
        clearCoverPhoto: _coverRemoved,
        members: updatedMembers,
        updatedAt: DateTime.now(),
      );
      final syncedStatusTrip = updatedTrip.copyWith(
        status: updatedTrip.effectiveStatus(),
      );
      await repo.updateTrip(syncedStatusTrip);

      // Refresh date-dependent stop prices in background only when travel dates changed
      final datesChanged = _dateMode != trip.travelDateMode ||
          (_dateMode == TravelDateMode.specificDates &&
              (!_sameDate(_startDate, trip.startDate) ||
                  !_sameDate(_endDate, trip.endDate)));
      if (datesChanged) {
        final affectedStops = updatedStopsList
            .where((s) =>
                s.dayIndex >= 1 &&
                (s.pricing == null || s.pricing!.dateDependent))
            .toList();
        if (affectedStops.isNotEmpty) {
          unawaited(_refreshDateDependentPrices(syncedStatusTrip, affectedStops));
        }
      }

      // Record auto-version when plan content changed (preserving pre-edit checkpoint!)
      if (planContentChanged || overflowStops.isNotEmpty) {
        await repo.recordAutoVersion(
          trip: syncedStatusTrip,
          stops: updatedStopsList,
          beforeTrip: trip,
          beforeStops: allStops,
          summary: _buildChangeSummary(trip),
          savedByUid: actorUid,
          savedByName: actorName,
          savedByInitials: actorInitials,
          savedByPhotoUrl: actorPhotoUrl,
        );
      }

      if (!mounted) return;
      _draftMemberRoles.clear();
      setState(() {
        _saving = false;
        _saveSuccess = true;
      });
      await showBriefButtonSuccessBeat(context);
      if (!mounted) return;
      final overflowMsg = overflowStops.isNotEmpty
          ? ' (${overflowStops.length} ${overflowStops.length == 1 ? 'stop' : 'stops'} moved to Unscheduled)'
          : '';
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Plan settings saved$overflowMsg')),
      );
      if (context.canPop()) {
        context.pop(true);
      } else {
        context.go('/plan/${trip.id}');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Unable to save settings: $e';
        _saving = false;
        _saveSuccess = false;
      });
    }
  }

  Future<void> _handleBackAttempt(Trip? trip) async {
    if (trip != null && _hasChanges(trip) && !_saving) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: PlanoraColors.surface,
          shape: const RoundedRectangleBorder(
            borderRadius: PlanoraRadii.cardBorder,
          ),
          title: Text(
            'Discard unsaved changes?',
            style: PlanoraTypography.headlineMedium,
          ),
          content: Text(
            'You have unsaved changes in Plan Settings. Leave without saving?',
            style: PlanoraTypography.bodySmall,
          ),
          actions: [
            PlanoraButton(
              label: 'Keep Editing',
              variant: PlanoraButtonVariant.ghost,
              compact: true,
              onPressed: () => Navigator.of(ctx).pop(false),
            ),
            PlanoraButton(
              key: const ValueKey('plan-settings-discard-btn'),
              label: 'Discard',
              hasError: true,
              compact: true,
              onPressed: () => Navigator.of(ctx).pop(true),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/plan/${widget.tripId}');
    }
  }

  Future<void> _confirmRemoveMember(Trip trip, TripMember member) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PlanoraColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: PlanoraRadii.cardBorder,
        ),
        title: Text('Remove Member?', style: PlanoraTypography.headlineMedium),
        content: Text(
          'Remove ${member.name} from "${trip.title}"? They will no longer have access to this trip plan.',
          style: PlanoraTypography.bodySmall,
        ),
        actions: [
          PlanoraButton(
            label: 'Cancel',
            variant: PlanoraButtonVariant.ghost,
            compact: true,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          PlanoraButton(
            label: 'Remove',
            hasError: true,
            compact: true,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    await ref.read(tripRepositoryProvider).removeTripMember(
          tripId: trip.id,
          memberUid: member.uid,
        );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Removed ${member.name} from trip')),
      );
    }
  }

  Future<void> _confirmDeleteTrip(Trip trip, String currentUid) async {
    if (currentUid != trip.createdBy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PlanoraColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: PlanoraRadii.cardBorder,
        ),
        title: Text(
          'Move this trip to trash?',
          style: PlanoraTypography.headlineMedium,
        ),
        content: Text(
          'All invited members will be removed from this trip. You can restore the trip from Plan Trash.',
          style: PlanoraTypography.bodySmall,
        ),
        actions: [
          PlanoraButton(
            label: 'Cancel',
            variant: PlanoraButtonVariant.ghost,
            compact: true,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          PlanoraButton(
            key: const ValueKey('confirm-delete-trip-btn'),
            label: 'Confirm',
            hasError: true,
            compact: true,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    // 1. Revoke existing invite links (best-effort if backend unreachable)
    try {
      await ref.read(inviteRepositoryProvider).revokeTripInvites(trip.id);
    } catch (_) {
      // Backend also rejects invites for trashed trips as defense-in-depth.
    }

    // 2. Soft-delete to Owner's Plan Trash & remove all invited members
    await ref.read(tripRepositoryProvider).moveTripToTrash(
          trip.id,
          ownerUid: currentUid,
        );

    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Trip moved to Plan Trash')),
    );
    context.go('/plan');
  }

  @override
  Widget build(BuildContext context) {
    final tripAsync = ref.watch(tripDetailProvider(widget.tripId));
    final stops =
        ref.watch(tripStopsProvider(widget.tripId)).value ?? const <TripStop>[];
    final versionsCount =
        ref.watch(tripVersionsProvider(widget.tripId)).value?.length ?? 0;
    final currentUid = ref.watch(authStateProvider).value?.uid;
    final pad = context.horizontalPadding;
    final trip = tripAsync.value;
    if (trip != null) {
      _hydrateFromTrip(trip);
    }
    final canEdit = trip != null && trip.canEdit(currentUid);
    final canSave = trip != null && _canSave(trip, currentUid);
    final hasUnsaved = trip != null && canEdit && _hasChanges(trip);

    return PopScope(
      canPop: !hasUnsaved || _saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleBackAttempt(trip);
        }
      },
      child: Scaffold(
        backgroundColor: PlanoraColors.canvas,
        appBar: AppBar(
          backgroundColor: PlanoraColors.canvas,
          surfaceTintColor: Colors.transparent,
          centerTitle: true,
          leading: IconButton(
            key: const ValueKey('plan-settings-back-btn'),
            tooltip: 'Back',
            icon: const Icon(LucideIcons.chevronLeft),
            onPressed: () => _handleBackAttempt(trip),
          ),
          title: Text('Plan Settings', style: PlanoraTypography.headlineMedium),
          actions: [
            if (canEdit)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Center(
                  child: LoadingButton(
                    key: const ValueKey('plan-settings-save-btn'),
                    label: 'Save',
                    loadingLabel: 'Saving...',
                    successLabel: 'Saved!',
                    variant: PlanoraButtonVariant.primary,
                    compact: true,
                    state: _saving
                        ? LoadingButtonState.loading
                        : (_saveSuccess
                            ? LoadingButtonState.success
                            : LoadingButtonState.idle),
                    onPressed:
                        canSave ? () => _saveChanges(trip, stops) : null,
                  ),
                ),
              ),
          ],
          bottom: const PreferredSize(
            preferredSize: Size.fromHeight(1),
            child: Divider(height: 1),
          ),
        ),
        body: tripAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, _) =>
              Center(child: Text('Error loading settings: $err')),
          data: (loadedTrip) {
            if (loadedTrip == null) {
              return Center(
                child: PlanoraButton(
                  label: 'Back to Plan',
                  onPressed: () => context.go('/plan'),
                ),
              );
            }

            final isOwner = loadedTrip.isOwner(currentUid);
            final userCanEdit = loadedTrip.canEdit(currentUid);
            final members = loadedTrip.members.values.toList();
            final overflowCount =
                stops.where((s) => s.dayIndex > _tripDuration).length;
            final activeCoverUrl = _coverRemoved ? null : _coverPhotoUrl;
            final fallbackAsset = PlanoraAssets.tripThumbnailAsset(
              loadedTrip.title,
              loadedTrip.destination.city,
            );

            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(pad, PlanoraSpacing.md, pad, 36),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_error != null) ...[
                        PlanoraCard(
                          backgroundColor: PlanoraColors.dangerSoft,
                          borderColor: PlanoraColors.danger,
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Text(
                                  _error!,
                                  style: PlanoraTypography.bodySmall.copyWith(
                                    color: PlanoraColors.danger,
                                  ),
                                ),
                              ),
                              if (_canRetryUpload &&
                                  _lastPickedImage != null) ...[
                                const SizedBox(width: 8),
                                PlanoraButton(
                                  key: const ValueKey(
                                    'plan-settings-cover-retry-btn',
                                  ),
                                  label: 'Retry',
                                  icon: LucideIcons.refreshCw,
                                  variant: PlanoraButtonVariant.secondary,
                                  compact: true,
                                  onPressed: _uploadingCover
                                      ? null
                                      : () =>
                                          _uploadPickedCover(_lastPickedImage!),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],

                      // 1. Cover Photo (Two equal rounded-square tiles: + Upload | Current Cover)
                      PlanoraCard(
                        padding: const EdgeInsets.all(PlanoraSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'COVER PHOTO',
                                    style: PlanoraTypography.monoKicker,
                                  ),
                                ),
                                if (userCanEdit &&
                                    ((activeCoverUrl != null &&
                                            activeCoverUrl.isNotEmpty) ||
                                        _pendingPreviewBytes != null))
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    onPressed: _uploadingCover || _saving
                                        ? null
                                        : () => setState(() {
                                              _coverPhotoUrl = null;
                                              _pendingCoverImage = null;
                                              _pendingPreviewBytes = null;
                                              _coverRemoved = true;
                                            }),
                                    child: Text(
                                      'Reset',
                                      style: PlanoraTypography.bodySmall
                                          .copyWith(
                                        color: PlanoraColors.inkMuted,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                // Left Square: "+" Upload Trigger (Owner/Editor only)
                                if (userCanEdit) ...[
                                  Material(
                                    color: PlanoraColors.surfaceSecondary,
                                    borderRadius: BorderRadius.circular(16),
                                    child: InkWell(
                                      key: const ValueKey(
                                        'plan-settings-cover-btn',
                                      ),
                                      borderRadius: BorderRadius.circular(16),
                                      onTap: _uploadingCover
                                          ? null
                                          : _pickCoverPhoto,
                                      child: Container(
                                        width: 96,
                                        height: 96,
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(16),
                                          border: Border.all(
                                            color: PlanoraColors.border,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: _uploadingCover
                                            ? Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  SizedBox(
                                                    width: 24,
                                                    height: 24,
                                                    child:
                                                        CircularProgressIndicator(
                                                      value: _uploadProgress > 0
                                                          ? _uploadProgress
                                                          : null,
                                                      strokeWidth: 2.5,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 6),
                                                  Text(
                                                    '${(_uploadProgress * 100).round()}%',
                                                    style: PlanoraTypography
                                                        .monoTag
                                                        .copyWith(
                                                      color: PlanoraColors
                                                          .accentInk,
                                                      fontSize: 10,
                                                    ),
                                                  ),
                                                ],
                                              )
                                            : const Icon(
                                                LucideIcons.plus,
                                                size: 28,
                                                color: PlanoraColors.inkMuted,
                                              ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                ],
                                // Right Square: Current Cover Thumbnail + "Cover" Pill Tag
                                Builder(
                                  builder: (coverCtx) {
                                    final hasUploadedCover =
                                        _pendingPreviewBytes != null ||
                                        (activeCoverUrl != null &&
                                            activeCoverUrl.isNotEmpty);
                                    final coverThumbnail = ClipRRect(
                                      key: const ValueKey(
                                        'plan-settings-cover-preview',
                                      ),
                                      borderRadius: BorderRadius.circular(16),
                                      child: Container(
                                        width: 96,
                                        height: 96,
                                        decoration: BoxDecoration(
                                          color: PlanoraColors.accentSoft,
                                          borderRadius:
                                              BorderRadius.circular(16),
                                          border: Border.all(
                                            color: PlanoraColors.border,
                                          ),
                                        ),
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            if (_pendingPreviewBytes != null)
                                              Image.memory(
                                                _pendingPreviewBytes!,
                                                fit: BoxFit.cover,
                                              )
                                            else if (activeCoverUrl != null &&
                                                activeCoverUrl.isNotEmpty)
                                              Image.network(
                                                activeCoverUrl,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, _, _) =>
                                                    Center(
                                                  child: Image.asset(
                                                    fallbackAsset,
                                                    width: 56,
                                                    height: 56,
                                                    fit: BoxFit.contain,
                                                  ),
                                                ),
                                              )
                                            else
                                              Center(
                                                child: Image.asset(
                                                  fallbackAsset,
                                                  width: 56,
                                                  height: 56,
                                                  fit: BoxFit.contain,
                                                ),
                                              ),
                                            Positioned(
                                              top: 6,
                                              left: 6,
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 8,
                                                  vertical: 3,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.92),
                                                  borderRadius:
                                                      PlanoraRadii.pillBorder,
                                                  boxShadow: const [
                                                    BoxShadow(
                                                      color: Color(0x14000000),
                                                      blurRadius: 4,
                                                    ),
                                                  ],
                                                ),
                                                child: Text(
                                                  'Cover',
                                                  style: PlanoraTypography
                                                      .monoTag
                                                      .copyWith(
                                                    color:
                                                        PlanoraColors.inkPrimary,
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                    if (!hasUploadedCover) {
                                      return coverThumbnail;
                                    }
                                    return MouseRegion(
                                      cursor: SystemMouseCursors.click,
                                      child: GestureDetector(
                                        key: const ValueKey(
                                          'plan-settings-cover-preview-trigger',
                                        ),
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () {
                                          final ImageProvider provider =
                                              _pendingPreviewBytes != null
                                              ? MemoryImage(
                                                  _pendingPreviewBytes!,
                                                )
                                              : NetworkImage(activeCoverUrl!);
                                          showAnimatedImagePreview(
                                            context,
                                            imageProvider: provider,
                                            sourceRect: captureWidgetGlobalRect(
                                              coverCtx,
                                            ),
                                            sourceBorderRadius:
                                                BorderRadius.circular(16),
                                            title: 'Cover Photo',
                                            semanticsLabel:
                                                'Trip cover photo preview',
                                          );
                                        },
                                        child: coverThumbnail,
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // 2. Plan Title & 3. Trip Dates
                      PlanoraCard(
                        padding: const EdgeInsets.all(PlanoraSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'PLAN DETAILS',
                              style: PlanoraTypography.monoKicker,
                            ),
                            const SizedBox(height: 12),
                            ErrorShake(
                              key: const ValueKey('plan-settings-title-shake'),
                              trigger: _titleShakeTrigger,
                              child: PlanoraTextField(
                                key: const ValueKey(
                                  'plan-settings-title-input',
                                ),
                                label: 'Plan Title',
                                controller: _titleCtrl,
                                hintText: 'Enter trip title',
                                prefixIcon: LucideIcons.mapPin,
                                enabled: userCanEdit,
                                errorText: _titleError,
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) {
                                  if (_titleCtrl.text.trim().isEmpty) {
                                    setState(() {
                                      _titleError =
                                          'Please enter a valid plan title.';
                                      _titleShakeTrigger++;
                                    });
                                  }
                                },
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              'Trip Dates',
                              style: PlanoraTypography.labelLarge.copyWith(
                                fontSize: 12.5,
                                color: PlanoraColors.inkSecondary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            InkWell(
                              key: const ValueKey('plan-settings-dates-btn'),
                              borderRadius: PlanoraRadii.mdBorder,
                              onTap: userCanEdit ? _openDatePicker : null,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: PlanoraColors.surfaceSecondary,
                                  borderRadius: PlanoraRadii.mdBorder,
                                  border: Border.all(
                                    color: PlanoraColors.border,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      LucideIcons.calendarDays,
                                      size: 17,
                                      color: PlanoraColors.accentInk,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        _formattedDraftDates(),
                                        style: PlanoraTypography.titleSmall,
                                      ),
                                    ),
                                    if (userCanEdit)
                                      Text(
                                        'Edit',
                                        style: PlanoraTypography.labelLarge
                                            .copyWith(
                                          fontSize: 12.5,
                                          color: PlanoraColors.accentInk,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            if (overflowCount > 0) ...[
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: PlanoraColors.ochreSoft,
                                  borderRadius: PlanoraRadii.smBorder,
                                ),
                                child: Text(
                                  '$overflowCount existing ${overflowCount == 1 ? 'stop is' : 'stops are'} scheduled after Day $_tripDuration and will be moved safely to Unscheduled (never deleted).',
                                  style: PlanoraTypography.bodySmall.copyWith(
                                    color: PlanoraColors.ochreInk,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 14),
                            Text(
                              'Number of Travellers',
                              style: PlanoraTypography.labelLarge.copyWith(
                                fontSize: 12.5,
                                color: PlanoraColors.inkSecondary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: PlanoraColors.surfaceSecondary,
                                borderRadius: PlanoraRadii.mdBorder,
                                border: Border.all(
                                  color: PlanoraColors.border,
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    LucideIcons.users,
                                    size: 17,
                                    color: PlanoraColors.accentInk,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: MergeSemantics(
                                      key: const ValueKey(
                                        'plan-settings-travellers-label',
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.baseline,
                                        textBaseline: TextBaseline.alphabetic,
                                        children: [
                                          AnimatedNumberPopIn(
                                            key: const ValueKey(
                                              'plan-settings-travellers-count',
                                            ),
                                            value: '$_groupSize',
                                            triggerToken: _travellersPopInToken,
                                            style: PlanoraTypography.titleSmall,
                                          ),
                                          Flexible(
                                            child: Text(
                                              _groupSize == 1
                                                  ? ' traveller (Solo Trip)'
                                                  : ' travellers (Group Trip)',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style:
                                                  PlanoraTypography.titleSmall,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (isOwner) ...[
                                    IconButton(
                                      key: const ValueKey(
                                        'plan-settings-travellers-dec',
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(
                                        LucideIcons.minus,
                                        size: 16,
                                      ),
                                      onPressed: _groupSize > 1
                                          ? () => setState(() {
                                                _groupSize--;
                                                _travellersPopInToken++;
                                              })
                                          : null,
                                    ),
                                    IconButton(
                                      key: const ValueKey(
                                        'plan-settings-travellers-inc',
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      icon: const Icon(
                                        LucideIcons.plus,
                                        size: 16,
                                      ),
                                      onPressed: _groupSize < 50
                                          ? () => setState(() {
                                                _groupSize++;
                                                _travellersPopInToken++;
                                              })
                                          : null,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // 4. Version History Entry Row (Opens dedicated Version History screen)
                      PlanoraCard(
                        key: const ValueKey(
                          'plan-settings-version-history-row',
                        ),
                        onTap: () => context.push('/plan/${loadedTrip.id}/versions'),
                        padding: const EdgeInsets.all(PlanoraSpacing.md),
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: const BoxDecoration(
                                color: PlanoraColors.accentSoft,
                                borderRadius: PlanoraRadii.mdBorder,
                              ),
                              alignment: Alignment.center,
                              child: const Icon(
                                LucideIcons.history,
                                size: 20,
                                color: PlanoraColors.accentInk,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Version History',
                                    style: PlanoraTypography.titleSmall,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    versionsCount > 0
                                        ? '$versionsCount saved ${versionsCount == 1 ? 'version' : 'versions'} · Auto-saved up to 10'
                                        : 'Auto-saved up to 10 recent versions',
                                    style: PlanoraTypography.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            const AnimatedNavigationArrow(
                              icon: LucideIcons.chevronRight,
                              size: 18,
                              color: PlanoraColors.inkMuted,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // 5. Manage Members
                      PlanoraCard(
                        padding: const EdgeInsets.all(PlanoraSpacing.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'MANAGE MEMBERS (${members.length}/10)',
                                    style: PlanoraTypography.monoKicker,
                                  ),
                                ),
                                if (isOwner)
                                  PlanoraButton(
                                    key: const ValueKey(
                                      'plan-settings-invite-btn',
                                    ),
                                    label: 'Invite',
                                    icon: LucideIcons.userPlus,
                                    variant: PlanoraButtonVariant.softAccent,
                                    compact: true,
                                    onPressed: () => showInviteCompanionsSheet(
                                      context,
                                      trip: loadedTrip,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            ...members.map((member) {
                              final memberIsOwner =
                                  member.uid == loadedTrip.createdBy ||
                                      member.role == 'owner';
                              final effectiveRole = memberIsOwner
                                  ? 'owner'
                                  : (_draftMemberRoles[member.uid] ??
                                      member.role.trim().toLowerCase());
                              final normalizedRole =
                                  effectiveRole == 'viewer' ? 'viewer' : 'editor';
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  children: [
                                    PlanoraUserAvatar(
                                      uid: member.uid,
                                      initials: member.initials,
                                      fallbackPhotoUrl: member.photoUrl,
                                      size: 34,
                                      backgroundColor: memberIsOwner
                                          ? PlanoraColors.accentSoft
                                          : PlanoraColors.sageSoft,
                                      textColor: memberIsOwner
                                          ? PlanoraColors.accentInk
                                          : PlanoraColors.sageInk,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            member.name,
                                            style: PlanoraTypography.titleSmall,
                                          ),
                                          Text(
                                            (memberIsOwner
                                                    ? 'owner'
                                                    : normalizedRole)
                                                .toUpperCase(),
                                            style: PlanoraTypography.monoTag
                                                .copyWith(
                                              color: PlanoraColors.inkMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (memberIsOwner)
                                      const PlanoraStatusTag(
                                        label: 'OWNER',
                                        tone: PlanoraTagTone.coral,
                                      )
                                    else if (isOwner) ...[
                                      PlanoraMenuDropdown<String>(
                                        key: ValueKey(
                                          'member-role-dropdown-${member.uid}',
                                        ),
                                        menuKey: ValueKey(
                                          'member-role-menu-${member.uid}',
                                        ),
                                        value: normalizedRole,
                                        menuMinWidth: 140,
                                        triggerBackgroundColor:
                                            PlanoraColors.surfaceSecondary,
                                        triggerBorderColor:
                                            PlanoraColors.border,
                                        triggerPadding:
                                            const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                        triggerIconColor:
                                            PlanoraColors.inkSecondary,
                                        triggerTextStyle:
                                            PlanoraTypography.bodySmall
                                                .copyWith(
                                          color: PlanoraColors.inkPrimary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                        items: const [
                                          PlanoraMenuDropdownItem<String>(
                                            value: 'editor',
                                            label: 'Editor',
                                          ),
                                          PlanoraMenuDropdownItem<String>(
                                            value: 'viewer',
                                            label: 'Viewer',
                                          ),
                                        ],
                                        onChanged: (nextRole) {
                                          if (nextRole == normalizedRole) {
                                            return;
                                          }
                                          setState(() {
                                            _draftMemberRoles[member.uid] =
                                                nextRole;
                                          });
                                        },
                                      ),
                                      IconButton(
                                        tooltip: 'Remove member',
                                        icon: const Icon(
                                          LucideIcons.userMinus,
                                          size: 17,
                                          color: PlanoraColors.danger,
                                        ),
                                        onPressed: () => _confirmRemoveMember(
                                          loadedTrip,
                                          member,
                                        ),
                                      ),
                                    ] else
                                      PlanoraStatusTag(
                                        key: ValueKey(
                                          'member-role-badge-${member.uid}',
                                        ),
                                        label: normalizedRole.toUpperCase(),
                                        tone: normalizedRole == 'viewer'
                                            ? PlanoraTagTone.lavender
                                            : PlanoraTagTone.sage,
                                      ),
                                  ],
                                ),
                              );
                            }),
                          ],
                        ),
                      ),

                      // 6. Owner-only Delete Trip (Soft-delete to Plan Trash)
                      if (isOwner && currentUid != null) ...[
                        const SizedBox(height: 14),
                        PlanoraCard(
                          backgroundColor: PlanoraColors.dangerSoft,
                          borderColor:
                              PlanoraColors.danger.withValues(alpha: 0.35),
                          padding: const EdgeInsets.all(PlanoraSpacing.md),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Delete Trip',
                                      style:
                                          PlanoraTypography.titleSmall.copyWith(
                                        color: PlanoraColors.danger,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Move this trip plan to Plan Trash.',
                                      style: PlanoraTypography.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              PlanoraButton(
                                key: const ValueKey(
                                  'plan-settings-delete-btn',
                                ),
                                label: 'Delete Trip',
                                icon: LucideIcons.trash2,
                                hasError: true,
                                compact: true,
                                onPressed: () =>
                                    _confirmDeleteTrip(loadedTrip, currentUid),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
