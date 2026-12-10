import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// Structured result returned by [MapLauncher.openDirections] so UI surfaces
/// clear English feedback whenever location data is missing or launching fails.
class MapNavigationResult {
  const MapNavigationResult({
    required this.success,
    this.uri,
    this.usedCoordinates = false,
    this.errorMessage,
  });

  final bool success;
  final Uri? uri;
  final bool usedCoordinates;
  final String? errorMessage;
}

typedef MapUriLauncher = Future<bool> Function(
  Uri uri, {
  LaunchMode mode,
  String? webOnlyWindowName,
});

typedef MapCanLaunchChecker = Future<bool> Function(Uri uri);

/// Cross-platform turn-by-turn navigation launcher (Android, iOS, Flutter Web)
/// with strict coordinate validation, destination-qualified fallbacks, and
/// clear error reporting.
class MapLauncher {
  MapLauncher._();

  /// Optional test hooks so unit/widget tests can verify generated URIs and
  /// failure handling without invoking native platform channels.
  @visibleForTesting
  static MapUriLauncher? debugLaunchOverride;

  @visibleForTesting
  static MapCanLaunchChecker? debugCanLaunchOverride;

  /// Validates that [lat] and [lng] represent real, finite, non-zero WGS-84 coordinates.
  static bool hasValidCoordinates(double lat, double lng) {
    if (!lat.isFinite || !lng.isFinite) return false;
    if (lat == 0 && lng == 0) return false;
    if (lat < -90 || lat > 90) return false;
    if (lng < -180 || lng > 180) return false;
    return true;
  }

  /// Great-circle distance in kilometers between two WGS-84 coordinates.
  static double distanceKm(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const earthRadiusKm = 6371.0;
    double toRad(double d) => d * math.pi / 180.0;
    final dLat = toRad(lat2 - lat1);
    final dLng = toRad(lng2 - lng1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(toRad(lat1)) *
            math.cos(toRad(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * earthRadiusKm * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  /// Guards against corrupted or hallucinated coordinates far outside the trip's
  /// destination region when the trip destination itself has valid coordinates.
  static bool areCoordinatesConsistentWithDestination({
    required double stopLat,
    required double stopLng,
    required double destLat,
    required double destLng,
    double maxDistanceKm = 500,
  }) {
    if (!hasValidCoordinates(stopLat, stopLng)) return false;
    if (!hasValidCoordinates(destLat, destLng)) return true;
    return distanceKm(stopLat, stopLng, destLat, destLng) <= maxDistanceKm;
  }

  /// Builds a clean, deduplicated destination query combining place name,
  /// street address, city, and country so text-based fallback navigation never
  /// resolves to a similarly named place in the wrong city.
  static String buildQualifiedQuery({
    required String title,
    String address = '',
    String city = '',
    String country = '',
  }) {
    final parts = <String>[];
    void addUnique(String raw) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) return;
      final lower = trimmed.toLowerCase();
      final alreadyIncluded = parts.any(
        (existing) => existing.toLowerCase().contains(lower),
      );
      if (!alreadyIncluded) {
        parts.add(trimmed);
      }
    }

    addUnique(title);
    addUnique(address);
    addUnique(city);
    addUnique(country);
    return parts.join(', ');
  }

  static String normalizeTravelMode(String raw) {
    switch (raw.toLowerCase().trim()) {
      case 'drive':
      case 'driving':
        return 'driving';
      case 'transit':
      case 'public_transit':
        return 'transit';
      case 'walk':
      case 'walking':
      default:
        return 'walking';
    }
  }

  /// Builds the canonical Google Maps or Apple Maps navigation URI.
  /// Always prefers verified coordinates over text labels to avoid ambiguous matches.
  static Uri? buildNavigationUri({
    required double lat,
    required double lng,
    required String label,
    String travelMode = 'walking',
    bool preferAppleMaps = false,
  }) {
    final hasCoords = hasValidCoordinates(lat, lng);
    final cleanLabel = label.trim();
    if (!hasCoords && cleanLabel.isEmpty) return null;

    final mode = normalizeTravelMode(travelMode);

    if (preferAppleMaps) {
      final dirflg = switch (mode) {
        'driving' => 'd',
        'transit' => 'r',
        _ => 'w',
      };
      if (hasCoords) {
        final coordStr = '${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}';
        return Uri.https('maps.apple.com', '/', {
          'daddr': coordStr,
          if (cleanLabel.isNotEmpty) 'q': cleanLabel,
          'dirflg': dirflg,
        });
      }
      return Uri.https('maps.apple.com', '/', {
        'daddr': cleanLabel,
        'dirflg': dirflg,
      });
    }

    if (hasCoords) {
      final coordStr = '${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}';
      return Uri.https('www.google.com', '/maps/dir/', {
        'api': '1',
        'destination': coordStr,
        'travelmode': mode,
      });
    }

    return Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': cleanLabel,
      'travelmode': mode,
    });
  }

