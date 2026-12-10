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

  factory TravelTaste.empty() => const TravelTaste(
        companions: ['Solo & Friends'],
        interests: ['Local Food', 'Heritage'],
        surprises: ['Hidden Gems'],
        avoidances: ['Early 6 AM Starts'],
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

    return UserProfile(
      uid: uid,
      email: (map['email'] as String?) ?? '',
      displayName: (map['displayName'] as String?) ?? 'Traveler',
      handle: (map['handle'] as String?) ?? '@traveler',
      homeCity: (map['homeCity'] as String?) ?? 'Kuala Lumpur, MY',
      defaultCurrency: (map['defaultCurrency'] as String?) ?? 'SGD',
      travelTaste: TravelTaste.fromMap(
        map['travelTaste'] as Map<String, dynamic>?,
      ),
      stats: TravelStats.fromMap(map['stats'] as Map<String, dynamic>?),
      updatedAt: updatedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'email': email,
        'displayName': displayName,
        'handle': handle,
        'homeCity': homeCity,
        'defaultCurrency': defaultCurrency,
        'travelTaste': travelTaste.toMap(),
        'stats': stats.toMap(),
        'updatedAt': Timestamp.fromDate(updatedAt),
      };
}
