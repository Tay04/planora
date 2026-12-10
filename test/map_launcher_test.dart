import 'package:flutter_test/flutter_test.dart';
import 'package:planora/core/utils/map_launcher.dart';
import 'package:url_launcher/url_launcher.dart';

void main() {
  tearDown(() {
    MapLauncher.debugLaunchOverride = null;
    MapLauncher.debugCanLaunchOverride = null;
  });

  group('MapLauncher validation, URI generation & error handling', () {
    test('hasValidCoordinates validates finite non-zero WGS-84 bounds', () {
      expect(MapLauncher.hasValidCoordinates(1.3066, 103.8518), isTrue);
      expect(MapLauncher.hasValidCoordinates(-33.8688, 151.2093), isTrue);
      expect(MapLauncher.hasValidCoordinates(0, 0), isFalse);
      expect(MapLauncher.hasValidCoordinates(91, 100), isFalse);
      expect(MapLauncher.hasValidCoordinates(10, 181), isFalse);
      expect(MapLauncher.hasValidCoordinates(double.nan, 100), isFalse);
      expect(MapLauncher.hasValidCoordinates(10, double.infinity), isFalse);
    });

    test('areCoordinatesConsistentWithDestination rejects out-of-region pins', () {
      // Little India -> Singapore center (~5 km)
      expect(
        MapLauncher.areCoordinatesConsistentWithDestination(
          stopLat: 1.3066,
          stopLng: 103.8518,
          destLat: 1.3521,
          destLng: 103.8198,
        ),
        isTrue,
      );
      // Tokyo coordinates mistakenly attached to a Singapore trip (> 5,000 km)
      expect(
        MapLauncher.areCoordinatesConsistentWithDestination(
          stopLat: 35.6762,
          stopLng: 139.6503,
          destLat: 1.3521,
          destLng: 103.8198,
        ),
        isFalse,
      );
    });

    test('buildQualifiedQuery deduplicates overlapping location fields', () {
      final q = MapLauncher.buildQualifiedQuery(
        title: 'Central Market',
        address: 'Jalan Hang Kasturi, Kuala Lumpur',
        city: 'Kuala Lumpur',
        country: 'Malaysia',
      );
      expect(q, 'Central Market, Jalan Hang Kasturi, Kuala Lumpur, Malaysia');
    });

    test('buildNavigationUri prioritizes verified coordinates and supports all travel modes', () {
      final googleWalk = MapLauncher.buildNavigationUri(
        lat: 1.3066,
        lng: 103.8518,
        label: 'Little India, Singapore',
        travelMode: 'walk',
      );
      expect(googleWalk, isNotNull);
      expect(googleWalk!.host, 'www.google.com');
      expect(googleWalk.path, '/maps/dir/');
      expect(googleWalk.queryParameters['api'], '1');
      expect(googleWalk.queryParameters['destination'], '1.306600,103.851800');
      expect(googleWalk.queryParameters['travelmode'], 'walking');

      final googleTransit = MapLauncher.buildNavigationUri(
        lat: 35.7148,
        lng: 139.7967,
        label: 'Senso-ji Temple',
        travelMode: 'transit',
      );
      expect(googleTransit!.queryParameters['travelmode'], 'transit');

      final appleDrive = MapLauncher.buildNavigationUri(
        lat: 35.7148,
        lng: 139.7967,
        label: 'Senso-ji Temple',
        travelMode: 'drive',
        preferAppleMaps: true,
      );
      expect(appleDrive!.host, 'maps.apple.com');
      expect(appleDrive.queryParameters['daddr'], '35.714800,139.796700');
      expect(appleDrive.queryParameters['dirflg'], 'd');
    });

    test('buildNavigationUri falls back to qualified destination query when coordinates are missing', () {
      final uri = MapLauncher.buildNavigationUri(
        lat: 0,
        lng: 0,
        label: 'Central Market, Kuala Lumpur, Malaysia',
        travelMode: 'driving',
      );
      expect(uri, isNotNull);
      expect(uri!.path, '/maps/dir/');
      expect(
        uri.queryParameters['destination'],
        'Central Market, Kuala Lumpur, Malaysia',
      );
      expect(uri.queryParameters['travelmode'], 'driving');

      expect(
        MapLauncher.buildNavigationUri(lat: 0, lng: 0, label: '   '),
        isNull,
      );
    });

    test('openDirections returns clear error when location details are missing', () async {
      var launchCalled = false;
      MapLauncher.debugLaunchOverride = (
        Uri uri, {
        LaunchMode mode = LaunchMode.platformDefault,
        String? webOnlyWindowName,
      }) async {
        launchCalled = true;
        return true;
      };

      final res = await MapLauncher.openDirections(
        lat: 0,
        lng: 0,
        label: '',
      );
      expect(res.success, isFalse);
      expect(launchCalled, isFalse);
      expect(res.errorMessage, contains('Location details are missing'));
    });

    test('openDirections launches verified coordinates and reports launch failures cleanly', () async {
      Uri? launchedUri;
      MapLauncher.debugLaunchOverride = (
        Uri uri, {
        LaunchMode mode = LaunchMode.platformDefault,
        String? webOnlyWindowName,
      }) async {
        launchedUri = uri;
        return true;
      };

      final ok = await MapLauncher.openDirections(
        lat: 1.3066,
        lng: 103.8518,
        label: 'Little India',
        city: 'Singapore',
      );
      expect(ok.success, isTrue);
      expect(ok.usedCoordinates, isTrue);
      expect(launchedUri?.queryParameters['destination'], '1.306600,103.851800');

      MapLauncher.debugLaunchOverride = (
        Uri uri, {
        LaunchMode mode = LaunchMode.platformDefault,
        String? webOnlyWindowName,
      }) async =>
          false;

      final fail = await MapLauncher.openDirections(
        lat: 1.3066,
        lng: 103.8518,
        label: 'Little India',
      );
      expect(fail.success, isFalse);
      expect(fail.errorMessage, isNotEmpty);
    });
  });
}