  static Future<bool> _tryLaunch(
    Uri uri, {
    required LaunchMode mode,
    String? webOnlyWindowName,
  }) async {
    try {
      final launcher = debugLaunchOverride;
      if (launcher != null) {
        return await launcher(
          uri,
          mode: mode,
          webOnlyWindowName: webOnlyWindowName,
        );
      }
      return await launchUrl(
        uri,
        mode: mode,
        webOnlyWindowName: webOnlyWindowName,
      );
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _canLaunch(Uri uri) async {
    try {
      final checker = debugCanLaunchOverride;
      if (checker != null) return await checker(uri);
      return await canLaunchUrl(uri);
    } catch (_) {
      return false;
    }
  }

  /// Opens turn-by-turn navigation in Google Maps (or Apple Maps on iOS when
  /// Google Maps is unavailable) across Android, iOS, and Flutter Web.
  static Future<MapNavigationResult> openDirections({
    required double lat,
    required double lng,
    required String label,
    String address = '',
    String city = '',
    String country = '',
    String travelMode = 'walking',
  }) async {
    final hasCoords = hasValidCoordinates(lat, lng);
    final qualifiedLabel = buildQualifiedQuery(
      title: label,
      address: address,
      city: city,
      country: country,
    );

    if (!hasCoords && qualifiedLabel.isEmpty) {
      return const MapNavigationResult(
        success: false,
        errorMessage:
            'Location details are missing for this place. Please edit the stop to add an address or select a place from search.',
      );
    }

    final googleUri = buildNavigationUri(
      lat: lat,
      lng: lng,
      label: qualifiedLabel,
      travelMode: travelMode,
      preferAppleMaps: false,
    );
    if (googleUri == null) {
      return const MapNavigationResult(
        success: false,
        errorMessage:
            'Unable to build a valid navigation link for this location.',
      );
    }

    // 1. Flutter Web: launch Google Maps in a new tab (platformDefault + _blank).
    if (kIsWeb) {
      final opened = await _tryLaunch(
        googleUri,
        mode: LaunchMode.platformDefault,
        webOnlyWindowName: '_blank',
      );
      if (opened) {
        return MapNavigationResult(
          success: true,
          uri: googleUri,
          usedCoordinates: hasCoords,
        );
      }
      return MapNavigationResult(
        success: false,
        uri: googleUri,
        usedCoordinates: hasCoords,
        errorMessage:
            'Unable to open Google Maps in a new tab. Please allow pop-ups for Planora and try again.',
      );
    }

    // 2. iOS: prefer Google Maps if installed; otherwise open Apple Maps,
    //    then fall back to in-app browser Google Maps if needed.
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      final hasGoogleMapsApp =
          await _canLaunch(Uri.parse('comgooglemaps://'));
      final primaryUri = hasGoogleMapsApp
          ? googleUri
          : (buildNavigationUri(
                lat: lat,
                lng: lng,
                label: qualifiedLabel,
                travelMode: travelMode,
                preferAppleMaps: true,
              ) ??
              googleUri);

      if (await _tryLaunch(primaryUri, mode: LaunchMode.externalApplication)) {
        return MapNavigationResult(
          success: true,
          uri: primaryUri,
          usedCoordinates: hasCoords,
        );
      }
      if (await _tryLaunch(googleUri, mode: LaunchMode.inAppBrowserView)) {
        return MapNavigationResult(
          success: true,
          uri: googleUri,
          usedCoordinates: hasCoords,
        );
      }
      return MapNavigationResult(
        success: false,
        uri: primaryUri,
        usedCoordinates: hasCoords,
        errorMessage:
            'Unable to open maps navigation on this device. Please ensure Apple Maps or Google Maps is available.',
      );
    }

    // 3. Android & Desktop Native:
    //    Try Google Maps universal URL in external app first, then native geo:
    //    URI (for Android map pickers), then platformDefault / in-app browser.
    if (await _tryLaunch(googleUri, mode: LaunchMode.externalApplication)) {
      return MapNavigationResult(
        success: true,
        uri: googleUri,
        usedCoordinates: hasCoords,
      );
    }

    if (defaultTargetPlatform == TargetPlatform.android && hasCoords) {
      final coordStr = '${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}';
      final geoQuery = qualifiedLabel.isNotEmpty
          ? '$coordStr($qualifiedLabel)'
          : coordStr;
      final geoUri = Uri(
        scheme: 'geo',
        path: coordStr,
        queryParameters: {'q': geoQuery},
      );
      if (await _tryLaunch(geoUri, mode: LaunchMode.externalApplication)) {
        return MapNavigationResult(
          success: true,
          uri: geoUri,
          usedCoordinates: true,
        );
      }
    }

    if (await _tryLaunch(googleUri, mode: LaunchMode.inAppBrowserView) ||
        await _tryLaunch(googleUri, mode: LaunchMode.platformDefault)) {
      return MapNavigationResult(
        success: true,
        uri: googleUri,
        usedCoordinates: hasCoords,
      );
    }

    return MapNavigationResult(
      success: false,
      uri: googleUri,
      usedCoordinates: hasCoords,
      errorMessage:
          'Unable to open Google Maps or a supported map app on this device.',
    );
  }
}
