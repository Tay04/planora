import 'dart:math' as math;
import 'package:dio/dio.dart';
import '../../../core/network/planora_api_client.dart';
import '../../../core/utils/map_launcher.dart';
import '../../../core/utils/planora_image_picker.dart';
import '../../plan_hub/domain/trip_models.dart';

class ReceiptLineItem {
  const ReceiptLineItem({required this.name, this.amount});
  final String name;
  final double? amount;

  factory ReceiptLineItem.fromMap(Map<String, dynamic> map) {
    return ReceiptLineItem(
      name: (map['name'] as String?) ?? 'Item',
      amount: (map['amount'] as num?)?.toDouble(),
    );
  }
}

class ReceiptScanResult {
  const ReceiptScanResult({
    required this.merchant,
    required this.amountMinor,
    required this.currency,
    required this.category,
    this.dateYmd,
    this.items = const [],
    this.confidence = 'medium',
    this.notes = '',
    this.receiptUrl,
  });

  final String merchant;
  final int amountMinor;
  final String currency;
  final String category;
  final String? dateYmd;
  final List<ReceiptLineItem> items;
  final String confidence;
  final String notes;
  final String? receiptUrl;

  String get formattedMajorInput => (amountMinor / 100.0).toStringAsFixed(2);

  factory ReceiptScanResult.fromMap(Map<String, dynamic> map) {
    return ReceiptScanResult(
      merchant: (map['merchant'] as String?) ?? 'Receipt Expense',
      amountMinor: (map['amountMinor'] as num?)?.toInt() ?? 0,
      currency: (map['currency'] as String?) ?? 'USD',
      category: (map['category'] as String?) ?? 'Other',
      dateYmd: map['dateYmd'] as String?,
      items: (map['items'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ReceiptLineItem.fromMap)
          .toList(),
      confidence: (map['confidence'] as String?) ?? 'medium',
      notes: (map['notes'] as String?) ?? '',
      receiptUrl: map['receiptUrl'] as String?,
    );
  }
}

class TranslatedPhotoItem {
  const TranslatedPhotoItem({
    required this.original,
    required this.english,
    this.note = '',
    this.estimatedPrice,
  });

  final String original;
  final String english;
  final String note;
  final String? estimatedPrice;

  factory TranslatedPhotoItem.fromMap(Map<String, dynamic> map) {
    return TranslatedPhotoItem(
      original: (map['original'] as String?) ?? '',
      english: (map['english'] as String?) ?? '',
      note: (map['note'] as String?) ?? '',
      estimatedPrice: map['estimatedPrice'] as String?,
    );
  }
}

class PhotoTranslationResult {
  const PhotoTranslationResult({
    required this.sourceLanguage,
    required this.summary,
    required this.items,
    this.culturalTip = '',
  });

  final String sourceLanguage;
  final String summary;
  final List<TranslatedPhotoItem> items;
  final String culturalTip;

