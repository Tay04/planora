import 'package:dio/dio.dart';
import '../../../core/network/planora_api_client.dart';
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
    this.subtotalMinor,
    this.taxMinor,
    this.dateYmd,
    this.items = const [],
    this.confidence = 'medium',
    this.notes = '',
    this.receiptUrl,
  });

  final String merchant;
  final int amountMinor;
  final int? subtotalMinor;
  final int? taxMinor;
  final String currency;
  final String category;
  final String? dateYmd;
  final List<ReceiptLineItem> items;
  final String confidence;
  final String notes;
  final String? receiptUrl;

  String get formattedMajorInput =>
      amountMinor > 0 ? (amountMinor / 100.0).toStringAsFixed(2) : '';

  factory ReceiptScanResult.fromMap(Map<String, dynamic> map) {
    final rawCurrency = (map['currency'] as String?)?.trim() ?? '';
    final rawCategory = (map['category'] as String?)?.trim() ?? '';
    return ReceiptScanResult(
      merchant: (map['merchant'] as String?)?.trim() ?? '',
      amountMinor: (map['amountMinor'] as num?)?.toInt() ?? 0,
      subtotalMinor: (map['subtotalMinor'] as num?)?.toInt(),
      taxMinor: (map['taxMinor'] as num?)?.toInt(),
      currency: rawCurrency,
      category: rawCategory,
      dateYmd: (map['dateYmd'] as String?)?.trim(),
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

class VisionChatResult {
  const VisionChatResult({
    required this.reply,
    this.detectedLanguage,
    this.isBlurryOrUnreadable = false,
    this.suggestions = const [],
    this.provider = 'gemini-vision',
  });

  final String reply;
  final String? detectedLanguage;
  final bool isBlurryOrUnreadable;
  final List<String> suggestions;
  final String provider;

  factory VisionChatResult.fromMap(
    Map<String, dynamic> map, {
    String provider = 'gemini-vision',
  }) {
    return VisionChatResult(
      reply: (map['reply'] as String?)?.trim() ?? '',
      detectedLanguage: (map['detectedLanguage'] as String?)?.trim(),
      isBlurryOrUnreadable: (map['isBlurryOrUnreadable'] as bool?) ?? false,
      suggestions: List<String>.from(map['suggestions'] ?? const <String>[]),
      provider: provider,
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
    void Function(double progress)? onProgress,
  });

  /// Strict image upload that throws a descriptive [ApiException] on failure
  /// instead of returning `null`, used for Plan Cover Photos.
  Future<String> uploadImageStrict(
    PickedImageData image, {
    String folder = 'covers',
    void Function(double progress)? onProgress,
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

  Future<VisionChatResult> analyzeImageChat(
    PickedImageData image, {
    String? prompt,
    String? conversationContext,
    CancelToken? cancelToken,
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
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 45),
      sendTimeout: const Duration(seconds: 45),
    ),
  );

  static const int _maxUploadBytes = 8 * 1024 * 1024; // 8 MB
  static const Set<String> _allowedMimeTypes = {
    'image/jpeg',
    'image/jpg',
    'image/png',
    'image/webp',
    'image/gif',
    'image/heic',
    'image/heif',
  };

  String _normalizeMimeType(PickedImageData image) {
    final raw = image.mimeType.trim().toLowerCase();
    if (_allowedMimeTypes.contains(raw)) {
      return raw == 'image/jpg' ? 'image/jpeg' : raw;
    }
    final name = image.fileName.toLowerCase();
    if (name.endsWith('.png')) return 'image/png';
    if (name.endsWith('.webp')) return 'image/webp';
    if (name.endsWith('.gif')) return 'image/gif';
    if (name.endsWith('.heic') || name.endsWith('.heif')) return 'image/heic';
    if (name.endsWith('.jpg') || name.endsWith('.jpeg')) return 'image/jpeg';
    return 'image/jpeg';
  }

  @override
  Future<String> uploadImageStrict(
    PickedImageData image, {
    String folder = 'covers',
    void Function(double progress)? onProgress,
  }) async {
    if (image.bytes.isEmpty) {
      throw const ApiException(
        code: 'EMPTY_IMAGE',
        message: 'Selected image is empty. Please choose another photo.',
      );
    }
    if (image.bytes.length > _maxUploadBytes) {
      throw const ApiException(
        code: 'IMAGE_TOO_LARGE',
        message: 'Please select an image smaller than 8 MB.',
      );
    }

    final mimeType = _normalizeMimeType(image);
    final rawMime = image.mimeType.trim().toLowerCase();
    if (rawMime.isNotEmpty && !rawMime.startsWith('image/')) {
      throw const ApiException(
        code: 'INVALID_IMAGE_FORMAT',
        message: 'Unsupported file type. Please choose a JPG, PNG, or WebP image.',
      );
    }

    Map<String, dynamic> signRes;
    try {
      signRes = await _api.postJson(
        '/api/v1/media/sign-upload',
        body: {'folder': folder},
      );
    } on ApiException catch (e) {
      // Backwards-compatible fallback when a deployed BFF only whitelists
      // receipts/menus/avatars prior to redeploying the `covers` folder update.
      if (folder == 'covers' &&
          (e.code == 'INVALID_MEDIA_REQUEST' || e.statusCode == 400)) {
        signRes = await _api.postJson(
          '/api/v1/media/sign-upload',
          body: const {'folder': 'avatars'},
        );
      } else {
        rethrow;
      }
    }

    final data = signRes['data'] as Map<String, dynamic>?;
    final uploadUrl = data?['uploadUrl'] as String?;
    if (data == null || uploadUrl == null || uploadUrl.isEmpty) {
      throw const ApiException(
        code: 'SIGN_UPLOAD_FAILED',
        message: 'Could not prepare secure image upload. Please try again.',
        retryable: true,
      );
    }

    final safeFileName =
        image.fileName.trim().isEmpty ? 'cover.jpg' : image.fileName.trim();
    final form = FormData.fromMap({
      'file': MultipartFile.fromBytes(
        image.bytes,
        filename: safeFileName,
        contentType: DioMediaType.parse(mimeType),
      ),
      'api_key': data['apiKey'],
      'timestamp': data['timestamp'],
      'folder': data['folder'],
      'public_id': data['publicId'],
      'signature': data['signature'],
    });

    try {
      final uploadRes = await _uploadDio.post<Map<String, dynamic>>(
        uploadUrl,
        data: form,
        onSendProgress: (sent, total) {
          if (onProgress != null && total > 0) {
            onProgress((sent / total).clamp(0.0, 1.0));
          }
        },
      );
      final secureUrl = uploadRes.data?['secure_url'] as String?;
      if (secureUrl == null || secureUrl.trim().isEmpty) {
        throw const ApiException(
          code: 'UPLOAD_NO_URL',
          message: 'Upload finished without an image URL. Please try again.',
          retryable: true,
        );
      }
      return secureUrl;
    } on DioException catch (e) {
      String? cloudErr;
      final respData = e.response?.data;
      if (respData is Map<String, dynamic>) {
        final innerErr = respData['error'];
        if (innerErr is Map<String, dynamic>) {
          cloudErr = innerErr['message'] as String?;
        }
      }
      throw ApiException(
        code: 'CLOUDINARY_UPLOAD_FAILED',
        message: cloudErr != null && cloudErr.isNotEmpty
            ? 'Image upload failed: $cloudErr'
            : 'Unable to upload image to cloud storage. Check your connection and retry.',
        retryable: true,
        statusCode: e.response?.statusCode,
      );
    }
  }

  @override
  Future<String?> uploadImageToCloudinary(
    PickedImageData image, {
    String folder = 'receipts',
    void Function(double progress)? onProgress,
  }) async {
    try {
      return await uploadImageStrict(
        image,
        folder: folder,
        onProgress: onProgress,
      );
    } catch (_) {
      // Non-fatal for receipt OCR which still succeeds from base64 payload.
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

  String _inferTargetLanguageFromPrompt(String? prompt) {
    final lower = (prompt ?? '').toLowerCase();
    if (lower.contains('mandarin') ||
        lower.contains('chinese') ||
        lower.contains('中文') ||
        lower.contains('华语')) {
      return 'Simplified Chinese (Mandarin)';
    }
    if (lower.contains('malay') || lower.contains('bahasa')) return 'Malay';
    if (lower.contains('japanese') || lower.contains('日本語')) return 'Japanese';
    if (lower.contains('korean')) return 'Korean';
    if (lower.contains('thai')) return 'Thai';
    if (lower.contains('spanish')) return 'Spanish';
    if (lower.contains('french')) return 'French';
    if (lower.contains('german')) return 'German';
    return 'English';
  }

  @override
  Future<VisionChatResult> analyzeImageChat(
    PickedImageData image, {
    String? prompt,
    String? conversationContext,
    CancelToken? cancelToken,
  }) async {
    final normalizedMime = _normalizeMimeType(image);
    final trimmedPrompt = prompt?.trim();
    try {
      final json = await _api.postJson(
        '/api/v1/ai/vision-chat',
        cancelToken: cancelToken,
        body: {
          'imageBase64': image.base64Data,
          'mimeType': normalizedMime,
          if (trimmedPrompt != null && trimmedPrompt.isNotEmpty)
            'prompt': trimmedPrompt,
          if (conversationContext != null &&
              conversationContext.trim().isNotEmpty)
            'conversationContext': conversationContext.trim(),
        },
      );
      final data = json['data'] as Map<String, dynamic>? ?? const {};
      final meta = json['meta'] as Map<String, dynamic>? ?? const {};
      return VisionChatResult.fromMap(
        data,
        provider: (meta['provider'] as String?) ?? 'gemini-vision',
      );
    } on ApiException catch (e) {
      // Backwards-compatible fallback when a deployed Render backend has not yet
      // rolled out `/api/v1/ai/vision-chat` (returns 404 NOT_FOUND): fall back
      // cleanly to `/api/v1/ai/translate-photo` carrying the user's instruction
      // and requested language so image analysis/translation still succeeds.
      if (e.statusCode == 404 || e.code == 'NOT_FOUND') {
        final targetLanguage = _inferTargetLanguageFromPrompt(trimmedPrompt);
        final fallbackJson = await _api.postJson(
          '/api/v1/ai/translate-photo',
          cancelToken: cancelToken,
          body: {
            'imageBase64': image.base64Data,
            'mimeType': normalizedMime,
            'targetLanguage': targetLanguage,
            if (trimmedPrompt != null && trimmedPrompt.isNotEmpty)
              'contextHint': trimmedPrompt,
          },
        );
        final data = fallbackJson['data'] as Map<String, dynamic>? ?? const {};
        final meta = fallbackJson['meta'] as Map<String, dynamic>? ?? const {};
        final translated = PhotoTranslationResult.fromMap(data);
        final buf = StringBuffer();
        if (translated.summary.trim().isNotEmpty) {
          buf.writeln(translated.summary.trim());
        }
        if (translated.items.isNotEmpty) {
          if (buf.isNotEmpty) buf.writeln();
          for (final item in translated.items) {
            final line = item.original.trim().isNotEmpty &&
                    item.original.trim() != item.english.trim()
                ? '• ${item.original.trim()} → ${item.english.trim()}'
                : '• ${item.english.trim()}';
            final priceSuffix =
                (item.estimatedPrice != null && item.estimatedPrice!.trim().isNotEmpty)
                    ? ' (${item.estimatedPrice!.trim()})'
                    : '';
            final noteSuffix = item.note.trim().isNotEmpty ? ' — ${item.note.trim()}' : '';
            buf.writeln('$line$priceSuffix$noteSuffix');
          }
        }
        if (translated.culturalTip.trim().isNotEmpty) {
          if (buf.isNotEmpty) buf.writeln();
          buf.write(translated.culturalTip.trim());
        }
        final replyText = buf.toString().trim();
        return VisionChatResult(
          reply: replyText.isNotEmpty
              ? replyText
              : 'I analyzed the image, but no readable text could be extracted.',
          detectedLanguage: translated.sourceLanguage,
          provider: (meta['provider'] as String?) ?? 'gemini-vision',
        );
      }
      rethrow;
    }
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
