import 'package:flutter/foundation.dart';

/// Cross-platform deep-link & invite-URL helpers for Android App Links,
/// iOS Universal Links, custom `planora://` scheme, and Flutter Web path URLs.
abstract final class DeepLinkUtils {
  /// Default production Firebase Hosting origin for `planora-456d0`.
  /// Can be overridden at build time with `--dart-define=APP_BASE_URL=https://...`.
  static const String configuredBaseUrl = String.fromEnvironment(
    'APP_BASE_URL',
    defaultValue: 'https://planora-456d0.web.app',
  );

  /// Extracts an invite token from any supported deep-link format:
  /// - `https://planora-456d0.web.app/invite/<token>`
  /// - `https://planora-456d0.web.app/#/invite/<token>`
  /// - `planora://invite/<token>`
  /// - `/invite/<token>`
  static String? extractInviteToken(Uri uri) {
    // 1. Custom URL scheme: planora://invite/<token>
    if (uri.scheme == 'planora' && uri.host.toLowerCase() == 'invite') {
      final segs = uri.pathSegments.where((s) => s.trim().isNotEmpty).toList();
      if (segs.isNotEmpty) return segs.first.trim();
    }

    // 2. Standard path URL: /invite/<token>
    final pathSegs = uri.pathSegments.where((s) => s.trim().isNotEmpty).toList();
    final inviteIdx = pathSegs.indexWhere((s) => s.toLowerCase() == 'invite');
    if (inviteIdx != -1 && inviteIdx + 1 < pathSegs.length) {
      return pathSegs[inviteIdx + 1].trim();
    }

    // 3. Legacy hash fragment URL: /#/invite/<token>
    if (uri.fragment.isNotEmpty) {
      final fragPath = uri.fragment.startsWith('/')
          ? uri.fragment
          : '/${uri.fragment}';
      final fragUri = Uri.tryParse(fragPath);
      if (fragUri != null) {
        final fragSegs =
            fragUri.pathSegments.where((s) => s.trim().isNotEmpty).toList();
        final fragIdx =
            fragSegs.indexWhere((s) => s.toLowerCase() == 'invite');
        if (fragIdx != -1 && fragIdx + 1 < fragSegs.length) {
          return fragSegs[fragIdx + 1].trim();
        }
      }
    }

    return null;
  }

  /// Builds a clean, path-based shareable invite URL without `#` fragments so
  /// Android App Links, iOS Universal Links, and Flutter Web all work identically.
  static String buildShareableInviteUrl(
    String invitePath, {
    bool isWeb = kIsWeb,
    Uri? currentWebUri,
  }) {
    final normalizedPath =
        invitePath.startsWith('/') ? invitePath : '/$invitePath';

    if (isWeb) {
      final base = currentWebUri ?? Uri.base;
      if (base.hasScheme &&
          (base.scheme == 'http' || base.scheme == 'https') &&
          base.host.isNotEmpty) {
        return '${base.origin}$normalizedPath';
      }
    }

    final cleanOrigin = configuredBaseUrl.endsWith('/')
        ? configuredBaseUrl.substring(0, configuredBaseUrl.length - 1)
        : configuredBaseUrl;
    return '$cleanOrigin$normalizedPath';
  }
}
