import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/app_providers.dart';
import '../../../../core/theme/planora_assets.dart';
import '../../../../core/theme/planora_colors.dart';
import '../../../../core/theme/planora_tokens.dart';
import '../../../../core/theme/planora_typography.dart';
import '../../../../core/utils/deep_link_utils.dart';
import '../../../../core/widgets/loading_button.dart';
import '../../../../core/widgets/planora_button.dart';
import '../../../../core/widgets/planora_status_tag.dart';
import '../../../expense_tracker/data/fx_invite_repository.dart';
import '../../../plan_hub/domain/trip_models.dart';

/// Opens the Invite Companions Bottom Sheet (aligned with Edit Activity &
/// Edit Trip Budget Bottom Sheets) issuing a 24-hour expiring collaborative
/// invite link for a trip (supports up to 10 members via atomic Firestore transaction).
Future<void> showInviteCompanionsSheet(
  BuildContext context, {
  required Trip trip,
}) {
  return showModalBottomSheet<void>(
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
    builder: (_) => InviteCompanionsDialog(trip: trip),
  );
}

/// Bottom Sheet body issuing a 24-hour expiring collaborative invite link for a trip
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
  bool _checkingExisting = true;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadExistingActiveInvite();
  }

  String _shareableUrl(InviteLinkResult inv) {
    return DeepLinkUtils.buildShareableInviteUrl(inv.invitePath);
  }

  /// Restores this trip's active 24-hour invite link from Firestore if one is
  /// still valid so refreshing, re-logging in, or switching devices never
  /// creates duplicate links.
  Future<void> _loadExistingActiveInvite() async {
    try {
      final active = await ref
          .read(inviteRepositoryProvider)
          .getActiveInvite(widget.trip.id);
      if (!mounted) return;
      setState(() {
        _invite = (active != null && !active.isExpired) ? active : null;
        _checkingExisting = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _checkingExisting = false);
    }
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
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.85;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          key: const ValueKey('invite-companions-sheet'),
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Drag Handle (swipe down to close)
                Center(
                  child: Container(
                    key: const ValueKey('invite-companions-drag-handle'),
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: PlanoraColors.borderStrong,
                      borderRadius: PlanoraRadii.pillBorder,
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                // Header (no top-right X close button; swipe down to dismiss)
                Row(
                  children: [
                    const Icon(
                      LucideIcons.users,
                      size: 19,
                      color: PlanoraColors.accentInk,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Invite Companions',
                        style: PlanoraTypography.headlineMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                Container(
                  padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                  decoration: BoxDecoration(
                    color: PlanoraColors.accentSoft,
                    borderRadius: PlanoraRadii.mdBorder,
                    border: Border.all(color: PlanoraColors.accentBorder),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Travel together',
                              style: PlanoraTypography.titleMedium,
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Share your itinerary and trip expenses.',
                              style: PlanoraTypography.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Image.asset(
                        PlanoraAssets.mascotFriends,
                        width: 68,
                        height: 68,
                        fit: BoxFit.contain,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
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
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: PlanoraColors.dangerSoft,
                      borderRadius: PlanoraRadii.mdBorder,
                      border: Border.all(
                        color: PlanoraColors.danger.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      _error!,
                      style: PlanoraTypography.bodySmall
                          .copyWith(color: PlanoraColors.danger),
                    ),
                  ),
                if (_invite != null && !_invite!.isExpired) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: PlanoraColors.sageSoft,
                      borderRadius: PlanoraRadii.mdBorder,
                      border: Border.all(color: const Color(0xFFC5E5D0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        PlanoraStatusTag(
                          label: _invite!.remainingValidityBadge,
                          tone: PlanoraTagTone.sage,
                        ),
                        const SizedBox(height: 8),
                        SelectableText(
                          _shareableUrl(_invite!),
                          style: PlanoraTypography.monoData
                              .copyWith(fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  PlanoraButton(
                    key: const ValueKey('copy-invite-link-btn'),
                    label: 'Copy Invite Link',
                    icon: LucideIcons.copy,
                    variant: PlanoraButtonVariant.accent,
                    fullWidth: true,
                    onPressed: () async {
                      if (_invite!.isExpired) {
                        setState(() {
                          _invite = null;
                          _error =
                              'This invitation link has expired. Generate a new 24-hour link below.';
                        });
                        return;
                      }
                      await Clipboard.setData(
                        ClipboardData(text: _shareableUrl(_invite!)),
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content:
                                Text('24-hour invite link copied to clipboard'),
                          ),
                        );
                      }
                    },
                  ),
                ] else
                  LoadingButton(
                    key: const ValueKey('generate-invite-link-btn'),
                    label: 'Generate 24-Hour Invite Link',
                    loadingLabel: 'Generating...',
                    successLabel: 'Ready!',
                    icon: LucideIcons.link2,
                    variant: PlanoraButtonVariant.primary,
                    fullWidth: true,
                    state: (_loading || _checkingExisting)
                        ? LoadingButtonState.loading
                        : LoadingButtonState.idle,
                    onPressed:
                        (_loading || _checkingExisting) ? null : _generateLink,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