  factory PhotoTranslationResult.fromMap(Map<String, dynamic> map) {
    return PhotoTranslationResult(
      sourceLanguage: (map['sourceLanguage'] as String?) ?? 'Foreign Language',
      summary: (map['summary'] as String?) ?? '',
      items: (map['items'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(TranslatedPhotoItem.fromMap)
          .toList(),
      culturalTip: (map['culturalTip'] as String?) ?? '',
    );
  }
}

class ParsedLinkPlace {
  const ParsedLinkPlace({
    required this.title,
    required this.category,
    required this.dayIndex,
    required this.startTime,
    required this.endTime,
    required this.note,
    required this.address,
    required this.lat,
    required this.lng,
    this.verifiedCoordinates = false,
  });

  final String title;
  final String category;
  final int dayIndex;
  final String startTime;
  final String endTime;
  final String note;
  final String address;
  final double lat;
  final double lng;
  final bool verifiedCoordinates;

  factory ParsedLinkPlace.fromMap(Map<String, dynamic> map) {
    return ParsedLinkPlace(
      title: (map['title'] as String?) ?? 'Place',
      category: (map['category'] as String?) ?? 'Landmark',
      dayIndex: (map['dayIndex'] as num?)?.toInt() ?? 1,
      startTime: (map['startTime'] as String?) ?? '10:00',
      endTime: (map['endTime'] as String?) ?? '11:30',
      note: (map['note'] as String?) ?? '',
      address: (map['address'] as String?) ?? '',
      lat: (map['lat'] as num?)?.toDouble() ?? 0,
      lng: (map['lng'] as num?)?.toDouble() ?? 0,
      verifiedCoordinates: (map['verifiedCoordinates'] as bool?) ?? false,
    );
  }
}

class ParseLinkResult {
  const ParseLinkResult({
    required this.sourceTitle,
    required this.summary,
    required this.detectedCity,
    required this.places,
    this.fetchedFromUrl = false,
  });

  final String sourceTitle;
  final String summary;
  final String detectedCity;
  final List<ParsedLinkPlace> places;
  final bool fetchedFromUrl;

  factory ParseLinkResult.fromMap(Map<String, dynamic> map) {
    return ParseLinkResult(
      sourceTitle: (map['sourceTitle'] as String?) ?? 'Parsed Travel Guide',
      summary: (map['summary'] as String?) ?? '',
      detectedCity: (map['detectedCity'] as String?) ?? '',
      fetchedFromUrl: (map['fetchedFromUrl'] as bool?) ?? false,
      places: (map['places'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ParsedLinkPlace.fromMap)
          .toList(),
    );
  }
}

class RouteJudgeIssue {
  const RouteJudgeIssue({
    required this.dayIndex,
    required this.severity,
    required this.title,
    required this.detail,
    required this.fixSuggestion,
  });

  final int dayIndex;
  final String severity; // 'high' | 'medium' | 'low'
  final String title;
  final String detail;
  final String fixSuggestion;

  factory RouteJudgeIssue.fromMap(Map<String, dynamic> map) {
    return RouteJudgeIssue(
      dayIndex: (map['dayIndex'] as num?)?.toInt() ?? 1,
      severity: (map['severity'] as String?) ?? 'medium',
      title: (map['title'] as String?) ?? 'Pacing Issue',
      detail: (map['detail'] as String?) ?? '',
      fixSuggestion: (map['fixSuggestion'] as String?) ?? '',
    );
  }
}

class RouteJudgeResult {
  const RouteJudgeResult({
    required this.score,
    required this.verdict,
    required this.summary,
    required this.totalStops,
    required this.busiestDay,
    required this.avgStopsPerDay,
    required this.estimatedTotalKm,
    required this.strengths,
    required this.issues,
    this.weatherWarning,
  });

  final int score;
  final String verdict;
  final String summary;
  final int totalStops;
  final int busiestDay;
  final double avgStopsPerDay;
  final double estimatedTotalKm;
  final List<String> strengths;
  final List<RouteJudgeIssue> issues;
  final String? weatherWarning;

  factory RouteJudgeResult.fromMap(Map<String, dynamic> map) {
    final metrics = map['metrics'] as Map<String, dynamic>? ?? const {};
    return RouteJudgeResult(
      score: (map['score'] as num?)?.toInt() ?? 75,
      verdict: (map['verdict'] as String?) ?? 'Good Route',
      summary: (map['summary'] as String?) ?? '',
      totalStops: (metrics['totalStops'] as num?)?.toInt() ?? 0,
      busiestDay: (metrics['busiestDay'] as num?)?.toInt() ?? 1,
      avgStopsPerDay: (metrics['avgStopsPerDay'] as num?)?.toDouble() ?? 0,
      estimatedTotalKm: (metrics['estimatedTotalKm'] as num?)?.toDouble() ?? 0,
      strengths: List<String>.from(map['strengths'] ?? const <String>[]),
      issues: (map['issues'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(RouteJudgeIssue.fromMap)
          .toList(),
      weatherWarning: map['weatherWarning'] as String?,
    );
  }
}

abstract class Phase4ToolsRepository {
  Future<String?> uploadImageToCloudinary(
    PickedImageData image, {
    String folder = 'receipts',
  });

  Future<ReceiptScanResult> scanReceipt(
    PickedImageData image, {
    required String defaultCurrency,
    String? receiptUrl,
  });

  Future<PhotoTranslationResult> translatePhoto(
    PickedImageData image, {
    String targetLanguage = 'English',
    String? contextHint,
  });

  Future<ParseLinkResult> parseLink({
    String? url,
    String? rawText,
    String? destinationCity,
    String? destinationCountry,
    double? destinationLat,
    double? destinationLng,
    int maxDays = 5,
  });

  Future<RouteJudgeResult> judgeRoute({
    required Trip trip,
    required List<TripStop> stops,
  });
}

/// Live Phase 4 repository connecting to Express BFF + Cloudinary signed direct upload.
class LivePhase4ToolsRepository implements Phase4ToolsRepository {
  LivePhase4ToolsRepository(this._api);

  final PlanoraApiClient _api;
  final Dio _uploadDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 25),
    ),
  );

  @override
  Future<String?> uploadImageToCloudinary(
    PickedImageData image, {
    String folder = 'receipts',
  }) async {
    try {
      final signRes = await _api.postJson(
        '/api/v1/media/sign-upload',
        body: {'folder': folder},
      );
      final data = signRes['data'] as Map<String, dynamic>?;
      if (data == null) return null;

      final uploadUrl = data['uploadUrl'] as String?;
      if (uploadUrl == null || uploadUrl.isEmpty) return null;

      final form = FormData.fromMap({
        'file': MultipartFile.fromBytes(
          image.bytes,
          filename: image.fileName,
        ),
        'api_key': data['apiKey'],
        'timestamp': data['timestamp'],
        'folder': data['folder'],
        'public_id': data['publicId'],
        'signature': data['signature'],
      });

      final uploadRes = await _uploadDio.post<Map<String, dynamic>>(
        uploadUrl,
        data: form,
      );
      return uploadRes.data?['secure_url'] as String?;
    } catch (_) {
      // Non-fatal: Receipt OCR still succeeds directly from base64 image payload.
      return null;
    }
  }

  @override
  Future<ReceiptScanResult> scanReceipt(
    PickedImageData image, {
    required String defaultCurrency,
    String? receiptUrl,
  }) async {
    final json = await _api.postJson(
      '/api/v1/ai/scan-receipt',
      body: {
        'imageBase64': image.base64Data,
        'mimeType': image.mimeType,
        'defaultCurrency': defaultCurrency,
        if (receiptUrl != null && receiptUrl.isNotEmpty) 'receiptUrl': receiptUrl,
      },
    );
    final data = json['data'] as Map<String, dynamic>? ?? const {};
    return ReceiptScanResult.fromMap(data);
  }

  @override
  Future<PhotoTranslationResult> translatePhoto(
    PickedImageData image, {
    String targetLanguage = 'English',
    String? contextHint,
  }) async {
    final json = await _api.postJson(
      '/api/v1/ai/translate-photo',
      body: {
        'imageBase64': image.base64Data,
        'mimeType': image.mimeType,
        'targetLanguage': targetLanguage,
        if (contextHint != null && contextHint.isNotEmpty)
          'contextHint': contextHint,
      },
    );
    final data = json['data'] as Map<String, dynamic>? ?? const {};
    return PhotoTranslationResult.fromMap(data);
  }

  @override
  Future<ParseLinkResult> parseLink({
    String? url,
    String? rawText,
    String? destinationCity,
    String? destinationCountry,
    double? destinationLat,
    double? destinationLng,
    int maxDays = 5,
  }) async {
    final json = await _api.postJson(
      '/api/v1/ai/parse-link',
      body: {
        if (url != null && url.trim().isNotEmpty) 'url': url.trim(),
        if (rawText != null && rawText.trim().isNotEmpty) 'rawText': rawText.trim(),
        if (destinationCity != null && destinationCity.isNotEmpty)
          'destinationCity': destinationCity,
        if (destinationCountry != null && destinationCountry.isNotEmpty)
          'destinationCountry': destinationCountry,
        if (destinationLat != null && destinationLat != 0)
          'destinationLat': destinationLat,
        if (destinationLng != null && destinationLng != 0)
          'destinationLng': destinationLng,
        'maxDays': maxDays,
      },
    );
    final data = json['data'] as Map<String, dynamic>? ?? const {};
    return ParseLinkResult.fromMap(data);
  }

  @override
  Future<RouteJudgeResult> judgeRoute({
    required Trip trip,
    required List<TripStop> stops,
  }) async {
    final json = await _api.postJson(
      '/api/v1/ai/judge-route',
      body: {
        'tripTitle': trip.title,
        'destination': trip.destination.country.isNotEmpty
            ? '${trip.destination.city}, ${trip.destination.country}'
            : trip.destination.city,
        if (trip.destination.lat != 0) 'destinationLat': trip.destination.lat,
        if (trip.destination.lng != 0) 'destinationLng': trip.destination.lng,
        'travelDateMode': trip.travelDateMode.apiValue,
        if (trip.startDate != null)
          'startDate': trip.startDate!.toIso8601String().substring(0, 10),
        if (trip.endDate != null)
          'endDate': trip.endDate!.toIso8601String().substring(0, 10),
        'totalDays': trip.totalDays,
        'stops': stops
            .map(
              (s) => {
                'dayIndex': s.dayIndex,
                'title': s.title,
                'category': s.category,
                'startTime': s.startTime,
                'endTime': s.endTime,
                'lat': s.lat,
                'lng': s.lng,
                'note': s.note,
              },
            )
            .toList(),
      },
    );
    final data = json['data'] as Map<String, dynamic>? ?? const {};
    return RouteJudgeResult.fromMap(data);
  }
}

/// Interactive Offline Demo Mode repository for zero-network Capstone defense demos.
class OfflineDemoPhase4ToolsRepository implements Phase4ToolsRepository {
  @override
  Future<String?> uploadImageToCloudinary(
    PickedImageData image, {
    String folder = 'receipts',
  }) async {
    return null;
  }

  @override
  Future<ReceiptScanResult> scanReceipt(
    PickedImageData image, {
    required String defaultCurrency,
    String? receiptUrl,
  }) async {
    final amountMinor = switch (defaultCurrency.toUpperCase()) {
      'JPY' => 248000,
      'MYR' => 6850,
      'SGD' => 4250,
      _ => 3400,
    };
    return ReceiptScanResult(
      merchant: 'Tiong Bahru Bakery & Kopi',
      amountMinor: amountMinor,
      currency: defaultCurrency.toUpperCase(),
      category: 'Food',
      dateYmd: DateTime.now().toIso8601String().substring(0, 10),
      items: [
        ReceiptLineItem(name: 'Signature Kouign-Amann x2', amount: amountMinor * 0.45 / 100),
        ReceiptLineItem(name: 'Iced Flat White x2', amount: amountMinor * 0.55 / 100),
      ],
      confidence: 'high',
      notes: 'Offline Demo OCR preview — review and adjust before saving.',
      receiptUrl: receiptUrl,
    );
  }

  @override
  Future<PhotoTranslationResult> translatePhoto(
    PickedImageData image, {
    String targetLanguage = 'English',
    String? contextHint,
  }) async {
    return const PhotoTranslationResult(
      sourceLanguage: 'Japanese',
      summary:
          'Evening izakaya & noodle menu featuring charcoal-grilled skewers, broth ramen, and Uji matcha desserts.',
      items: [
        TranslatedPhotoItem(
          original: '鶏もも塩焼き (Tori Momo Shioyaki)',
          english: 'Charcoal-Grilled Chicken Thigh with Sea Salt',
          note: 'Savory, lightly salted; no pork or shellfish.',
          estimatedPrice: '¥680',
        ),
        TranslatedPhotoItem(
          original: '味玉醤油ラーメン (Ajitama Shoyu Ramen)',
          english: 'Soy-Broth Ramen with Marinated Soft-Boiled Egg',
          note: 'Contains soy and wheat noodles.',
          estimatedPrice: '¥1,150',
        ),
        TranslatedPhotoItem(
          original: '抹茶わらび餅 (Matcha Warabimochi)',
          english: 'Chilled Uji Matcha Mochi with Roasted Soy Flour',
          note: 'Light traditional Kyoto dessert; vegetarian-friendly.',
          estimatedPrice: '¥550',
        ),
      ],
      culturalTip:
          'Many neighborhood izakayas include a small table appetizer (otoshi) for ¥300–¥500 per guest.',
    );
  }

  @override
  Future<ParseLinkResult> parseLink({
    String? url,
    String? rawText,
    String? destinationCity,
    String? destinationCountry,
    double? destinationLat,
    double? destinationLng,
    int maxDays = 5,
  }) async {
    final city = (destinationCity != null && destinationCity.isNotEmpty)
        ? destinationCity
        : 'Singapore';
    final baseLat = (destinationLat != null && destinationLat != 0)
        ? destinationLat
        : 1.3048;
    final baseLng = (destinationLng != null && destinationLng != 0)
        ? destinationLng
        : 103.8318;

    return ParseLinkResult(
      sourceTitle: 'Parsed $city Travel Highlights',
      summary:
          'Extracted 3 high-value stops from your ${url != null && url.isNotEmpty ? 'link' : 'itinerary notes'} with verified coordinates.',
      detectedCity: city,
      fetchedFromUrl: url != null && url.isNotEmpty,
      places: [
        ParsedLinkPlace(
          title: '$city Heritage Food Hall',
          category: 'Dining',
          dayIndex: 1,
          startTime: '11:30',
          endTime: '13:00',
          note: 'Must-try local hawker classics highlighted in your guide.',
          address: 'Central District, $city',
          lat: baseLat + 0.004,
          lng: baseLng + 0.003,
          verifiedCoordinates: true,
        ),
        ParsedLinkPlace(
          title: '$city Old Quarter Art Walk',
          category: 'Heritage',
          dayIndex: 1,
          startTime: '14:00',
          endTime: '16:00',
          note: 'Walkable historic alleys, murals, and independent craft shops.',
          address: 'Heritage Quarter, $city',
          lat: baseLat + 0.008,
          lng: baseLng + 0.006,
          verifiedCoordinates: true,
        ),
        ParsedLinkPlace(
          title: '$city Waterfront Sunset Deck',
          category: 'Nature',
          dayIndex: math.min(2, maxDays),
          startTime: '17:45',
          endTime: '19:15',
          note: 'Golden-hour skyline overlook with breezy evening atmosphere.',
          address: 'Waterfront Promenade, $city',
          lat: baseLat - 0.005,
          lng: baseLng + 0.011,
          verifiedCoordinates: true,
        ),
      ],
    );
  }

  @override
  Future<RouteJudgeResult> judgeRoute({
    required Trip trip,
    required List<TripStop> stops,
  }) async {
    final scheduled = stops.where((s) => s.dayIndex >= 1).toList();
    if (scheduled.isEmpty) {
      return RouteJudgeResult(
        score: 35,
        verdict: 'Needs More Stops',
        summary:
            'Your ${trip.totalDays}-day ${trip.destination.city} trip currently has no scheduled stops yet. Add landmarks or use Ask AI to draft a balanced plan.',
        totalStops: 0,
        busiestDay: 1,
        avgStopsPerDay: 0,
        estimatedTotalKm: 0,
        strengths: const ['Clean canvas ready for personalized neighborhood clustering.'],
        issues: const [
          RouteJudgeIssue(
            dayIndex: 1,
            severity: 'high',
            title: 'Day 1 has no stops',
            detail: 'No morning, lunch, or afternoon anchor stops are scheduled yet.',
            fixSuggestion: 'Tap Ask AI or Parse Link to populate Day 1 quickly.',
          ),
        ],
      );
    }

    final byDay = <int, List<TripStop>>{};
    for (final s in scheduled) {
      byDay.putIfAbsent(s.dayIndex, () => []).add(s);
    }

    int busiestDay = 1;
    int busiestCount = 0;
    double totalKm = 0;
    for (int d = 1; d <= trip.totalDays; d++) {
      final list = byDay[d] ?? const [];
      if (list.length > busiestCount) {
        busiestCount = list.length;
        busiestDay = d;
      }
      final pinned = list
          .where((s) => MapLauncher.hasValidCoordinates(s.lat, s.lng))
          .toList();
      for (int i = 0; i < pinned.length - 1; i++) {
        totalKm += MapLauncher.distanceKm(
          pinned[i].lat,
          pinned[i].lng,
          pinned[i + 1].lat,
          pinned[i + 1].lng,
        );
      }
    }

    final avg = double.parse((scheduled.length / trip.totalDays).toStringAsFixed(1));
    final estKm = double.parse(totalKm.toStringAsFixed(1));
    final overloaded = busiestCount >= 6;

    return RouteJudgeResult(
      score: overloaded ? 74 : 88,
      verdict: overloaded ? 'Slightly Packed' : 'Well-Balanced Route',
      summary:
          'Your ${trip.totalDays}-day ${trip.destination.city} plan averages $avg stops/day across ~$estKm km with practical neighborhood sequencing.',
      totalStops: scheduled.length,
      busiestDay: busiestDay,
      avgStopsPerDay: avg,
      estimatedTotalKm: estKm,
      strengths: [
        'Stops in ${trip.destination.city} are grouped logically to minimize transit backtracking.',
        'Morning start times allow relaxed pacing without exhausting 6 AM departures.',
      ],
      issues: [
        if (overloaded)
          RouteJudgeIssue(
            dayIndex: busiestDay,
            severity: 'medium',
            title: 'Day $busiestDay has $busiestCount stops',
            detail: 'Packing 6+ stops leaves minimal buffer for queues or unhurried meals.',
            fixSuggestion: 'Shift 1–2 lower-priority stops from Day $busiestDay to a lighter day.',
          )
        else
          RouteJudgeIssue(
            dayIndex: busiestDay,
            severity: 'low',
            title: 'Consider a mid-afternoon cafe buffer',
            detail: 'Day $busiestDay transitions smoothly, but a 45-minute rest break helps sustain evening energy.',
            fixSuggestion: 'Add a nearby specialty cafe or shady park stop around 15:00.',
          ),
      ],
    );
  }
}
