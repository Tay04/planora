import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/app_providers.dart';
import '../theme/planora_colors.dart';
import '../theme/planora_typography.dart';

/// Unified, reactive circular user avatar widget resolved by Firebase Auth UID.
///
/// Resolution order (real-time, never relying solely on stale trip/expense snapshots):
/// 1. If `uid` matches the signed-in user, reads live `userProfileProvider` (`users/{uid}`).
/// 2. Otherwise watches the non-PII public avatar mirror `userAvatarProvider(uid)`
///    (`user_avatars/{uid}`) so changes propagate live across all collaborator devices.
/// 3. Falls back to [fallbackPhotoUrl] if no live profile/mirror document exists yet.
/// 4. If no photo is set or the network image fails to load, displays circular initials.
class PlanoraUserAvatar extends ConsumerWidget {
  const PlanoraUserAvatar({
    super.key,
    required this.uid,
    required this.initials,
    this.fallbackPhotoUrl,
    this.size = 32,
    this.backgroundColor = PlanoraColors.accentSoft,
    this.textColor = PlanoraColors.accentInk,
    this.borderColor,
    this.borderWidth = 1,
    this.textStyle,
  });

  final String uid;
  final String initials;
  final String? fallbackPhotoUrl;
  final double size;
  final Color backgroundColor;
  final Color textColor;
  final Color? borderColor;
  final double borderWidth;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trimmedUid = uid.trim();
    final currentUid = ref.watch(authStateProvider).value?.uid;

    String? resolvedPhotoUrl;
    String resolvedInitials = initials.trim().isNotEmpty ? initials.trim() : 'TR';

    if (trimmedUid.isNotEmpty && trimmedUid == currentUid) {
      final profile = ref.watch(userProfileProvider).value;
      if (profile != null && profile.uid == trimmedUid) {
        resolvedPhotoUrl = profile.photoUrl?.trim();
        if (profile.initials.trim().isNotEmpty) {
          resolvedInitials = profile.initials.trim();
        }
      } else {
        resolvedPhotoUrl = fallbackPhotoUrl?.trim();
      }
    } else if (trimmedUid.isNotEmpty) {
      final avatar = ref.watch(userAvatarProvider(trimmedUid)).value;
      if (avatar != null) {
        resolvedPhotoUrl = avatar.photoUrl?.trim();
        if (avatar.initials.trim().isNotEmpty) {
          resolvedInitials = avatar.initials.trim();
        }
      } else {
        resolvedPhotoUrl = fallbackPhotoUrl?.trim();
      }
    } else {
      resolvedPhotoUrl = fallbackPhotoUrl?.trim();
    }

    final cleanUrl =
        (resolvedPhotoUrl != null && resolvedPhotoUrl.isNotEmpty)
            ? resolvedPhotoUrl
            : null;

    Widget buildInitials() {
      final fallbackFontSize = (size * 0.36).clamp(9.0, 22.0);
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: backgroundColor,
          shape: BoxShape.circle,
          border: borderColor != null
              ? Border.all(color: borderColor!, width: borderWidth)
              : null,
        ),
        alignment: Alignment.center,
        child: Text(
          resolvedInitials,
          maxLines: 1,
          style: textStyle ??
              PlanoraTypography.monoTag.copyWith(
                color: textColor,
                fontSize: fallbackFontSize,
              ),
        ),
      );
    }

    if (cleanUrl == null) {
      return buildInitials();
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: backgroundColor,
        shape: BoxShape.circle,
        border: borderColor != null
            ? Border.all(color: borderColor!, width: borderWidth)
            : null,
      ),
      child: ClipOval(
        child: Image.network(
          cleanUrl,
          key: ValueKey('user-avatar-img-$trimmedUid-$cleanUrl'),
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => buildInitials(),
        ),
      ),
    );
  }
}
