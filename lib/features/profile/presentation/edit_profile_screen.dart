import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../app/app_providers.dart';
import '../../../core/network/planora_api_client.dart';
import '../../../core/responsive/planora_breakpoints.dart';
import '../../../core/theme/planora_colors.dart';
import '../../../core/theme/planora_tokens.dart';
import '../../../core/theme/planora_typography.dart';
import '../../../core/utils/planora_image_picker.dart';
import '../../../core/widgets/error_shake.dart';
import '../../../core/widgets/loading_button.dart';
import '../../../core/widgets/planora_button.dart';
import '../../../core/widgets/planora_image_source_sheet.dart';
import '../../../core/widgets/planora_sliding_tabs.dart';
import '../../itinerary/data/geo_weather_repository.dart';
import '../domain/user_profile.dart';

/// Full-screen Edit Profile page (`/profile/edit`):
/// - Top AppBar: Back | Edit Profile | Save (no Cancel button, no dialog)
/// - Circular Profile Photo with device upload + live preview
/// - Display Name (non-blank validation)
/// - Home City selector backed by live Geoapify city search
/// - Gender toggle pills (Male / Female / unset)
/// - No Handle or Bio/Signature fields
class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final TextEditingController _nameCtrl = TextEditingController();
  bool _hydrated = false;
  bool _saving = false;
  bool _saveSuccess = false;
  bool _didSave = false;
  bool _uploadingPhoto = false;
  String? _error;
  String? _nameError;
  int _nameShakeTrigger = 0;

  String _homeCity = '';
  String? _gender; // 'male' | 'female' | null
  String? _photoUrl;
  Uint8List? _previewBytes;
  PickedImageData? _pendingPhoto;

  // Baseline snapshot of saved profile values for accurate dirty-state detection.
  String _baselineDisplayName = '';
  String _baselineHomeCity = '';
  String? _baselineGender;
  String? _baselinePhotoUrl;

  @override
  void initState() {
    super.initState();
    _nameCtrl.addListener(_onFieldChanged);
  }

  void _onFieldChanged() {
    if (!mounted) return;
    final trimmed = _nameCtrl.text.trim();
    if (_nameError != null && trimmed.isNotEmpty && trimmed.length <= 60) {
      _nameError = null;
    }
    setState(() {});
  }

  @override
  void dispose() {
    _nameCtrl.removeListener(_onFieldChanged);
    _nameCtrl.dispose();
    super.dispose();
  }

  void _hydrate(UserProfile profile) {
    if (_hydrated) return;
    _hydrated = true;
    _nameCtrl.text = profile.displayName;
    _homeCity = profile.homeCity;
    _gender = profile.gender;
    _photoUrl = profile.photoUrl;
    _baselineDisplayName = profile.displayName.trim();
    _baselineHomeCity = profile.homeCity.trim();
    _baselineGender = profile.gender;
    _baselinePhotoUrl = profile.photoUrl;
  }

  bool _hasUnsavedChanges(UserProfile profile) {
    final nameChanged = _nameCtrl.text.trim() != _baselineDisplayName;
    final cityChanged = _homeCity.trim() != _baselineHomeCity;
    final genderChanged = _gender != _baselineGender;
    final photoChanged = _photoUrl != _baselinePhotoUrl ||
        _previewBytes != null ||
        _pendingPhoto != null;
    return nameChanged || cityChanged || genderChanged || photoChanged;
  }

  Future<void> _pickAvatarPhoto() async {
    if (_uploadingPhoto || _saving) return;
    setState(() => _error = null);
    try {
      final picked = await showPlanoraImageSourceSheet(
        context,
        title: 'Profile Photo',
        subtitle: 'Choose a photo from your library or take a new one.',
      );
      if (picked == null || !mounted) return;
      // Update local preview immediately; upload to Cloudinary only on Save.
      setState(() {
        _pendingPhoto = picked;
        _previewBytes = picked.bytes;
        _error = null;
      });
    } on PlanoraCameraException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _openHomeCitySearch() async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: PlanoraColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (modalCtx) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(modalCtx).bottom,
        ),
        child: SizedBox(
          height: MediaQuery.sizeOf(modalCtx).height * 0.72,
          child: _HomeCitySearchSheet(initialCity: _homeCity),
        ),
      ),
    );
    if (chosen != null && mounted) {
      setState(() {
        _homeCity = chosen;
        _error = null;
      });
    }
  }

  Future<void> _save(UserProfile profile) async {
    if (_saving || _uploadingPhoto || !_hasUnsavedChanges(profile)) return;
    final trimmedName = _nameCtrl.text.trim();
    if (trimmedName.isEmpty) {
      setState(() {
        _nameError = 'Display name cannot be empty.';
        _error = null;
        _nameShakeTrigger++;
      });
      return;
    }
    if (trimmedName.length > 60) {
      setState(() {
        _nameError = 'Display name must be 60 characters or fewer.';
        _error = null;
        _nameShakeTrigger++;
      });
      return;
    }

    final authUid = (ref.read(authStateProvider).value ??
            ref.read(authRepositoryProvider).currentUser)
        ?.uid
        .trim();
    if (authUid == null || authUid.isEmpty || authUid != profile.uid) {
      setState(() => _error = 'Please sign in again to save profile changes.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
      _nameError = null;
    });

    // Upload newly selected avatar to Cloudinary only when user clicks Save.
    String? effectivePhotoUrl = _photoUrl;
    if (_pendingPhoto != null) {
      setState(() => _uploadingPhoto = true);
      try {
        effectivePhotoUrl = await ref
            .read(phase4ToolsRepositoryProvider)
            .uploadImageStrict(_pendingPhoto!, folder: 'avatars');
        if (!mounted) return;
        setState(() {
          _photoUrl = effectivePhotoUrl;
          _pendingPhoto = null;
          _uploadingPhoto = false;
        });
      } on ApiException catch (e) {
        if (!mounted) return;
        setState(() {
          _uploadingPhoto = false;
          _saving = false;
          _error = '${e.message} Tap Save to retry.';
        });
        return;
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _uploadingPhoto = false;
          _saving = false;
          _error =
              'Unable to upload profile photo right now. Please tap Save to retry.';
        });
        return;
      }
    }

    var saveSucceeded = false;
    try {
      final updated = profile.copyWith(
        displayName: trimmedName,
        homeCity: _homeCity.trim(),
        photoUrl: effectivePhotoUrl,
        clearPhotoUrl: effectivePhotoUrl == null,
        gender: _gender,
        clearGender: _gender == null,
        updatedAt: DateTime.now(),
      );
      await ref.read(profileRepositoryProvider).updateProfile(updated);
      saveSucceeded = true;

      // Keep Firebase Auth currentUser display name & avatar synchronized
      // (best-effort so Firestore profile save always completes cleanly).
      try {
        await ref.read(authRepositoryProvider).updateAuthProfile(
              displayName: updated.displayName,
              photoUrl: updated.photoUrl ?? '',
            );
      } catch (e) {
        debugPrint('[EditProfile] Non-fatal Auth profile sync failed: $e');
      }

      // Propagate updated display name, initials & photo to owned and shared trips
      // (best-effort so profile save succeeds cleanly even if no trips exist).
      try {
        await ref.read(tripRepositoryProvider).syncMemberProfileAcrossTrips(
              uid: updated.uid,
              name: updated.displayName,
              initials: updated.initials,
              photoUrl: updated.photoUrl,
            );
      } catch (e) {
        debugPrint('[EditProfile] Non-fatal trip member sync failed: $e');
      }
    } on FirebaseException catch (e, st) {
      debugPrint(
        '[EditProfile] FirebaseException code=${e.code} message=${e.message}\n$st',
      );
      if (!mounted) return;
      final code = e.code.toLowerCase();
      final msg = switch (code) {
        'permission-denied' || 'unauthenticated' =>
          'Unable to save profile due to account permissions. Please sign in again and retry.',
        'unavailable' || 'deadline-exceeded' || 'aborted' =>
          'Network unavailable while saving profile. Your changes and photo are preserved — please retry.',
        'invalid-argument' =>
          'Some profile fields could not be validated. Please check your details and try again.',
        _ =>
          'Unable to save profile changes right now (${e.code}). Please try again.',
      };
      setState(() {
        _saving = false;
        _saveSuccess = false;
        _error = msg;
      });
      return;
    } catch (e, st) {
      debugPrint('[EditProfile] Failed to save profile: $e\n$st');
      if (!mounted) return;
      final lower = e.toString().toLowerCase();
      final msg = lower.contains('permission-denied') ||
              lower.contains('insufficient permissions') ||
              lower.contains('unauthenticated')
          ? 'Unable to save profile due to account permissions. Please sign in again and retry.'
          : lower.contains('network') || lower.contains('unavailable')
              ? 'Network unavailable while saving profile. Your changes and photo are preserved — please retry.'
              : 'Unable to save profile changes right now. Please try again.';
      setState(() {
        _saving = false;
        _saveSuccess = false;
        _error = msg;
      });
      return;
    }

    if (!saveSucceeded || !mounted) return;
    _didSave = true;
    setState(() {
      _baselineDisplayName = trimmedName;
      _baselineHomeCity = _homeCity.trim();
      _baselineGender = _gender;
      _baselinePhotoUrl = effectivePhotoUrl;
      _photoUrl = effectivePhotoUrl;
      _previewBytes = null;
      _pendingPhoto = null;
      _saving = false;
      _saveSuccess = true;
    });
    await showBriefButtonSuccessBeat(context);
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Profile updated')),
    );
    if (context.canPop()) {
      context.pop(true);
    } else {
      context.go('/profile');
    }
  }

  Future<void> _handleBackAttempt(UserProfile? profile) async {
    if (profile != null && _hasUnsavedChanges(profile) && !_saving) {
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
            'You have unsaved profile edits. Leave without saving?',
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
              key: const ValueKey('edit-profile-discard-btn'),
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
      context.pop(false);
    } else {
      context.go('/profile');
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(userProfileProvider);
    final profile = profileAsync.value;
    if (profile != null) {
      _hydrate(profile);
    }
    final pad = context.horizontalPadding;

    return PopScope(
      canPop: profile == null ||
          !_hasUnsavedChanges(profile) ||
          _saving ||
          _didSave,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleBackAttempt(profile);
        }
      },
      child: Scaffold(
        backgroundColor: PlanoraColors.canvas,
        appBar: AppBar(
          backgroundColor: PlanoraColors.canvas,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: true,
          leading: IconButton(
            key: const ValueKey('edit-profile-back-btn'),
            tooltip: 'Back',
            icon: const Icon(LucideIcons.arrowLeft),
            onPressed: () => _handleBackAttempt(profile),
          ),
          title: Text('Edit Profile', style: PlanoraTypography.headlineMedium),
          actions: [
            if (profile != null)
              Padding(
                padding: const EdgeInsets.only(right: 14),
                child: Center(
                  child: LoadingButton(
                    key: const ValueKey('edit-profile-save-btn'),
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
                    onPressed: (_saving ||
                            _uploadingPhoto ||
                            !_hasUnsavedChanges(profile))
                        ? null
                        : () => _save(profile),
                  ),
                ),
              ),
          ],
          bottom: const PreferredSize(
            preferredSize: Size.fromHeight(1),
            child: Divider(height: 1),
          ),
        ),
        body: profileAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Unable to load profile: $err',
                style: PlanoraTypography.bodySmall,
              ),
            ),
          ),
          data: (userProfile) {
            if (userProfile == null) {
              return const Center(child: Text('Profile not available'));
            }
            return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(pad, 24, pad, 40),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 540),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Centered Circular Profile Photo
                      Center(
                        child: Column(
                          children: [
                            InkWell(
                              key: const ValueKey('edit-profile-avatar-btn'),
                              customBorder: const CircleBorder(),
                              onTap: _pickAvatarPhoto,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Container(
                                    width: 96,
                                    height: 96,
                                    decoration: BoxDecoration(
                                      color: PlanoraColors.accentSoft,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: PlanoraColors.accentBorder,
                                        width: 2,
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: _buildAvatarContent(userProfile),
                                  ),
                                  Positioned(
                                    right: 0,
                                    bottom: 0,
                                    child: Container(
                                      width: 30,
                                      height: 30,
                                      decoration: BoxDecoration(
                                        color: PlanoraColors.accent,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: PlanoraColors.surface,
                                          width: 2,
                                        ),
                                      ),
                                      child: _uploadingPhoto
                                          ? const Padding(
                                              padding: EdgeInsets.all(6),
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: Colors.white,
                                              ),
                                            )
                                          : const Icon(
                                              LucideIcons.camera,
                                              size: 14,
                                              color: Colors.white,
                                            ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _uploadingPhoto
                                  ? 'Uploading photo...'
                                  : _pendingPhoto != null
                                      ? 'Preview ready · Tap Save to update'
                                      : 'Tap to change profile photo',
                              style: PlanoraTypography.bodySmall.copyWith(
                                color: _pendingPhoto != null
                                    ? PlanoraColors.accentInk
                                    : PlanoraColors.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),

                      if (_error != null) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          margin: const EdgeInsets.only(bottom: 16),
                          decoration: BoxDecoration(
                            color: PlanoraColors.dangerSoft,
                            borderRadius: PlanoraRadii.mdBorder,
                            border: Border.all(
                              color: PlanoraColors.danger.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Text(
                            _error!,
                            style: PlanoraTypography.bodySmall.copyWith(
                              color: PlanoraColors.danger,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],

                      // Display Name
                      Text(
                        'Display Name',
                        style: PlanoraTypography.labelLarge.copyWith(
                          color: PlanoraColors.inkSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ErrorShake(
                        key: const ValueKey('edit-profile-name-shake'),
                        trigger: _nameShakeTrigger,
                        child: TextField(
                          key: const ValueKey('edit-profile-name-input'),
                          controller: _nameCtrl,
                          textCapitalization: TextCapitalization.words,
                          style: PlanoraTypography.bodyMedium,
                          decoration: InputDecoration(
                            hintText: 'Enter your name',
                            errorText: _nameError,
                            errorMaxLines: 2,
                            filled: true,
                            fillColor: _nameError != null
                                ? PlanoraColors.dangerSoft
                                : PlanoraColors.surface,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: PlanoraRadii.mdBorder,
                              borderSide:
                                  const BorderSide(color: PlanoraColors.border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: PlanoraRadii.mdBorder,
                              borderSide:
                                  const BorderSide(color: PlanoraColors.border),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: PlanoraRadii.mdBorder,
                              borderSide: const BorderSide(
                                color: PlanoraColors.accent,
                                width: 1.5,
                              ),
                            ),
                            errorBorder: OutlineInputBorder(
                              borderRadius: PlanoraRadii.mdBorder,
                              borderSide: const BorderSide(
                                color: PlanoraColors.danger,
                                width: 1.5,
                              ),
                            ),
                            focusedErrorBorder: OutlineInputBorder(
                              borderRadius: PlanoraRadii.mdBorder,
                              borderSide: const BorderSide(
                                color: PlanoraColors.danger,
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Home City (opens Geoapify City Search Sheet)
                      Text(
                        'Home City',
                        style: PlanoraTypography.labelLarge.copyWith(
                          color: PlanoraColors.inkSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      InkWell(
                        key: const ValueKey('edit-profile-home-city-row'),
                        borderRadius: PlanoraRadii.mdBorder,
                        onTap: _openHomeCitySearch,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 15,
                          ),
                          decoration: BoxDecoration(
                            color: PlanoraColors.surface,
                            borderRadius: PlanoraRadii.mdBorder,
                            border: Border.all(color: PlanoraColors.border),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                LucideIcons.mapPin,
                                size: 17,
                                color: PlanoraColors.inkMuted,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _homeCity.trim().isEmpty
                                      ? 'Not set'
                                      : _homeCity.trim(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: PlanoraTypography.bodyMedium.copyWith(
                                    color: _homeCity.trim().isEmpty
                                        ? PlanoraColors.inkMuted
                                        : PlanoraColors.inkPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Edit',
                                style: PlanoraTypography.bodySmall.copyWith(
                                  color: PlanoraColors.accentInk,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Gender (Male / Female / optional unset)
                      Text(
                        'Gender',
                        style: PlanoraTypography.labelLarge.copyWith(
                          color: PlanoraColors.inkSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      PlanoraSlidingTabs(
                        key: const ValueKey('edit-profile-gender-sliding-tabs'),
                        indicatorKey: const ValueKey(
                          'edit-profile-gender-sliding-indicator',
                        ),
                        trackColor: PlanoraColors.surfaceSecondary,
                        trackBorderColor: PlanoraColors.border,
                        trackPadding: const EdgeInsets.all(4),
                        indicatorColor: PlanoraColors.accentSoft,
                        indicatorBorderColor: PlanoraColors.accent,
                        activeTextColor: PlanoraColors.accentInk,
                        inactiveTextColor: PlanoraColors.inkPrimary,
                        tabPadding: const EdgeInsets.symmetric(
                          vertical: 12,
                          horizontal: 10,
                        ),
                        tabSpacing: 6,
                        items: const [
                          PlanoraSlidingTabItem(
                            key: ValueKey('edit-profile-gender-male'),
                            label: 'Male',
                          ),
                          PlanoraSlidingTabItem(
                            key: ValueKey('edit-profile-gender-female'),
                            label: 'Female',
                          ),
                        ],
                        selectedIndex: _gender == 'male'
                            ? 0
                            : (_gender == 'female' ? 1 : null),
                        onSelected: (index) => setState(() {
                          final tapped = index == 0 ? 'male' : 'female';
                          _gender = _gender == tapped ? null : tapped;
                        }),
                      ),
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

  Widget _buildAvatarContent(UserProfile profile) {
    if (_previewBytes != null) {
      return Image.memory(_previewBytes!, fit: BoxFit.cover);
    }
    final url = _photoUrl?.trim();
    if (url != null && url.isNotEmpty) {
      return Image.network(
        url,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _initialsFallback(profile),
      );
    }
    return _initialsFallback(profile);
  }

  Widget _initialsFallback(UserProfile profile) {
    return Container(
      color: PlanoraColors.accent,
      alignment: Alignment.center,
      child: Text(
        profile.initials,
        style: PlanoraTypography.displayHero.copyWith(
          color: Colors.white,
          fontSize: 30,
        ),
      ),
    );
  }
}

/// Real Geoapify-backed city search sheet for selecting Home City.
class _HomeCitySearchSheet extends ConsumerStatefulWidget {
  const _HomeCitySearchSheet({required this.initialCity});

  final String initialCity;

  @override
  ConsumerState<_HomeCitySearchSheet> createState() =>
      _HomeCitySearchSheetState();
}

class _HomeCitySearchSheetState extends ConsumerState<_HomeCitySearchSheet> {
  final TextEditingController _ctrl = TextEditingController();
  Timer? _debounce;
  bool _loading = false;
  String? _error;
  List<PlaceSuggestion> _results = const [];

  @override
  void initState() {
    super.initState();
    _ctrl.text = widget.initialCity;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String raw) {
    final query = raw.trim();
    _debounce?.cancel();
    if (query.length < 2) {
      setState(() {
        _results = const [];
        _loading = false;
        _error = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    _debounce = Timer(const Duration(milliseconds: 280), () async {
      try {
        final places = await ref
            .read(geoWeatherRepositoryProvider)
            .searchPlaces(query: query);
        if (!mounted || _ctrl.text.trim() != query) return;
        // Deduplicate by "City, Country"
        final seen = <String>{};
        final deduped = <PlaceSuggestion>[];
        for (final p in places) {
          final city = p.city.trim().isNotEmpty ? p.city.trim() : p.title.trim();
          final key = '${city.toLowerCase()}|${p.country.trim().toLowerCase()}';
          if (city.isNotEmpty && seen.add(key)) {
            deduped.add(p);
          }
        }
        setState(() {
          _results = deduped;
          _loading = false;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = 'Unable to search cities right now. Please try again.';
        });
      }
    });
  }

  String _formatCityCountry(PlaceSuggestion p) {
    final city = p.city.trim().isNotEmpty ? p.city.trim() : p.title.trim();
    final country = p.country.trim();
    if (country.isEmpty) return city;
    if (city.toLowerCase() == country.toLowerCase()) return city;
    return '$city, $country';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Select Home City',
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
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: TextField(
            key: const ValueKey('home-city-search-input'),
            controller: _ctrl,
            autofocus: true,
            onChanged: _onQueryChanged,
            decoration: InputDecoration(
              hintText: 'Search city or country...',
              prefixIcon: const Icon(LucideIcons.search, size: 17),
              suffixIcon: _ctrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(LucideIcons.x, size: 16),
                      onPressed: () {
                        _ctrl.clear();
                        _onQueryChanged('');
                      },
                    )
                  : null,
              filled: true,
              fillColor: PlanoraColors.surfaceSecondary,
              border: OutlineInputBorder(
                borderRadius: PlanoraRadii.mdBorder,
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: PlanoraTypography.bodySmall
                              .copyWith(color: PlanoraColors.danger),
                        ),
                      ),
                    )
                  : _results.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              _ctrl.text.trim().length < 2
                                  ? 'Type a city name to search real destinations.'
                                  : 'No matching cities found.',
                              textAlign: TextAlign.center,
                              style: PlanoraTypography.bodySmall,
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          itemCount: _results.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, idx) {
                            final item = _results[idx];
                            final formatted = _formatCityCountry(item);
                            return ListTile(
                              key: ValueKey('home-city-result-$idx'),
                              leading: const Icon(
                                LucideIcons.mapPin,
                                size: 18,
                                color: PlanoraColors.accentInk,
                              ),
                              title: Text(
                                formatted,
                                style: PlanoraTypography.titleSmall,
                              ),
                              subtitle: item.address.isNotEmpty
                                  ? Text(
                                      item.address,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PlanoraTypography.bodySmall,
                                    )
                                  : null,
                              onTap: () => Navigator.of(context).pop(formatted),
                            );
                          },
                        ),
        ),
      ],
    );
  }
}
