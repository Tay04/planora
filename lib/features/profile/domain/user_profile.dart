import 'package:cloud_firestore/cloud_firestore.dart';

/// Authenticated user's travel preferences injected into Phase 2+ AI prompts.
class TravelTaste {
  const TravelTaste({
    required this.companions,
    required this.interests,
    required this.surprises,
    required this.avoidances,
    required this.specialNeeds,
  });

  final List<String> companions;
  final List<String> interests;
  final List<String> surprises;
  final List<String> avoidances;
  final List<String> specialNeeds;

  bool get isEmpty =>
      companions.isEmpty &&
      interests.isEmpty &&
      surprises.isEmpty &&
      avoidances.isEmpty &&
      specialNeeds.isEmpty;

  bool get hasAny => !isEmpty;

  /// Brand-new users start with completely empty travel preferences (no pre-selected defaults).
  factory TravelTaste.empty() => const TravelTaste(
        companions: [],
        interests: [],
        surprises: [],
        avoidances: [],
        specialNeeds: [],
      );

  factory TravelTaste.fromMap(Map<String, dynamic>? map) {
    if (map == null) return TravelTaste.empty();
    return TravelTaste(
      companions: List<String>.from(map['companions'] ?? const <String>[]),
      interests: List<String>.from(map['interests'] ?? const <String>[]),
      surprises: List<String>.from(map['surprises'] ?? const <String>[]),
      avoidances: List<String>.from(map['avoidances'] ?? const <String>[]),
      specialNeeds: List<String>.from(map['specialNeeds'] ?? const <String>[]),
    );
  }

  Map<String, dynamic> toMap() => {
        'companions': companions,
        'interests': interests,
        'surprises': surprises,
        'avoidances': avoidances,
        'specialNeeds': specialNeeds,
      };
}

class TravelStats {
  const TravelStats({
    required this.countries,
    required this.cities,
    required this.stories,
  });

  final int countries;
  final int cities;
  final int stories;

  factory TravelStats.zero() => const TravelStats(
        countries: 0,
        cities: 0,
        stories: 0,
      );

  factory TravelStats.fromMap(Map<String, dynamic>? map) {
    if (map == null) return TravelStats.zero();
    return TravelStats(
      countries: (map['countries'] as num?)?.toInt() ?? 0,
      cities: (map['cities'] as num?)?.toInt() ?? 0,
      stories: (map['stories'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toMap() => {
        'countries': countries,
        'cities': cities,
        'stories': stories,
      };
}

/// Maps 1-to-1 to Firestore `users/{uid}` document.
class UserProfile {
  const UserProfile({
    required this.uid,
    required this.email,
    required this.displayName,
    required this.handle,
    required this.homeCity,
    this.photoUrl,
    this.gender,
    required this.defaultCurrency,
    required this.travelTaste,
    required this.stats,
    required this.updatedAt,
  });

  final String uid;
  final String email;
  final String displayName;
  final String handle;
  final String homeCity;
  final String? photoUrl;
  final String? gender; // 'male' | 'female' | null
  final String defaultCurrency;
  final TravelTaste travelTaste;
  final TravelStats stats;
  final DateTime updatedAt;

  String get initials {
    final parts = displayName.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return 'PL';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  UserProfile copyWith({
    String? displayName,
    String? handle,
    String? homeCity,
    String? photoUrl,
    bool clearPhotoUrl = false,
    String? gender,
    bool clearGender = false,
    String? defaultCurrency,
    TravelTaste? travelTaste,
    TravelStats? stats,
    DateTime? updatedAt,
  }) {
    return UserProfile(
      uid: uid,
      email: email,
      displayName: displayName ?? this.displayName,
      handle: handle ?? this.handle,
      homeCity: homeCity ?? this.homeCity,
      photoUrl: clearPhotoUrl ? null : (photoUrl ?? this.photoUrl),
      gender: clearGender ? null : (gender ?? this.gender),
      defaultCurrency: defaultCurrency ?? this.defaultCurrency,
      travelTaste: travelTaste ?? this.travelTaste,
      stats: stats ?? this.stats,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory UserProfile.fromMap(String uid, Map<String, dynamic> map) {
    final rawUpdated = map['updatedAt'];
    final updatedAt = rawUpdated is Timestamp
        ? rawUpdated.toDate()
        : (rawUpdated is String
            ? DateTime.tryParse(rawUpdated) ?? DateTime.now()
            : DateTime.now());
    final rawGender = (map['gender'] as String?)?.trim().toLowerCase();
    final parsedGender =
        (rawGender == 'male' || rawGender == 'female') ? rawGender : null;
    final rawPhoto = (map['photoUrl'] as String?)?.trim();
    final parsedPhoto =
        (rawPhoto != null && rawPhoto.isNotEmpty) ? rawPhoto : null;

    return UserProfile(
      uid: uid,
      email: (map['email'] as String?) ?? '',
      displayName: (map['displayName'] as String?) ?? 'Traveler',
      handle: (map['handle'] as String?) ?? '@traveler',
      homeCity: (map['homeCity'] as String?) ?? '',
      photoUrl: parsedPhoto,
      gender: parsedGender,
      defaultCurrency: (map['defaultCurrency'] as String?) ?? 'SGD',
      travelTaste: TravelTaste.fromMap(
        map['travelTaste'] as Map<String, dynamic>?,
      ),
      stats: TravelStats.fromMap(map['stats'] as Map<String, dynamic>?),
      updatedAt: updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    String clamp(String raw, int maxLen, {String fallback = ''}) {
      final t = raw.trim();
      if (t.isEmpty) return fallback;
      return t.length <= maxLen ? t : t.substring(0, maxLen).trim();
    }

    final safePhoto = photoUrl?.trim();
    final validPhoto = (safePhoto != null &&
            safePhoto.isNotEmpty &&
            safePhoto.length <= 1500)
        ? safePhoto
        : null;
    final rawGender = gender?.trim().toLowerCase();
    final validGender =
        (rawGender == 'male' || rawGender == 'female') ? rawGender : null;

    return {
      'email': email,
      'displayName': clamp(displayName, 60, fallback: 'Traveler'),
      'handle': clamp(handle, 40, fallback: '@traveler'),
      'homeCity': clamp(homeCity, 80),
      'photoUrl': validPhoto,
      'gender': validGender,
      'defaultCurrency': clamp(defaultCurrency.toUpperCase(), 4, fallback: 'SGD'),
      'travelTaste': travelTaste.toMap(),
      'stats': stats.toMap(),
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }
}
