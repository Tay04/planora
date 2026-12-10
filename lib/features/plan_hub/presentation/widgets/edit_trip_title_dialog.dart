import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/app_providers.dart';
import '../../../../core/theme/planora_colors.dart';
import '../../../../core/theme/planora_tokens.dart';
import '../../../../core/theme/planora_typography.dart';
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
  bool _saving = false;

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
      setState(() => _error = 'Please enter at least 2 characters.');
      return;
    }
    if (trimmed.length > 80) {
      setState(() => _error = 'Title must be 80 characters or fewer.');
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Renamed trip to "$trimmed"')),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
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
            TextField(
              key: const ValueKey('edit-trip-title-input'),
              controller: _ctrl,
              autofocus: true,
              maxLength: 80,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _saving ? null : _save(),
              decoration: InputDecoration(
                hintText: 'Enter trip title',
                errorText: _error,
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
        PlanoraButton(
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
