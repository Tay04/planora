import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/app_providers.dart';
import '../../../../core/theme/planora_colors.dart';
import '../../../../core/theme/planora_tokens.dart';
import '../../../../core/theme/planora_typography.dart';
import '../../../../core/widgets/error_shake.dart';
import '../../../../core/widgets/loading_button.dart';
import '../../../../core/widgets/planora_button.dart';
import '../../domain/trip_models.dart';

/// Opens a reusable modal dialog allowing trip members to rename a Trip Plan.
/// Persists the updated title directly to Firestore (`trips/{tripId}`) so all
/// screens and collaborating members receive the new title in real time.
Future<bool> showEditTripTitleDialog(
  BuildContext context,
  Trip trip,
) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => _EditTripTitleDialog(trip: trip),
  );
  return result == true;
}

class _EditTripTitleDialog extends ConsumerStatefulWidget {
  const _EditTripTitleDialog({required this.trip});

  final Trip trip;

  @override
  ConsumerState<_EditTripTitleDialog> createState() =>
      _EditTripTitleDialogState();
}

class _EditTripTitleDialogState extends ConsumerState<_EditTripTitleDialog> {
  late final TextEditingController _ctrl;
  String? _error;
  int _titleShakeTrigger = 0;
  bool _saving = false;
  bool _saveSuccess = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.trip.title);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final trimmed = _ctrl.text.trim();
    if (trimmed.length < 2) {
      setState(() {
        _error = 'Please enter at least 2 characters.';
        _titleShakeTrigger++;
      });
      return;
    }
    if (trimmed.length > 80) {
      setState(() {
        _error = 'Title must be 80 characters or fewer.';
        _titleShakeTrigger++;
      });
      return;
    }
    if (trimmed == widget.trip.title) {
      Navigator.of(context).pop(false);
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      await ref
          .read(tripRepositoryProvider)
          .updateTrip(widget.trip.copyWith(title: trimmed));
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveSuccess = true;
      });
      await showBriefButtonSuccessBeat(context);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Renamed trip to "$trimmed"')),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveSuccess = false;
        _error = 'Could not update trip title: $e';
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
          const Icon(
            LucideIcons.pencil,
            size: 18,
            color: PlanoraColors.accentInk,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Edit Trip Title',
              style: PlanoraTypography.headlineMedium,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This title syncs across Plan, Expense, and all trip collaborators.',
              style: PlanoraTypography.bodySmall,
            ),
            const SizedBox(height: 12),
            ErrorShake(
              key: const ValueKey('edit-trip-title-shake'),
              trigger: _titleShakeTrigger,
              child: TextField(
                key: const ValueKey('edit-trip-title-input'),
                controller: _ctrl,
                autofocus: true,
                maxLength: 80,
                textInputAction: TextInputAction.done,
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                onSubmitted: (_) => _saving ? null : _save(),
                decoration: InputDecoration(
                  hintText: 'Enter trip title',
                  errorText: _error,
                  fillColor: _error != null ? PlanoraColors.dangerSoft : null,
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        PlanoraButton(
          label: 'Cancel',
          variant: PlanoraButtonVariant.ghost,
          compact: true,
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
        ),
        LoadingButton(
          label: 'Save',
          loadingLabel: 'Saving...',
          successLabel: 'Saved!',
          icon: LucideIcons.check,
          variant: PlanoraButtonVariant.primary,
          compact: true,
          // AlertDialog measures actions with IntrinsicWidth, which cannot
          // evaluate the LayoutBuilder used for width locking.
          lockWidthAcrossStates: false,
          state: _saving
              ? LoadingButtonState.loading
              : (_saveSuccess
                  ? LoadingButtonState.success
                  : LoadingButtonState.idle),
          onPressed: _saving ? null : _save,
        ),
      ],
    );
  }
}
