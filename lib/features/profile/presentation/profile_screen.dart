import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../../../core/responsive/planora_breakpoints.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/widgets/planora_button.dart';
import '../../../core/widgets/planora_card.dart';
import '../../../core/widgets/planora_section_header.dart';
import '../../../core/widgets/planora_status_tag.dart';
import '../../../core/widgets/planora_text_field.dart';
import '../domain/user_profile.dart';

/// Phase 1 Profile & Settings Screen (`/profile`):
/// - Real profile header + Edit Profile dialog
/// - Travel Taste summary card
/// - Travel Stories 3-column metrics
/// - Saved Places & Subscriptions bento tiles
/// - Plan Trash recovery dialog (Restore / Delete Permanently)
/// - Inline Settings panel on Desktop Web (>= 1024dp), Drawer/Sheet on Mobile
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _openEditProfileDialog(
    BuildContext context,
    WidgetRef ref,
    UserProfile profile,
  ) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _EditProfileDialog(profile: profile),
    );

    if (saved == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile updated')),
      );
    }
  }

  Future<void> _openPlanTrashDialog(BuildContext context, WidgetRef ref) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => Consumer(
        builder: (context, dialogRef, _) {
          final trashed =
              dialogRef.watch(trashedTripsStreamProvider).value ?? const [];
          return AlertDialog(
            backgroundColor: PlanoraColors.surface,
            shape: const RoundedRectangleBorder(
              borderRadius: PlanoraRadii.cardBorder,
              side: BorderSide(color: PlanoraColors.border),
            ),
            title: Text('Plan Trash', style: PlanoraTypography.headlineMedium),
            content: SizedBox(
              width: 400,
              child: trashed.isEmpty
                  ? Text(
                      'No trashed trips. Deleted trips stay here until restored or permanently removed.',
                      style: PlanoraTypography.bodySmall,
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: trashed.map((trip) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: PlanoraCard(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        trip.title,
                                        style: PlanoraTypography.titleSmall,
                                      ),
                                      Text(
                                        trip.destination.city,
                                        style: PlanoraTypography.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => dialogRef
                                      .read(tripRepositoryProvider)
                                      .restoreTripFromTrash(trip.id),
                                  child: const Text('Restore'),
                                ),
                                IconButton(
                                  tooltip: 'Delete permanently',
                                  icon: const Icon(
                                    LucideIcons.trash2,
                                    size: 16,
                                    color: PlanoraColors.danger,
                                  ),
                                  onPressed: () => dialogRef
                                      .read(tripRepositoryProvider)
                                      .deleteTripPermanently(trip.id),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
            ),
            actions: [
              PlanoraButton(
                label: 'Close',
                variant: PlanoraButtonVariant.secondary,
                compact: true,
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _signOut(WidgetRef ref) async {
    final isDemo = ref.read(offlineDemoModeProvider);
    if (isDemo) {
      ref.read(offlineDemoModeProvider.notifier).setEnabled(false);
    } else {
      await ref.read(authRepositoryProvider).signOut();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(userProfileProvider);
    final activeTrips = ref.watch(tripsStreamProvider).value ?? const [];
    final trashedCount =
        ref.watch(trashedTripsStreamProvider).value?.length ?? 0;
    final foldersCount =
        ref.watch(savedFoldersStreamProvider).value?.length ?? 0;
    final isDemo = ref.watch(offlineDemoModeProvider);
    final pad = context.horizontalPadding;

    final profile = profileAsync.value;
    final derivedCountries = activeTrips
        .map((t) => t.destination.country.trim().toUpperCase())
        .where((c) => c.isNotEmpty)
        .toSet()
        .length;
    final derivedCities = activeTrips
        .map((t) => t.destination.city.trim().toLowerCase())
        .where((c) => c.isNotEmpty)
        .toSet()
        .length;
    final displayCountries =
        math.max(profile?.stats.countries ?? 0, derivedCountries);
    final displayCities = math.max(profile?.stats.cities ?? 0, derivedCities);
    final displayStories =
        math.max(profile?.stats.stories ?? 0, activeTrips.length);

    final profileColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // User Header
        Row(
          children: [
            Container(
              width: 62,
              height: 62,
              decoration: const BoxDecoration(
                color: PlanoraColors.accent,
                borderRadius: PlanoraRadii.cardBorder,
              ),
              alignment: Alignment.center,
              child: Text(
                profile?.initials ?? 'TR',
                style: PlanoraTypography.headlineLarge.copyWith(
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    profile?.displayName ?? 'Traveler',
                    style: PlanoraTypography.headlineLarge,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${profile?.handle ?? '@traveler'} · ${profile?.homeCity ?? ''}',
                    overflow: TextOverflow.ellipsis,
                    style: PlanoraTypography.monoData.copyWith(
                      fontSize: 11.5,
                      color: PlanoraColors.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (profile != null)
              IconButton(
                tooltip: 'Edit profile',
                icon: const Icon(LucideIcons.pencil, size: 18),
                onPressed: () => _openEditProfileDialog(context, ref, profile),
              ),
          ],
        ),
        const SizedBox(height: 18),

        // Travel Taste Card (Phase 4 — launches 6-step Travel Taste Wizard)
        PlanoraCard(
          key: const ValueKey('profile-travel-taste-card'),
          onTap: () => context.push('/profile/travel-taste'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Travel Taste',
                      overflow: TextOverflow.ellipsis,
                      style: PlanoraTypography.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const PlanoraStatusTag(
                    label: '6-STEP WIZARD',
                    tone: PlanoraTagTone.coral,
                    icon: LucideIcons.sparkles,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Personalizes Ask AI itineraries, dining & daily pacing',
                style: PlanoraTypography.bodySmall,
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ...?profile?.travelTaste.companions,
                  ...?profile?.travelTaste.interests,
                  ...?profile?.travelTaste.surprises,
                  ...?profile?.travelTaste.avoidances,
                  ...?profile?.travelTaste.specialNeeds,
                ]
                    .take(8)
                    .map(
                      (tag) => PlanoraStatusTag(
                        label: tag,
                        tone: PlanoraTagTone.neutral,
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(
                    'Customize preferences',
                    style: PlanoraTypography.labelLarge.copyWith(
                      fontSize: 12.5,
                      color: PlanoraColors.accentInk,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    LucideIcons.chevronRight,
                    size: 14,
                    color: PlanoraColors.accentInk,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Travel Stories Metrics
        PlanoraCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Travel Stories',
                      overflow: TextOverflow.ellipsis,
                      style: PlanoraTypography.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const PlanoraStatusTag(
                    label: '2026 RECAP',
                    tone: PlanoraTagTone.coral,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _StoryMetric(
                      num: '$displayCountries',
                      label: 'COUNTRIES',
                    ),
                  ),
                  Expanded(
                    child: _StoryMetric(
                      num: '$displayCities',
                      label: 'CITIES',
                    ),
                  ),
                  Expanded(
                    child: _StoryMetric(
                      num: '$displayStories',
                      label: 'STORIES',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Library 2-column Bento
        Row(
          children: [
            Expanded(
              child: PlanoraCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: const BoxDecoration(
                        color: PlanoraColors.accentSoft,
                        borderRadius: PlanoraRadii.smBorder,
                      ),
                      child: const Icon(
                        LucideIcons.star,
                        size: 18,
                        color: PlanoraColors.accentInk,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text('Saved Places', style: PlanoraTypography.titleSmall),
                    Text(
                      '$foldersCount folders',
                      style: PlanoraTypography.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: PlanoraCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: const BoxDecoration(
                        color: PlanoraColors.sageSoft,
                        borderRadius: PlanoraRadii.smBorder,
                      ),
                      child: const Icon(
                        LucideIcons.bookmark,
                        size: 18,
                        color: PlanoraColors.sageInk,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text('Subscriptions', style: PlanoraTypography.titleSmall),
                    Text(
                      'Curated guides',
                      style: PlanoraTypography.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );

    final settingsColumn = PlanoraCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PlanoraSectionHeader(title: 'Settings & Account'),
          if (profile != null)
            _SettingsRow(
              icon: LucideIcons.pencil,
              label: 'Edit Profile',
              onTap: () => _openEditProfileDialog(context, ref, profile),
            ),
          _SettingsRow(
            icon: LucideIcons.trash2,
            label: 'Plan Trash',
            trailing: trashedCount > 0
                ? PlanoraStatusTag(
                    label: '$trashedCount',
                    tone: PlanoraTagTone.coral,
                  )
                : null,
            onTap: () => _openPlanTrashDialog(context, ref),
          ),
          _SettingsRow(
            icon: LucideIcons.palette,
            label: 'Design System Showcase',
            onTap: () => context.push('/design-system'),
          ),
          _SettingsRow(
            icon: LucideIcons.globe,
            label: 'Language',
            trailing: Text(
              'English',
              style: PlanoraTypography.bodySmall,
            ),
            onTap: () {},
          ),
          _SettingsRow(
            icon: LucideIcons.wifiOff,
            label: 'Offline Demo Mode',
            trailing: PlanoraStatusTag(
              label: isDemo ? 'ACTIVE' : 'OFF',
              tone: isDemo ? PlanoraTagTone.ochre : PlanoraTagTone.neutral,
            ),
            onTap: () =>
                ref.read(offlineDemoModeProvider.notifier).toggle(),
          ),
          _SettingsRow(
            icon: LucideIcons.logOut,
            label: isDemo ? 'Exit Demo Mode' : 'Sign Out',
            isDestructive: true,
            showDivider: false,
            onTap: () => _signOut(ref),
          ),
        ],
      ),
    );

    return Column(
      children: [
        // Sticky Profile Header
        Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(pad, PlanoraSpacing.md, pad, 12),
          decoration: const BoxDecoration(
            color: PlanoraColors.canvas,
            border: Border(
              bottom: BorderSide(color: PlanoraColors.border, width: 1),
            ),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('Profile', style: PlanoraTypography.headlineLarge),
              ),
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(pad, PlanoraSpacing.md, pad, 36),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: context.isExpanded
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 6, child: profileColumn),
                          const SizedBox(width: PlanoraSpacing.md),
                          Expanded(flex: 5, child: settingsColumn),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          profileColumn,
                          const SizedBox(height: PlanoraSpacing.md),
                          settingsColumn,
                        ],
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _EditProfileDialog extends ConsumerStatefulWidget {
  const _EditProfileDialog({required this.profile});

  final UserProfile profile;

  @override
  ConsumerState<_EditProfileDialog> createState() => _EditProfileDialogState();
}

class _EditProfileDialogState extends ConsumerState<_EditProfileDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _handleCtrl;
  late final TextEditingController _cityCtrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.profile.displayName);
    _handleCtrl = TextEditingController(text: widget.profile.handle);
    _cityCtrl = TextEditingController(text: widget.profile.homeCity);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _handleCtrl.dispose();
    _cityCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: PlanoraColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: PlanoraRadii.cardBorder,
        side: BorderSide(color: PlanoraColors.border),
      ),
      title: Text('Edit Profile', style: PlanoraTypography.headlineMedium),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PlanoraTextField(
              label: 'Display Name',
              controller: _nameCtrl,
              prefixIcon: LucideIcons.user,
            ),
            const SizedBox(height: 12),
            PlanoraTextField(
              label: 'Handle',
              controller: _handleCtrl,
              prefixIcon: LucideIcons.atSign,
            ),
            const SizedBox(height: 12),
            PlanoraTextField(
              label: 'Home City',
              controller: _cityCtrl,
              prefixIcon: LucideIcons.mapPin,
            ),
          ],
        ),
      ),
      actions: [
        PlanoraButton(
          label: 'Cancel',
          variant: PlanoraButtonVariant.ghost,
          compact: true,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        PlanoraButton(
          label: 'Save',
          variant: PlanoraButtonVariant.accent,
          compact: true,
          onPressed: () async {
            await ref.read(profileRepositoryProvider).updateProfile(
                  widget.profile.copyWith(
                    displayName: _nameCtrl.text.trim().isEmpty
                        ? widget.profile.displayName
                        : _nameCtrl.text.trim(),
                    handle: _handleCtrl.text.trim().isEmpty
                        ? widget.profile.handle
                        : _handleCtrl.text.trim(),
                    homeCity: _cityCtrl.text.trim().isEmpty
                        ? widget.profile.homeCity
                        : _cityCtrl.text.trim(),
                  ),
                );
            if (context.mounted) Navigator.of(context).pop(true);
          },
        ),
      ],
    );
  }
}

class _StoryMetric extends StatelessWidget {
  const _StoryMetric({required this.num, required this.label});

  final String num;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(num, style: PlanoraTypography.headlineLarge),
        const SizedBox(height: 2),
        Text(
          label,
          style: PlanoraTypography.monoTag.copyWith(
            fontSize: 9.5,
            color: PlanoraColors.inkMuted,
          ),
        ),
      ],
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailing,
    this.isDestructive = false,
    this.showDivider = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Widget? trailing;
  final bool isDestructive;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final color =
        isDestructive ? PlanoraColors.danger : PlanoraColors.inkPrimary;
    return Column(
      children: [
        InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 13),
            child: Row(
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: PlanoraTypography.titleSmall.copyWith(color: color),
                  ),
                ),
                if (trailing != null) ...[
                  trailing!,
                  const SizedBox(width: 6),
                ],
                Icon(
                  LucideIcons.chevronRight,
                  size: 16,
                  color: isDestructive
                      ? PlanoraColors.danger
                      : PlanoraColors.inkMuted,
                ),
              ],
            ),
          ),
        ),
        if (showDivider) const Divider(),
      ],
    );
  }
}
