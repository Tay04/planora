import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/widgets/planora_button.dart';
import '../../../core/widgets/planora_card.dart';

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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(pendingInviteTokenProvider.notifier).clear();
      _accept();
    });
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
      // Ensure Main Plan Screen's trips stream reflects the newly joined trip immediately.
      ref.invalidate(tripsStreamProvider);
      setState(() {
        _joinedTripId = result.tripId;
        _tripTitle = result.tripTitle;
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
            child: PlanoraCard(
              padding: const EdgeInsets.all(PlanoraSpacing.xl),
              child: _loading
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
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
                            const Icon(
                              LucideIcons.circleAlert,
                              size: 32,
                              color: PlanoraColors.danger,
                            ),
                            const SizedBox(height: 10),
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
                            const SizedBox(height: 16),
                            PlanoraButton(
                              label: 'Back to Plan',
                              variant: PlanoraButtonVariant.primary,
                              onPressed: () => context.go('/plan'),
                            ),
                          ],
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              LucideIcons.circleCheck,
                              size: 34,
                              color: PlanoraColors.sage,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Joined "${_tripTitle ?? "Trip"}"',
                              textAlign: TextAlign.center,
                              style: PlanoraTypography.headlineMedium,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'You can now edit stops and split shared expenses in real time.',
                              textAlign: TextAlign.center,
                              style: PlanoraTypography.bodySmall,
                            ),
                            const SizedBox(height: 16),
                            PlanoraButton(
                              label: 'Open Trip',
                              icon: LucideIcons.arrowRight,
                              variant: PlanoraButtonVariant.accent,
                              fullWidth: true,
                              onPressed: () => _joinedTripId != null
                                  ? context.go('/plan/$_joinedTripId')
                                  : context.go('/plan'),
                            ),
                          ],
                        ),
            ),
          ),
        ),
      ),
    );
  }
}
