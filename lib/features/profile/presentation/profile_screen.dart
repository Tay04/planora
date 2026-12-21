import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../../../core/responsive/planora_breakpoints.dart';
import '../../../core/theme/planora_assets.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/widgets/animated_image_preview.dart';
import '../../../core/widgets/animated_navigation_arrow.dart';
import '../../../core/widgets/loading_button.dart';
import '../../../core/widgets/planora_button.dart';
import '../../../core/widgets/planora_card.dart';
import '../../../core/widgets/planora_section_header.dart';
import '../../../core/widgets/planora_status_tag.dart';
import '../../../core/widgets/planora_user_avatar.dart';
import '../../plan_hub/domain/trip_models.dart';
import '../domain/user_profile.dart';

/// Profile & Settings Screen (`/profile`):
/// - Profile Header with live circular Profile Photo (or initials fallback)
/// - Travel Preferences 6-step Wizard card
/// - Travel Stories with dynamic year filter derived strictly from trip travel dates
/// - Navigation to full-screen Edit Profile (`/profile/edit`) & Plan Trash (`/profile/trash`)
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  int? _selectedStoryYear;

  Future<void> _confirmAndSignOut() async {
    await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      builder: (dialogCtx) => _SignOutConfirmDialog(
        onConfirmSignOut: () => ref.read(authRepositoryProvider).signOut(),
      ),
    );
  }

  /// Collects all unique travel years across active (non-trashed) trips
  /// strictly from `startDate`..`endDate` (never creation date, never hardcoded).
  List<int> _extractAvailableYears(List<Trip> activeTrips) {
    final years = <int>{};
    for (final trip in activeTrips) {
      if (trip.status == TripStatus.trashed) continue;
      years.addAll(trip.travelYears);
    }
    final sorted = years.toList()..sort((a, b) => b.compareTo(a));
    return sorted;
  }

  /// Computes Countries, Cities, and Stories strictly for [year] across unique
  /// non-trashed trips spanning that year (cross-year trips counted once per year).
  ({int countries, int cities, int stories}) _computeYearStats(
    List<Trip> activeTrips,
    int year,
  ) {
    final seenTripIds = <String>{};
    final countries = <String>{};
    final cities = <String>{};

    for (final trip in activeTrips) {
      if (trip.status == TripStatus.trashed) continue;
      if (!trip.travelYears.contains(year)) continue;
      if (!seenTripIds.add(trip.id)) continue;

      final country = trip.destination.country.trim().toLowerCase();
      final city = trip.destination.city.trim().toLowerCase();
      if (country.isNotEmpty) countries.add(country);
      if (city.isNotEmpty) cities.add(city);
    }

    return (
      countries: countries.length,
      cities: cities.length,
      stories: seenTripIds.length,
    );
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(userProfileProvider);
    final activeTrips = ref.watch(tripsStreamProvider).value ?? const <Trip>[];
    final currentUid = ref.watch(authStateProvider).value?.uid;
    final trashedCount = (ref.watch(trashedTripsStreamProvider).value ?? const [])
        .where((t) => currentUid == null || t.createdBy == currentUid)
        .length;
    final pad = context.horizontalPadding;
    final profile = profileAsync.value;

    // Dynamic Travel Stories year calculation
    final availableYears = _extractAvailableYears(activeTrips);
    final currentCalendarYear = DateTime.now().year;
    final int activeYear;
    if (_selectedStoryYear != null &&
        availableYears.contains(_selectedStoryYear)) {
      activeYear = _selectedStoryYear!;
    } else if (availableYears.contains(currentCalendarYear)) {
      activeYear = currentCalendarYear;
    } else if (availableYears.isNotEmpty) {
      activeYear = availableYears.first;
    } else {
      activeYear = currentCalendarYear;
    }

    final yearStats = _computeYearStats(activeTrips, activeYear);

    final subtitleParts = <String>[
      if (profile != null && profile.homeCity.trim().isNotEmpty)
        profile.homeCity.trim(),
      if (profile != null && profile.email.trim().isNotEmpty)
        profile.email.trim(),
    ];

    final profileColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // User Header (Soft Sky-Blue Profile Banner with Circular Photo / Initials)
        // Tapping Profile Photo opens AnimatedImagePreview; tapping the rest
        // of the card navigates to Edit Profile.
        PlanoraCard(
          key: const ValueKey('profile-header-card'),
          backgroundColor: PlanoraColors.accentSoft,
          borderColor: PlanoraColors.accentBorder,
          padding: const EdgeInsets.all(14),
          onTap: profile != null ? () => context.push('/profile/edit') : null,
          child: Row(
            children: [
              _ProfileHeaderAvatar(profile: profile),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      profile?.displayName ?? 'Traveler',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PlanoraTypography.headlineMedium.copyWith(
                        fontSize: 20,
                      ),
                    ),
                    if (subtitleParts.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitleParts.first,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PlanoraTypography.bodySmall.copyWith(
                          color: PlanoraColors.inkSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Travel Preferences Card (launches 6-step Travel Preferences Wizard)
        PlanoraCard(
          key: const ValueKey('profile-travel-taste-card'),
          onTap: () => context.push('/profile/travel-taste'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Travel Preferences',
                          overflow: TextOverflow.ellipsis,
                          style: PlanoraTypography.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        const PlanoraStatusTag(
                          label: '6-STEP WIZARD',
                          tone: PlanoraTagTone.ochre,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Personalizes Ask AI itineraries, dining & daily pacing',
                          style: PlanoraTypography.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Image.asset(
                    PlanoraAssets.mascotPlanning,
                    width: 68,
                    height: 68,
                    fit: BoxFit.contain,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (profile == null || profile.travelTaste.isEmpty)
                Text(
                  'No travel preferences set yet.',
                  key: const ValueKey('profile-empty-preferences-text'),
                  style: PlanoraTypography.bodySmall.copyWith(
                    color: PlanoraColors.inkMuted,
                    fontStyle: FontStyle.italic,
                  ),
                )
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ...profile.travelTaste.companions,
                    ...profile.travelTaste.interests,
                    ...profile.travelTaste.surprises,
                    ...profile.travelTaste.avoidances,
                    ...profile.travelTaste.specialNeeds,
                  ]
                      .take(8)
                      .map(
                        (tag) => PlanoraStatusTag(
                          label: tag,
                          tone: PlanoraTagTone.coral,
                        ),
                      )
                      .toList(),
                ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Customize preferences',
                    style: PlanoraTypography.labelLarge.copyWith(
                      fontSize: 13,
                      color: PlanoraColors.accent,
                    ),
                  ),
                  const AnimatedNavigationArrow(
                    icon: LucideIcons.chevronRight,
                    size: 16,
                    color: PlanoraColors.accent,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Travel Stories Metrics with Dynamic Year Filter
        PlanoraCard(
          key: const ValueKey('profile-travel-stories-card'),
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
                  if (availableYears.length > 1)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 2,
                      ),
                      decoration: const BoxDecoration(
                        color: PlanoraColors.ochreSoft,
                        borderRadius: PlanoraRadii.pillBorder,
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int>(
                          key: const ValueKey('travel-stories-year-dropdown'),
                          value: activeYear,
                          isDense: true,
                          dropdownColor: PlanoraColors.surface,
                          icon: const Padding(
                            padding: EdgeInsets.only(left: 4),
                            child: Icon(
                              LucideIcons.chevronDown,
                              size: 13,
                              color: PlanoraColors.ochreInk,
                            ),
                          ),
                          style: PlanoraTypography.monoTag.copyWith(
                            color: PlanoraColors.ochreInk,
                          ),
                          items: availableYears.map((y) {
                            return DropdownMenuItem<int>(
                              key: ValueKey('travel-stories-year-$y'),
                              value: y,
                              child: Text('$y RECAP'),
                            );
                          }).toList(),
                          onChanged: (y) {
                            if (y != null) {
                              setState(() => _selectedStoryYear = y);
                            }
                          },
                        ),
                      ),
                    )
                  else
                    PlanoraStatusTag(
                      key: const ValueKey('travel-stories-year-tag'),
                      label: '$activeYear RECAP',
                      tone: PlanoraTagTone.ochre,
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
                      key: const ValueKey('travel-stories-countries'),
                      num: '${yearStats.countries}',
                      label: 'COUNTRIES',
                      icon: LucideIcons.globe,
                    ),
                  ),
                  Expanded(
                    child: _StoryMetric(
                      key: const ValueKey('travel-stories-cities'),
                      num: '${yearStats.cities}',
                      label: 'CITIES',
                      assetPath: PlanoraAssets.icDestination,
                    ),
                  ),
                  Expanded(
                    child: _StoryMetric(
                      key: const ValueKey('travel-stories-count'),
                      num: '${yearStats.stories}',
                      label: 'STORIES',
                      assetPath: PlanoraAssets.decoPostcard,
                    ),
                  ),
                ],
              ),
            ],
          ),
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
              key: const ValueKey('profile-edit-row'),
              icon: LucideIcons.pencil,
              label: 'Edit Profile',
              onTap: () => context.push('/profile/edit'),
            ),
          _SettingsRow(
            key: const ValueKey('profile-plan-trash-row'),
            icon: LucideIcons.trash2,
            label: 'Plan Trash',
            trailing: trashedCount > 0
                ? PlanoraStatusTag(
                    label: '$trashedCount',
                    tone: PlanoraTagTone.coral,
                  )
                : null,
            onTap: () => context.push('/profile/trash'),
          ),
          _SettingsRow(
            key: const ValueKey('profile-language-row'),
            icon: LucideIcons.globe,
            label: 'Language',
            trailing: Text(
              'English',
              style: PlanoraTypography.bodySmall,
            ),
            showChevron: false,
            onTap: null,
          ),
          _SettingsRow(
            key: const ValueKey('profile-sign-out-row'),
            icon: LucideIcons.logOut,
            label: 'Sign Out',
            isDestructive: true,
            showDivider: false,
            onTap: _confirmAndSignOut,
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

class _ProfileHeaderAvatar extends StatelessWidget {
  const _ProfileHeaderAvatar({required this.profile});

  final UserProfile? profile;

  @override
  Widget build(BuildContext context) {
    final photoUrl = profile?.photoUrl?.trim();
    final hasPhoto = photoUrl != null && photoUrl.isNotEmpty;

    final avatar = PlanoraUserAvatar(
      uid: profile?.uid ?? '',
      initials: profile?.initials ?? 'TR',
      fallbackPhotoUrl: photoUrl,
      size: 56,
      backgroundColor: PlanoraColors.accent,
      textColor: Colors.white,
      textStyle: PlanoraTypography.headlineLarge.copyWith(
        color: Colors.white,
      ),
    );

    if (!hasPhoto) return avatar;

    return Builder(
      builder: (avatarCtx) => MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          key: const ValueKey('profile-avatar-preview-trigger'),
          behavior: HitTestBehavior.opaque,
          onTap: () => showAnimatedImagePreview(
            avatarCtx,
            imageProvider: NetworkImage(photoUrl),
            sourceRect: captureWidgetGlobalRect(avatarCtx),
            sourceBorderRadius: BorderRadius.circular(28),
            title: profile?.displayName ?? 'Profile Photo',
            semanticsLabel: 'Profile photo preview',
          ),
          child: avatar,
        ),
      ),
    );
  }
}

