import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../../../core/responsive/planora_breakpoints.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/widgets/animated_navigation_arrow.dart';
import '../../../core/widgets/planora_card.dart';
import '../../../core/widgets/planora_user_avatar.dart';
import '../../plan_hub/domain/trip_models.dart';
import 'version_preview_screen.dart';

/// Dedicated Version History screen (`/plan/:tripId/versions`):
/// - Reverse-chronological list of up to 10 auto-saved plan versions
/// - Shows Who (avatar + name), When (relative time + exact date/time), What (change summary), and chevron navigation
/// - Tapping any version opens the read-only [VersionPreviewScreen]
class VersionHistoryScreen extends ConsumerWidget {
  const VersionHistoryScreen({super.key, required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tripAsync = ref.watch(tripDetailProvider(tripId));
    final versionsAsync = ref.watch(tripVersionsProvider(tripId));
    final pad = context.horizontalPadding;

    return Scaffold(
      backgroundColor: PlanoraColors.canvas,
      appBar: AppBar(
        backgroundColor: PlanoraColors.canvas,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        leading: IconButton(
          key: const ValueKey('version-history-back-btn'),
          tooltip: 'Back',
          icon: const Icon(LucideIcons.chevronLeft),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/plan/$tripId/settings');
            }
          },
        ),
        title: Text('Version History', style: PlanoraTypography.headlineMedium),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1),
        ),
      ),
      body: versionsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Unable to load version history: $err',
              style: PlanoraTypography.bodySmall,
              textAlign: TextAlign.center,
            ),
          ),
        ),
        data: (versions) {
          final liveTrip = tripAsync.value;
          final sorted = [...versions]
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
          final capped = sorted.take(10).toList();

          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(pad, PlanoraSpacing.md, pad, 36),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Text(
                        'Up to 10 recent versions are kept. Edits within 5 minutes are automatically grouped.',
                        style: PlanoraTypography.bodySmall.copyWith(
                          color: PlanoraColors.inkMuted,
                        ),
                      ),
                    ),
                    if (capped.isEmpty)
                      PlanoraCard(
                        padding: const EdgeInsets.all(PlanoraSpacing.lg),
                        child: Column(
                          children: [
                            const Icon(
                              LucideIcons.history,
                              size: 32,
                              color: PlanoraColors.inkMuted,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'No saved versions yet',
                              style: PlanoraTypography.titleMedium,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Versions are saved automatically whenever you update your itinerary or trip settings.',
                              textAlign: TextAlign.center,
                              style: PlanoraTypography.bodySmall,
                            ),
                          ],
                        ),
                      )
                    else
                      ...capped.map((version) {
                        final rel =
                            TripVersionSnapshot.formatRelativeTime(
                          version.createdAt,
                        );
                        final exact = DateFormat('yyyy/MM/dd HH:mm')
                            .format(version.createdAt);
                        final isRecent = rel == 'Just now' ||
                            rel.endsWith('min ago') ||
                            rel.endsWith('hour ago') ||
                            rel.endsWith('hours ago') ||
                            rel == 'Yesterday';

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: PlanoraCard(
                            key: ValueKey('version-item-${version.id}'),
                            onTap: liveTrip == null
                                ? null
                                : () async {
                                    final restored =
                                        await Navigator.of(context).push<bool>(
                                      MaterialPageRoute<bool>(
                                        builder: (_) => VersionPreviewScreen(
                                          tripId: tripId,
                                          version: version,
                                        ),
                                      ),
                                    );
                                    if (restored == true && context.mounted) {
                                      context.go('/plan/$tripId');
                                    }
                                  },
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      // When: Relative time + exact timestamp
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 2,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          if (isRecent)
                                            Text(
                                              rel,
                                              style: PlanoraTypography
                                                  .titleSmall
                                                  .copyWith(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          Text(
                                            exact,
                                            style: isRecent
                                                ? PlanoraTypography.bodySmall
                                                    .copyWith(
                                                    color:
                                                        PlanoraColors.inkMuted,
                                                  )
                                                : PlanoraTypography.titleSmall
                                                    .copyWith(
                                                    color: PlanoraColors
                                                        .inkSecondary,
                                                  ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      // Who: Avatar (Profile Photo or Initials) + Name
                                      Builder(
                                        builder: (_) {
                                          final liveMember =
                                              liveTrip?.members[version.savedByUid];
                                          return Row(
                                            children: [
                                              PlanoraUserAvatar(
                                                uid: version.savedByUid,
                                                initials: version.initials,
                                                fallbackPhotoUrl:
                                                    version.savedByPhotoUrl ??
                                                        liveMember?.photoUrl,
                                                size: 22,
                                                backgroundColor:
                                                    PlanoraColors.accentSoft,
                                                textColor:
                                                    PlanoraColors.accentInk,
                                                textStyle: PlanoraTypography
                                                    .monoTag
                                                    .copyWith(
                                                  color:
                                                      PlanoraColors.accentInk,
                                                  fontSize: 9,
                                                ),
                                              ),
                                              const SizedBox(width: 7),
                                              Expanded(
                                                child: Text(
                                                  version.savedByName,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: PlanoraTypography
                                                      .bodySmall
                                                      .copyWith(
                                                    color: PlanoraColors
                                                        .inkSecondary,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          );
                                        },
                                      ),
                                      const SizedBox(height: 6),
                                      // What: Actual change summary
                                      Text(
                                        version.summary,
                                        style: PlanoraTypography.bodySmall
                                            .copyWith(
                                          color: PlanoraColors.inkPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const AnimatedNavigationArrow(
                                  icon: LucideIcons.chevronRight,
                                  size: 18,
                                  color: PlanoraColors.inkMuted,
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
