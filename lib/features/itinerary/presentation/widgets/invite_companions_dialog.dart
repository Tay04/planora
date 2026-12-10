import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/app_providers.dart';
import '../../../../core/theme/planora_colors.dart';
import '../../../../core/theme/planora_tokens.dart';
import '../../../../core/theme/planora_typography.dart';
import '../../../../core/utils/deep_link_utils.dart';
import '../../../../core/widgets/planora_button.dart';
import '../../../../core/widgets/planora_status_tag.dart';
import '../../../expense_tracker/data/fx_invite_repository.dart';
import '../../../plan_hub/domain/trip_models.dart';

/// Dialog issuing a 24-hour expiring collaborative invite link for a trip
/// (supports up to 10 members via atomic Firestore transaction).
class InviteCompanionsDialog extends ConsumerStatefulWidget {
  const InviteCompanionsDialog({super.key, required this.trip});

  final Trip trip;

  @override
  ConsumerState<InviteCompanionsDialog> createState() =>
      _InviteCompanionsDialogState();
}

class _InviteCompanionsDialogState
    extends ConsumerState<InviteCompanionsDialog> {
  InviteLinkResult? _invite;
  bool _loading = false;
  String? _error;

  String _shareableUrl(InviteLinkResult inv) {
    return DeepLinkUtils.buildShareableInviteUrl(inv.invitePath);
  }

  Future<void> _generateLink() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res =
          await ref.read(inviteRepositoryProvider).createInvite(widget.trip.id);
      if (mounted) setState(() => _invite = res);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e.toString(),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final members = widget.trip.members.values.toList();
    return AlertDialog(
      backgroundColor: PlanoraColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: PlanoraRadii.cardBorder,
        side: BorderSide(color: PlanoraColors.border),
      ),
      title: Row(
        children: [
          const Icon(LucideIcons.users, size: 18, color: PlanoraColors.accentInk),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Invite Companions',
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
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'CURRENT MEMBERS (${members.length}/10)',
                style: PlanoraTypography.monoKicker,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: members.map((m) {
                  return PlanoraStatusTag(
                    label: '${m.name} (${m.role})',
                    tone: m.role == 'owner'
                        ? PlanoraTagTone.coral
                        : PlanoraTagTone.sage,
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              Text(
                'Share a 24-hour invite link so companions can collaborate in real time on stops and shared expenses.',
                style: PlanoraTypography.bodySmall,
              ),
              const SizedBox(height: 12),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    _error!,
                    style: PlanoraTypography.bodySmall
                        .copyWith(color: PlanoraColors.danger),
                  ),
                ),
              if (_invite != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: PlanoraColors.surfaceSecondary,
                    borderRadius: PlanoraRadii.mdBorder,
                    border: Border.all(color: PlanoraColors.borderStrong),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const PlanoraStatusTag(
                        label: 'ACTIVE · EXPIRES IN 24 HOURS',
                        tone: PlanoraTagTone.sage,
                      ),
                      const SizedBox(height: 8),
                      SelectableText(
                        _shareableUrl(_invite!),
                        style: PlanoraTypography.monoData.copyWith(fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                PlanoraButton(
                  label: 'Copy Invite Link',
                  icon: LucideIcons.copy,
                  variant: PlanoraButtonVariant.accent,
                  fullWidth: true,
                  compact: true,
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: _shareableUrl(_invite!)),
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('24-hour invite link copied to clipboard'),
                        ),
                      );
                    }
                  },
                ),
              ] else
                PlanoraButton(
                  label: 'Generate 24-Hour Invite Link',
                  icon: LucideIcons.link2,
                  variant: PlanoraButtonVariant.primary,
                  fullWidth: true,
                  isLoading: _loading,
                  onPressed: _loading ? null : _generateLink,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
