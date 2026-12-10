import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:latlong2/latlong.dart';
import '../../../core/network/planora_api_client.dart';

class PlaceSuggestion {
  const PlaceSuggestion({
    required this.placeId,
    required this.title,
    required this.address,
    required this.city,
    required this.country,
    required this.category,
    required this.lat,
    required this.lng,
  });

  final String placeId;
  final String title;
  final String address;
  final String city;
  final String country;
  final String category;
  final double lat;
  final double lng;

  factory PlaceSuggestion.fromMap(Map<String, dynamic> map) {
    return PlaceSuggestion(
      placeId: (map['placeId'] as String?) ?? '',
      title: (map['title'] as String?) ?? 'Place',
      address: (map['address'] as String?) ?? '',
      city: (map['city'] as String?) ?? '',
      country: (map['country'] as String?) ?? '',
      category: (map['category'] as String?) ?? 'Landmark',
      lat: (map['lat'] as num?)?.toDouble() ?? 0,
      lng: (map['lng'] as num?)?.toDouble() ?? 0,
    );
  }
}

class RouteDirections {
  const RouteDirections({
    required this.mode,
    required this.totalDistanceM,
    required this.totalDurationMin,
    required this.polyline,
    required this.provider,
    required this.fallbackUsed,
  });

  final String mode;
  final int totalDistanceM;
  final int totalDurationMin;
  final List<LatLng> polyline;
  final String provider;
  final bool fallbackUsed;

  String get formattedSummary {
    final dist = totalDistanceM >= 1000
        ? '${(totalDistanceM / 1000).toStringAsFixed(1)} km'
        : '$totalDistanceM m';
    final label = switch (mode) {
      'drive' => 'Drive',
      'transit' => 'Transit',
      _ => 'Walk',
    };
    return '$label · $dist · $totalDurationMin min';
  }
}

class RainAlertInfo {
  const RainAlertInfo({
    required this.hasRainRisk,
    required this.peakProbability,
    required this.windowStart,
    required this.windowEnd,
    required this.summary,
    required this.suggestion,
  });

  final bool hasRainRisk;
  final int peakProbability;
  final String windowStart;
  final String windowEnd;
  final String summary;
  final String suggestion;

  factory RainAlertInfo.fromMap(Map<String, dynamic> map) {
    return RainAlertInfo(
      hasRainRisk: (map['hasRainRisk'] as bool?) ?? false,
      peakProbability: (map['peakProbability'] as num?)?.toInt() ?? 0,
      windowStart: (map['windowStart'] as String?) ?? '14:00',
      windowEnd: (map['windowEnd'] as String?) ?? '16:00',
      summary: (map['summary'] as String?) ?? '',
      suggestion: (map['suggestion'] as String?) ?? '',
    );
  }
}

class DayWeatherForecast {
  const DayWeatherForecast({
    required this.date,
    required this.minTempC,
    required this.maxTempC,
    required this.condition,
    required this.rainAlert,
    required this.provider,
    this.cached = false,
  });

  final String date;
  final double minTempC;
  final double maxTempC;
  final String condition;
  final RainAlertInfo rainAlert;
  final String provider;
  final bool cached;

  factory DayWeatherForecast.fromMap(
    Map<String, dynamic> map, {
    String provider = 'open-meteo',
    bool cached = false,
  }) {
    return DayWeatherForecast(
      date: (map['date'] as String?) ?? '',
      minTempC: (map['minTempC'] as num?)?.toDouble() ?? 25,
      maxTempC: (map['maxTempC'] as num?)?.toDouble() ?? 31,
      condition: (map['condition'] as String?) ?? 'Partly Cloudy',
      rainAlert: RainAlertInfo.fromMap(
        (map['rainAlert'] as Map<String, dynamic>?) ?? const {},
      ),
      provider: provider,
      cached: cached,
    );
  }
}

abstract class GeoWeatherRepository {
  Future<List<PlaceSuggestion>> searchPlaces({
    required String query,
    double? lat,
    double? lng,
  });

  Future<RouteDirections> getDirections({
    required List<LatLng> waypoints,
    String mode = 'walk',
  });

  Future<DayWeatherForecast?> getWeatherForecast({
    required double lat,
    required double lng,
    required String dateYmd,
  });
}