class _StoryMetric extends StatelessWidget {
  const _StoryMetric({
    super.key,
    required this.num,
    required this.label,
    this.icon,
    this.assetPath,
  });

  final String num;
  final String label;
  final IconData? icon;
  final String? assetPath;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (assetPath != null)
          Image.asset(
            assetPath!,
            width: 24,
            height: 24,
            fit: BoxFit.contain,
          )
        else if (icon != null)
          Icon(icon, size: 22, color: PlanoraColors.accent),
        const SizedBox(height: 6),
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
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailing,
    this.isDestructive = false,
    this.showDivider = true,
    this.showChevron = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool isDestructive;
  final bool showDivider;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final color =
        isDestructive ? PlanoraColors.danger : PlanoraColors.inkPrimary;
    final rowBody = Padding(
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
            if (showChevron) const SizedBox(width: 6),
          ],
          if (showChevron)
            AnimatedNavigationArrow(
              icon: LucideIcons.chevronRight,
              size: 16,
              color: isDestructive
                  ? PlanoraColors.danger
                  : PlanoraColors.inkMuted,
              enabled: onTap != null,
            ),
        ],
      ),
    );

    return Column(
      children: [
        if (onTap != null)
          NavigationArrowInteraction(
            child: InkWell(onTap: onTap, child: rowBody),
          )
        else
          rowBody,
        if (showDivider) const Divider(),
      ],
    );
  }
}

