import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../../../core/network/planora_api_client.dart';
import '../../../core/theme/planora_assets.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/widgets/planora_button.dart';
import '../../../core/widgets/planora_card.dart';
import '../../../core/widgets/planora_status_tag.dart';

/// Deep-link handler screen for `/invite/:token` (Android, iOS & Flutter Web).
/// Calls `POST /api/v1/invites/:token/accept` atomically and redirects into the joined trip.
class InviteAcceptScreen extends ConsumerStatefulWidget {
  const InviteAcceptScreen({super.key, required this.token});

  final String token;

  @override
  ConsumerState<InviteAcceptScreen> createState() => _InviteAcceptScreenState();
}

class _InviteAcceptScreenState extends ConsumerState<InviteAcceptScreen> {
  bool _loading = true;
  String? _error;
  String? _joinedTripId;
  String? _tripTitle;
  String _joinedRole = 'editor';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(pendingInviteTokenProvider.notifier).clear();
      _accept();
    });
  }

  @override
  void didUpdateWidget(covariant InviteAcceptScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.token != widget.token) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(pendingInviteTokenProvider.notifier).clear();
        _accept();
      });
    }
  }

  Future<void> _accept() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result =
          await ref.read(inviteRepositoryProvider).acceptInvite(widget.token);
      if (!mounted) return;
      // Ensure Main Plan Screen's trips stream reflects the trip immediately.
      ref.invalidate(tripsStreamProvider);

      // Owner or existing member should NEVER see the "Successfully Joined" screen:
      // show a clear notice and open the trip directly.
      if (result.isOwner || result.alreadyMember || !result.joined) {
        final notice = result.isOwner
            ? 'You already own this trip.'
            : 'You are already a member of this trip.';
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(notice)));
        if (result.tripId.isNotEmpty) {
          context.go('/plan/${result.tripId}');
        } else {
          context.go('/plan');
        }
        return;
      }

      setState(() {
        _joinedTripId = result.tripId;
        _tripTitle = result.tripTitle;
        _joinedRole = result.role.toLowerCase();
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      final friendlyMessage =
          (e.code == 'INVITE_EXPIRED' || e.statusCode == 410)
              ? 'This invitation link has expired. Please request a new link from the trip owner.'
              : e.message;
      setState(() {
        _error = friendlyMessage;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PlanoraColors.canvas,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(PlanoraSpacing.lg),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset(
                  PlanoraAssets.planoraLogo,
                  height: 36,
                  fit: BoxFit.contain,
                ),
                const SizedBox(height: 20),
                PlanoraCard(
                  padding: const EdgeInsets.all(PlanoraSpacing.xl),
                  child: _loading
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Image.asset(
                              PlanoraAssets.mascotFriends,
                              width: 118,
                              height: 118,
                              fit: BoxFit.contain,
                            ),
                            const SizedBox(height: 14),
                            const CircularProgressIndicator(),
                            const SizedBox(height: 14),
                            Text(
                              'Joining collaborative trip...',
                              style: PlanoraTypography.titleMedium,
                            ),
                          ],
                        )
                      : _error != null
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Image.asset(
                                  PlanoraAssets.stateError,
                                  width: 122,
                                  height: 122,
                                  fit: BoxFit.contain,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Invite Unavailable',
                                  style: PlanoraTypography.headlineMedium,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _error!,
                                  textAlign: TextAlign.center,
                                  style: PlanoraTypography.bodySmall,
                                ),
                                const SizedBox(height: 18),
                                PlanoraButton(
                                  label: 'Back to Plan',
                                  variant: PlanoraButtonVariant.primary,
                                  fullWidth: true,
                                  onPressed: () => context.go('/plan'),
                                ),
                              ],
                            )
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Image.asset(
                                  PlanoraAssets.mascotSuccess,
                                  width: 122,
                                  height: 122,
                                  fit: BoxFit.contain,
                                ),
                                const SizedBox(height: 12),
                                const PlanoraStatusTag(
                                  label: 'Successfully joined',
                                  tone: PlanoraTagTone.sage,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'Joined "${_tripTitle ?? "Trip"}"',
                                  textAlign: TextAlign.center,
                                  style: PlanoraTypography.headlineMedium,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _joinedRole == 'viewer'
                                      ? 'You can now view the trip itinerary and details.'
                                      : 'You can now edit the itinerary and collaborate with other members.',
                                  textAlign: TextAlign.center,
                                  style: PlanoraTypography.bodySmall,
                                ),
                                const SizedBox(height: 18),
                                PlanoraButton(
                                  label: 'Open Trip',
                                  icon: LucideIcons.arrowRight,
                                  variant: PlanoraButtonVariant.primary,
                                  fullWidth: true,
                                  onPressed: () => _joinedTripId != null
                                      ? context.go('/plan/$_joinedTripId')
                                      : context.go('/plan'),
                                ),
                              ],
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