/// Computes local Haversine distance & duration fallback when routing API is unreachable.
RouteDirections computeLocalHaversineDirections(
  List<LatLng> waypoints, {
  String mode = 'walk',
}) {
  if (waypoints.length < 2) {
    return RouteDirections(
      mode: mode,
      totalDistanceM: 0,
      totalDurationMin: 0,
      polyline: waypoints,
      provider: 'haversine-fallback',
      fallbackUsed: true,
    );
  }

  final speedMetersPerMin = switch (mode) {
    'drive' => 420.0,
    'transit' => 300.0,
    _ => 78.0,
  };

  int totalDist = 0;
  for (int i = 0; i < waypoints.length - 1; i++) {
    final a = waypoints[i];
    final b = waypoints[i + 1];
    final d = _haversineMeters(a.latitude, a.longitude, b.latitude, b.longitude);
    totalDist += math.max(50, (d * 1.25).round());
  }

  final durationMin = math.max(1, (totalDist / speedMetersPerMin).round());
  return RouteDirections(
    mode: mode,
    totalDistanceM: totalDist,
    totalDurationMin: durationMin,
    polyline: waypoints,
    provider: 'haversine-fallback',
    fallbackUsed: true,
  );
}

int _haversineMeters(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371000.0;
  double toRad(double d) => d * math.pi / 180.0;
  final dLat = toRad(lat2 - lat1);
  final dLng = toRad(lng2 - lng1);
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(toRad(lat1)) *
          math.cos(toRad(lat2)) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  return (2 * r * math.atan2(math.sqrt(a), math.sqrt(1 - a))).round();
}

/// Live repository calling Planora Express BFF (Geoapify + Open-Meteo),
/// with direct Open-Meteo public fallback & Haversine route resilience.
class LiveGeoWeatherRepository implements GeoWeatherRepository {
  LiveGeoWeatherRepository(this._api);