class _SignOutConfirmDialog extends StatefulWidget {
  const _SignOutConfirmDialog({required this.onConfirmSignOut});

  final Future<void> Function() onConfirmSignOut;

  @override
  State<_SignOutConfirmDialog> createState() => _SignOutConfirmDialogState();
}

class _SignOutConfirmDialogState extends State<_SignOutConfirmDialog> {
  bool _signingOut = false;
  String? _error;

  Future<void> _handleSignOut() async {
    if (_signingOut) return;
    setState(() {
      _signingOut = true;
      _error = null;
    });
    try {
      await widget.onConfirmSignOut();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _signingOut = false;
        _error = 'Unable to sign out right now. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_signingOut,
      child: AlertDialog(
        key: const ValueKey('sign-out-confirm-dialog'),
        backgroundColor: PlanoraColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: PlanoraRadii.cardBorder,
        ),
        title: Text(
          'Are you sure you want to sign out?',
          style: PlanoraTypography.headlineMedium.copyWith(fontSize: 18),
        ),
        content: _error == null
            ? null
            : Text(
                _error!,
                key: const ValueKey('sign-out-error-text'),
                style: PlanoraTypography.bodySmall.copyWith(
                  color: PlanoraColors.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
        actions: [
          Row(
            children: [
              Expanded(
                child: PlanoraButton(
                  key: const ValueKey('sign-out-cancel-btn'),
                  label: 'Cancel',
                  variant: PlanoraButtonVariant.secondary,
                  compact: true,
                  fullWidth: true,
                  onPressed: _signingOut
                      ? null
                      : () => Navigator.of(context).pop(false),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: LoadingButton(
                  key: const ValueKey('sign-out-confirm-btn'),
                  label: 'Sign Out',
                  loadingLabel: 'Signing out...',
                  successLabel: 'Signed out!',
                  compact: true,
                  fullWidth: true,
                  backgroundColor: PlanoraColors.danger,
                  foregroundColor: Colors.white,
                  state: _signingOut
                      ? LoadingButtonState.loading
                      : LoadingButtonState.idle,
                  onPressed: _signingOut ? null : _handleSignOut,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