  final PlanoraApiClient _api;
  final Dio _directDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 8),
    ),
  );

  @override
  Future<List<PlaceSuggestion>> searchPlaces({
    required String query,
    double? lat,
    double? lng,
  }) async {
    final trimmed = query.trim();
    if (trimmed.length < 2) return const [];

    try {
      final json = await _api.getJson(
        '/api/v1/places/search',
        queryParameters: {
          'q': trimmed,
          if (lat != null && lat != 0) 'lat': lat,
          if (lng != null && lng != 0) 'lng': lng,
          'limit': 6,
        },
      );
      final data = json['data'] as Map<String, dynamic>?;
      final raw = data?['places'] as List<dynamic>? ?? const [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(PlaceSuggestion.fromMap)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<RouteDirections> getDirections({
    required List<LatLng> waypoints,
    String mode = 'walk',
  }) async {
    if (waypoints.length < 2) {
      return computeLocalHaversineDirections(waypoints, mode: mode);
    }

    try {
      final json = await _api.postJson(
        '/api/v1/routes/directions',
        body: {
          'mode': mode,
          'waypoints': waypoints
              .map((p) => {'lat': p.latitude, 'lng': p.longitude})
              .toList(),
        },
      );
      final data = json['data'] as Map<String, dynamic>?;
      if (data == null) {
        return computeLocalHaversineDirections(waypoints, mode: mode);
      }

      final rawPoly = data['polyline'] as List<dynamic>? ?? const [];
      final polyline = rawPoly
          .whereType<List<dynamic>>()
          .where((pair) => pair.length >= 2)
          .map(
            (pair) => LatLng(
              (pair[0] as num).toDouble(),
              (pair[1] as num).toDouble(),
            ),
          )
          .toList();

      return RouteDirections(
        mode: (data['mode'] as String?) ?? mode,
        totalDistanceM: (data['totalDistanceM'] as num?)?.toInt() ?? 0,
        totalDurationMin: (data['totalDurationMin'] as num?)?.toInt() ?? 1,
        polyline: polyline.length >= 2 ? polyline : waypoints,
        provider: (data['provider'] as String?) ?? 'geoapify',
        fallbackUsed: (data['fallbackUsed'] as bool?) ?? false,
      );
    } catch (_) {
      return computeLocalHaversineDirections(waypoints, mode: mode);
    }
  }

  @override
  Future<DayWeatherForecast?> getWeatherForecast({
    required double lat,
    required double lng,
    required String dateYmd,
  }) async {
    if (lat == 0 && lng == 0) return null;

    // 1. Prefer Express BFF 3-hour cached Open-Meteo endpoint
    try {
      final json = await _api.getJson(
        '/api/v1/weather/forecast',
        queryParameters: {'lat': lat, 'lng': lng, 'date': dateYmd},
      );
      final data = json['data'] as Map<String, dynamic>?;
      final meta = json['meta'] as Map<String, dynamic>?;
      if (data != null) {
        return DayWeatherForecast.fromMap(
          data,
          provider: (meta?['provider'] as String?) ?? 'open-meteo',
          cached: (meta?['cached'] as bool?) ?? false,
        );
      }
    } catch (_) {
      // 2. Graceful direct Open-Meteo public fallback (no API key needed)
      try {
        final res = await _directDio.get<Map<String, dynamic>>(
          'https://api.open-meteo.com/v1/forecast',
          queryParameters: {
            'latitude': lat.toStringAsFixed(4),
            'longitude': lng.toStringAsFixed(4),
            'hourly': 'temperature_2m,precipitation_probability,weather_code',
            'timezone': 'auto',
            'forecast_days': 3,
          },
        );
        final hourly = res.data?['hourly'] as Map<String, dynamic>?;
        final times = (hourly?['time'] as List<dynamic>? ?? const []).cast<String>();
        final temps = (hourly?['temperature_2m'] as List<dynamic>? ?? const []);
        final probs =
            (hourly?['precipitation_probability'] as List<dynamic>? ?? const []);
        if (times.isEmpty) return null;

        final count = math.min(24, times.length);
        double minT = 99;
        double maxT = -99;
        int peakProb = 0;
        String? rainStart;
        String? rainEnd;

        for (int i = 0; i < count; i++) {
          final t = (temps[i] as num?)?.toDouble() ?? 27.0;
          final p = (probs[i] as num?)?.toInt() ?? 0;
          final hhmm = times[i].length >= 16 ? times[i].substring(11, 16) : '12:00';
          if (t < minT) minT = t;
          if (t > maxT) maxT = t;
          if (p > peakProb) peakProb = p;
          if (p >= 45) {
            rainStart ??= hhmm;
            rainEnd = hhmm;
          }
        }

        final hasRain = peakProb >= 45;
        return DayWeatherForecast(
          date: dateYmd,
          minTempC: minT == 99 ? 25 : (minT * 10).round() / 10,
          maxTempC: maxT == -99 ? 31 : (maxT * 10).round() / 10,
          condition: hasRain ? 'Passing Showers' : 'Partly Cloudy',
          rainAlert: RainAlertInfo(
            hasRainRisk: hasRain,
            peakProbability: peakProb,
            windowStart: rainStart ?? '14:00',
            windowEnd: rainEnd ?? '16:00',
            summary: hasRain
                ? '$peakProb% rain likelihood between ${rainStart ?? "14:00"} and ${rainEnd ?? "16:00"}.'
                : 'Low rain risk ($peakProb% peak). Clear window for walking stops.',
            suggestion: hasRain
                ? 'Shift outdoor heritage stops earlier or swap in an indoor museum or cafe.'
                : 'Comfortable conditions for walking routes and outdoor landmarks.',
          ),
          provider: 'open-meteo-direct',
        );
      } catch (_) {
        return null;
      }
    }
    return null;
  }
}

/// 100% offline deterministic Geo & Weather repository for Offline Demo Mode.
class OfflineDemoGeoWeatherRepository implements GeoWeatherRepository {
  static const List<PlaceSuggestion> _demoCatalog = [
    PlaceSuggestion(
      placeId: 'demo-sg-national-gallery',
      title: 'National Gallery Singapore',
      address: "1 St Andrew's Rd, Singapore 178957",
      city: 'Singapore',
      country: 'SG',
      category: 'Heritage',
      lat: 1.2903,
      lng: 103.8515,
    ),
    PlaceSuggestion(
      placeId: 'demo-sg-maxwell',
      title: 'Maxwell Food Centre',
      address: '1 Kadayanallur St, Singapore 069184',
      city: 'Singapore',
      country: 'SG',
      category: 'Dining',
      lat: 1.2803,
      lng: 103.8448,
    ),
    PlaceSuggestion(
      placeId: 'demo-sg-artscience',
      title: 'ArtScience Museum',
      address: '6 Bayfront Ave, Singapore 018974',
      city: 'Singapore',
      country: 'SG',
      category: 'Landmark',
      lat: 1.2863,
      lng: 103.8593,
    ),
    PlaceSuggestion(
      placeId: 'demo-sg-merlion',
      title: 'Merlion Park',
      address: '1 Fullerton Rd, Singapore 049213',
      city: 'Singapore',
      country: 'SG',
      category: 'Landmark',
      lat: 1.2868,
      lng: 103.8545,
    ),
    PlaceSuggestion(
      placeId: 'demo-pg-armenian',
      title: 'Armenian Street Heritage Lane',
      address: 'Lebuh Armenian, George Town, Penang',
      city: 'George Town',
      country: 'MY',
      category: 'Heritage',
      lat: 5.4149,
      lng: 100.3372,
    ),
    PlaceSuggestion(
      placeId: 'demo-pg-khoo-kongsi',
      title: 'Khoo Kongsi Clanhouse',
      address: '18 Cannon Square, George Town, Penang',
      city: 'George Town',
      country: 'MY',
      category: 'Landmark',
      lat: 5.4141,
      lng: 100.3364,
    ),
    PlaceSuggestion(
      placeId: 'demo-jp-kiyomizu',
      title: 'Kiyomizu-dera Temple',
      address: '1-294 Kiyomizu, Higashiyama Ward, Kyoto',
      city: 'Kyoto',
      country: 'JP',
      category: 'Heritage',
      lat: 34.9949,
      lng: 135.7850,
    ),
    PlaceSuggestion(
      placeId: 'demo-my-klang-station',
      title: 'Chong Kok Kopitiam',
      address: '5 Jalan Stesen, Kawasan 1, Klang',
      city: 'Klang',
      country: 'MY',
      category: 'Dining',
      lat: 3.0432,
      lng: 101.4495,
    ),
  ];

  @override
  Future<List<PlaceSuggestion>> searchPlaces({
    required String query,
    double? lat,
    double? lng,
  }) async {
    final lower = query.trim().toLowerCase();
    if (lower.isEmpty) return _demoCatalog.take(4).toList();
    final matches = _demoCatalog.where((p) {
      return p.title.toLowerCase().contains(lower) ||
          p.address.toLowerCase().contains(lower) ||
          p.city.toLowerCase().contains(lower) ||
          p.category.toLowerCase().contains(lower);
    }).toList();
    return matches.isNotEmpty ? matches : _demoCatalog.take(3).toList();
  }

  @override
  Future<RouteDirections> getDirections({
    required List<LatLng> waypoints,
    String mode = 'walk',
  }) async {
    return computeLocalHaversineDirections(waypoints, mode: mode);
  }

  @override
  Future<DayWeatherForecast?> getWeatherForecast({
    required double lat,
    required double lng,
    required String dateYmd,
  }) async {
    final isKyoto = lat > 25;
    if (isKyoto) {
      return DayWeatherForecast(
        date: dateYmd,
        minTempC: 11.5,
        maxTempC: 18.2,
        condition: 'Crisp Autumn Sun',
        rainAlert: const RainAlertInfo(
          hasRainRisk: false,
          peakProbability: 12,
          windowStart: '15:00',
          windowEnd: '17:00',
          summary: 'Low rain risk (12% peak). Crisp autumn skies all afternoon.',
          suggestion: 'Ideal window for temple gardens and riverside walks.',
        ),
        provider: 'offline-demo',
      );
    }

    return DayWeatherForecast(
      date: dateYmd,
      minTempC: 26.0,
      maxTempC: 31.5,
      condition: 'Afternoon Showers',
      rainAlert: const RainAlertInfo(
        hasRainRisk: true,
        peakProbability: 74,
        windowStart: '14:00',
        windowEnd: '16:00',
        summary: '74% rain likelihood between 14:00 and 16:00.',
        suggestion:
            'Keep outdoor heritage stops in the morning and shift afternoon stops to National Gallery or ArtScience Museum.',
      ),
      provider: 'offline-demo',
    );
  }
}
