import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:latlong2/latlong.dart';
import 'package:planora/app/app_providers.dart';
import 'package:planora/core/utils/planora_image_picker.dart';
import 'package:planora/features/ask_ai/data/ask_ai_repository.dart';
import 'package:planora/features/ask_ai/data/phase4_tools_repository.dart';
import 'package:planora/features/auth/data/auth_repository.dart';
import 'package:planora/features/expense_tracker/data/expense_repository.dart';
import 'package:planora/features/expense_tracker/data/fx_invite_repository.dart';
import 'package:planora/features/expense_tracker/domain/expense_models.dart';
import 'package:planora/features/itinerary/data/geo_weather_repository.dart';
import 'package:planora/features/plan_hub/data/trip_repository.dart';
import 'package:planora/features/plan_hub/domain/trip_models.dart';
import 'package:planora/features/profile/data/profile_repository.dart';
import 'package:planora/features/profile/domain/user_profile.dart';

const String kTestUid = 'test-user-uid-1';
const String kTestPartnerUid = 'test-user-uid-2';

const AppUser kTestUser = AppUser(
  uid: kTestUid,
  email: 'maya.lin@planora.test',
  displayName: 'Maya Lin',
);

/// Test-only in-memory auth repository (never compiled into production lib/).
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({
    bool signedIn = true,
    this.requireEmailVerificationOnRegister = false,
  }) : _current = signedIn ? kTestUser : null;

  final bool requireEmailVerificationOnRegister;
  final Map<String, bool> _verifiedByEmail = {};
  int resendCount = 0;
  AuthFailure? nextSignInFailure;
  AuthFailure? nextRegisterFailure;
  AuthFailure? nextResendFailure;
  AppUser? _current;
  final _controller = StreamController<AppUser?>.broadcast();

  void emitUser(AppUser? user) {
    _current = user;
    _controller.add(user);
  }

  void markEmailVerified(String email, [bool verified = true]) {
    _verifiedByEmail[email.trim().toLowerCase()] = verified;
  }

  @override
  Stream<AppUser?> authStateChanges() async* {
    yield _current;
    yield* _controller.stream;
  }

  @override
  AppUser? get currentUser => _current;

  @override
  Future<AppUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final injected = nextSignInFailure;
    if (injected != null) {
      nextSignInFailure = null;
      throw injected;
    }
    final normalized = email.trim().toLowerCase();
    if (_verifiedByEmail.containsKey(normalized) &&
        _verifiedByEmail[normalized] == false) {
      throw const AuthFailure(
        'Please verify your email before signing in.',
        code: 'email-not-verified',
        requiresEmailVerification: true,
      );
    }
    emitUser(kTestUser);
    return kTestUser;
  }

  @override
  Future<AppUser> registerWithEmail({
    required String displayName,
    required String email,
    required String password,
  }) async {
    final injected = nextRegisterFailure;
    if (injected != null) {
      nextRegisterFailure = null;
      throw injected;
    }
    final normalized = email.trim().toLowerCase();
    if (requireEmailVerificationOnRegister) {
      _verifiedByEmail[normalized] = false;
      emitUser(null);
      return AppUser(
        uid: kTestUid,
        email: email.trim(),
        displayName: displayName.trim(),
        emailVerified: false,
      );
    }
    final user = AppUser(
      uid: kTestUid,
      email: email.trim(),
      displayName: displayName.trim(),
      emailVerified: true,
    );
    emitUser(user);
    return user;
  }

  @override
  Future<void> resendVerificationEmail({
    required String email,
    required String password,
  }) async {
    final injected = nextResendFailure;
    if (injected != null) {
      nextResendFailure = null;
      throw injected;
    }
    final normalized = email.trim().toLowerCase();
    if (_verifiedByEmail[normalized] == true) {
      throw const AuthFailure(
        'Your email is already verified. Please sign in to continue.',
        code: 'already-verified',
      );
    }
    resendCount++;
  }

  AppUser googleSignInUser = kTestUser;

  @override
  Future<AppUser> signInWithGoogle() async {
    emitUser(googleSignInUser);
    return googleSignInUser;
  }

  @override
  Future<void> sendPasswordReset(String email) async {}

  @override
  Future<void> updateAuthProfile({String? displayName, String? photoUrl}) async {
    final curr = _current;
    if (curr == null) return;
    if (displayName != null && displayName.trim().isNotEmpty) {
      // Matches FirebaseAuth.authStateChanges() semantics: profile metadata
      // updates currentUser without re-emitting a sign-in/sign-out auth event.
      _current = AppUser(
        uid: curr.uid,
        email: curr.email,
        displayName: displayName.trim(),
      );
    }
  }

  @override
  Future<void> signOut() async {
    emitUser(null);
  }
}

class FakeProfileRepository implements ProfileRepository {
  FakeProfileRepository()
      : _profiles = {
          kTestUid: UserProfile(
            uid: kTestUid,
            email: kTestUser.email,
            displayName: kTestUser.displayName,
            handle: '@mayalin',
            homeCity: 'Kuala Lumpur, MY',
            defaultCurrency: 'SGD',
            travelTaste: TravelTaste.empty(),
            stats: const TravelStats(countries: 2, cities: 3, stories: 3),
            updatedAt: DateTime(2026, 12, 1),
          ),
          kTestPartnerUid: UserProfile(
            uid: kTestPartnerUid,
            email: 'leo@planora.app',
            displayName: 'Leo Kim',
            handle: '@leokim',
            homeCity: 'Singapore',
            defaultCurrency: 'SGD',
            travelTaste: TravelTaste.empty(),
            stats: TravelStats.zero(),
            updatedAt: DateTime(2026, 12, 1),
          ),
        };

  final Map<String, UserProfile> _profiles;
  final _controller = StreamController<String>.broadcast();
  Object? failNextUpdateError;

  UserProfile _forUid(String uid) =>
      _profiles[uid] ??
      UserProfile(
        uid: uid,
        email: '$uid@planora.test',
        displayName: 'Traveler',
        handle: '@traveler',
        homeCity: '',
        defaultCurrency: 'SGD',
        travelTaste: TravelTaste.empty(),
        stats: TravelStats.zero(),
        updatedAt: DateTime(2026, 12, 1),
      );

  @override
  Stream<UserProfile?> watchProfile(String uid) async* {
    yield _forUid(uid);
    await for (final changedUid in _controller.stream) {
      if (changedUid == uid) yield _forUid(uid);
    }
  }

  @override
  Stream<UserAvatarData?> watchUserAvatar(String uid) async* {
    final initial = _profiles[uid];
    yield initial == null ? null : UserAvatarData.fromProfile(initial);
    await for (final changedUid in _controller.stream) {
      if (changedUid == uid) {
        final next = _profiles[uid];
        yield next == null ? null : UserAvatarData.fromProfile(next);
      }
    }
  }

  @override
  Future<UserProfile?> fetchLatestProfile(String uid) async => _forUid(uid);

  @override
  Future<UserProfile> ensureProfile(AppUser user) async {
    return _profiles.putIfAbsent(
      user.uid,
      () => UserProfile(
        uid: user.uid,
        email: user.email,
        displayName: user.displayName,
        handle: '@traveler',
        homeCity: '',
        defaultCurrency: 'SGD',
        travelTaste: TravelTaste.empty(),
        stats: TravelStats.zero(),
        updatedAt: DateTime.now(),
      ),
    );
  }

  @override
  Future<void> updateProfile(UserProfile profile) async {
    final err = failNextUpdateError;
    if (err != null) {
      failNextUpdateError = null;
      throw err;
    }
    _profiles[profile.uid] = profile.copyWith(updatedAt: DateTime.now());
    _controller.add(profile.uid);
  }
}

class FakeTripRepository implements TripRepository {
  FakeTripRepository({List<Trip>? initialTrips})
      : _trips = List<Trip>.from(initialTrips ?? _defaultTrips()),
        _stopsByTrip = _defaultStops(),
        _folders = const [
          SavedFolder(
            id: 'folder-1',
            ownerId: kTestUid,
            title: 'Singapore Eats',
            spotCount: 4,
            city: 'Singapore',
          ),
        ];

  final List<Trip> _trips;
  final Map<String, List<TripStop>> _stopsByTrip;
  final Map<String, List<TripVersionSnapshot>> _versionsByTrip = {};
  final List<SavedFolder> _folders;
  final _tripsController = StreamController<void>.broadcast();
  final _stopsController = StreamController<String>.broadcast();
  final _versionsController = StreamController<String>.broadcast();
  int _idSeq = 100;
  Object? failNextBatchAddError;
  Object? failNextAtomicSaveError;
  bool simulateNetworkDropAfterCommit = false;
  int createTripWithStopsCallCount = 0;

  static List<Trip> _defaultTrips() {
    final now = DateTime(2026, 12, 10);
    return [
      Trip(
        id: 'trip-sg-2026',
        title: 'Singapore Culinary & Heritage Walk',
        destination: const TripDestination(
          city: 'Singapore',
          country: 'SG',
          lat: 1.3048,
          lng: 103.8318,
        ),
        travelDateMode: TravelDateMode.specificDates,
        startDate: DateTime(2026, 9, 22),
        endDate: DateTime(2026, 9, 24),
        tripDuration: 3,
        createdBy: kTestUid,
        createdWithAI: true,
        memberIds: const [kTestUid, kTestPartnerUid],
        members: const {
          kTestUid: TripMember(
            uid: kTestUid,
            name: 'Maya Lin',
            initials: 'ML',
            role: 'owner',
          ),
          kTestPartnerUid: TripMember(
            uid: kTestPartnerUid,
            name: 'Leo Kim',
            initials: 'LK',
            role: 'editor',
          ),
        },
        ledgerConfig: const TripLedgerConfig(
          baseCurrency: 'SGD',
          budgetMinor: 45000,
        ),
        totalSpentMinor: 14050,
        status: TripStatus.active,
        stopCount: 2,
        updatedAt: now,
      ),
      Trip(
        id: 'trip-kyoto-2026',
        title: 'Kyoto Autumn Slow Escape',
        destination: const TripDestination(
          city: 'Kyoto',
          country: 'Japan',
          lat: 35.0116,
          lng: 135.7681,
        ),
        travelDateMode: TravelDateMode.flexibleDuration,
        tripDuration: 4,
        createdBy: kTestUid,
        createdWithAI: false,
        memberIds: const [kTestUid],
        members: const {
          kTestUid: TripMember(
            uid: kTestUid,
            name: 'Maya Lin',
            initials: 'ML',
            role: 'owner',
          ),
        },
        ledgerConfig: const TripLedgerConfig(
          baseCurrency: 'JPY',
          budgetMinor: 8000000,
        ),
        totalSpentMinor: 0,
        status: TripStatus.active,
        stopCount: 0,
        updatedAt: now.subtract(const Duration(days: 1)),
      ),
      Trip(
        id: 'trip-klg-2026',
        title: 'Klang Heritage Food Walk',
        destination: const TripDestination(
          city: 'Klang',
          country: 'Malaysia',
          lat: 3.0449,
          lng: 101.4456,
        ),
        travelDateMode: TravelDateMode.flexibleDuration,
        tripDuration: 2,
        createdBy: kTestUid,
        createdWithAI: false,
        memberIds: const [kTestUid],
        members: const {
          kTestUid: TripMember(
            uid: kTestUid,
            name: 'Maya Lin',
            initials: 'ML',
            role: 'owner',
          ),
        },
        ledgerConfig: const TripLedgerConfig(
          baseCurrency: 'MYR',
          budgetMinor: 50000,
        ),
        totalSpentMinor: 0,
        status: TripStatus.active,
        stopCount: 0,
        updatedAt: now.subtract(const Duration(days: 2)),
      ),
    ];
  }

  static Map<String, List<TripStop>> _defaultStops() => {
        'trip-sg-2026': [
          TripStop(
            id: 'stop-1',
            dayIndex: 1,
            orderRank: 1000,
            title: 'Little India',
            category: 'District',
            startTime: '09:30',
            endTime: '11:00',
            statusBadge: 'BOOKED',
            address: 'Serangoon Rd, Singapore',
            lat: 1.3066,
            lng: 103.8518,
            note: 'Colorful shophouses and spice arcades.',
            updatedBy: kTestUid,
          ),
          TripStop(
            id: 'stop-2',
            dayIndex: 1,
            orderRank: 2000,
            title: 'Haji Lane',
            category: 'Dining',
            startTime: '11:30',
            endTime: '13:00',
            address: 'Haji Ln, Kampong Glam, Singapore',
            lat: 1.3008,
            lng: 103.8590,
            note: 'Independent boutiques and lunch cafes.',
            updatedBy: kTestUid,
          ),
        ],
      };

  List<Trip> _activeTrips() =>
      _trips.where((t) => t.status != TripStatus.trashed).toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  List<Trip> _trashedTrips(String uid) => _trips
      .where((t) => t.status == TripStatus.trashed && t.createdBy == uid)
      .toList()
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  @override
  Stream<List<Trip>> watchTrips(String uid) async* {
    yield _activeTrips();
    await for (final _ in _tripsController.stream) {
      yield _activeTrips();
    }
  }

  @override
  Stream<List<Trip>> watchTrashedTrips(String uid) async* {
    yield _trashedTrips(uid);
    await for (final _ in _tripsController.stream) {
      yield _trashedTrips(uid);
    }
  }

  @override
  Stream<Trip?> watchTrip(String tripId) async* {
    Trip? find() {
      for (final t in _trips) {
        if (t.id == tripId) return t;
      }
      return null;
    }

    yield find();
    await for (final _ in _tripsController.stream) {
      yield find();
    }
  }

  @override
  Stream<List<TripStop>> watchStops(String tripId) async* {
    List<TripStop> sorted() {
      final list = List<TripStop>.from(_stopsByTrip[tripId] ?? const []);
      list.sort((a, b) {
        final d = a.dayIndex.compareTo(b.dayIndex);
        return d != 0 ? d : a.orderRank.compareTo(b.orderRank);
      });
      return list;
    }

    yield sorted();
    await for (final changedId in _stopsController.stream) {
      if (changedId == tripId) yield sorted();
    }
  }

  @override
  Stream<List<TripVersionSnapshot>> watchVersions(String tripId) async* {
    List<TripVersionSnapshot> current() =>
        List<TripVersionSnapshot>.from(_versionsByTrip[tripId] ?? const [])
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    yield current();
    await for (final changedId in _versionsController.stream) {
      if (changedId == tripId) yield current();
    }
  }

  @override
  Stream<List<SavedFolder>> watchSavedFolders(String uid) =>
      Stream.value(_folders);

  @override
  Future<Trip> createTrip({
    required String uid,
    required String ownerName,
    required String ownerInitials,
    String? ownerPhotoUrl,
    required String title,
    required String destinationCity,
    TravelDateMode travelDateMode = TravelDateMode.specificDates,
    DateTime? startDate,
    DateTime? endDate,
    int? tripDuration,
    String? preferredTravelPeriod,
    int? groupSize,
    String? budgetType,
    String? budgetCurrency,
    int? userBudgetMinor,
    String destinationCountry = '',
    double destinationLat = 0,
    double destinationLng = 0,
    bool createdWithAI = false,
    String baseCurrency = 'SGD',
    int budgetMinor = 0,
  }) async {
    final isFlexible = travelDateMode == TravelDateMode.flexibleDuration ||
        startDate == null ||
        endDate == null;
    final computedDuration = isFlexible
        ? (tripDuration ?? 3).clamp(1, 30)
        : (endDate.difference(startDate).inDays + 1).clamp(1, 30);

    final id = 'trip-test-${++_idSeq}';
    final trip = Trip(
      id: id,
      title: title.trim(),
      destination: TripDestination(
        city: destinationCity.trim(),
        country: destinationCountry.trim(),
        lat: destinationLat,
        lng: destinationLng,
      ),
      travelDateMode: isFlexible
          ? TravelDateMode.flexibleDuration
          : TravelDateMode.specificDates,
      startDate: isFlexible ? null : startDate,
      endDate: isFlexible ? null : endDate,
      tripDuration: computedDuration,
      preferredTravelPeriod: preferredTravelPeriod,
      groupSize: groupSize,
      budgetType: budgetType,
      budgetCurrency: budgetCurrency ?? baseCurrency,
      userBudgetMinor: userBudgetMinor ?? budgetMinor,
      createdBy: uid,
      createdWithAI: createdWithAI,
      memberIds: [uid],
      members: {
        uid: TripMember(
          uid: uid,
          name: ownerName,
          initials: ownerInitials,
          role: 'owner',
          photoUrl: ownerPhotoUrl,
        ),
      },
      ledgerConfig: TripLedgerConfig(
        baseCurrency: baseCurrency,
        budgetMinor: budgetMinor,
      ),
      totalSpentMinor: 0,
      status: TripStatus.active,
      stopCount: 0,
      updatedAt: DateTime.now(),
    );
    _trips.insert(0, trip);
    _stopsByTrip[id] = [];
    await recordAutoVersion(
      trip: trip,
      stops: const [],
      summary: 'Created the trip',
      savedByUid: uid,
      savedByName: ownerName,
      savedByInitials: ownerInitials,
      savedByPhotoUrl: ownerPhotoUrl,
      forceNew: true,
    );
    _tripsController.add(null);
    return trip;
  }

  @override
  Future<Trip> createTripWithStops({
    required String uid,
    required String ownerName,
    required String ownerInitials,
    String? ownerPhotoUrl,
    required String saveOperationId,
    required String title,
    required String destinationCity,
    required List<TripStop> stops,
    TravelDateMode travelDateMode = TravelDateMode.specificDates,
    DateTime? startDate,
    DateTime? endDate,
    int? tripDuration,
    String? preferredTravelPeriod,
    int? groupSize,
    String? budgetType,
    String? budgetCurrency,
    int? userBudgetMinor,
    String destinationCountry = '',
    double destinationLat = 0,
    double destinationLng = 0,
    bool createdWithAI = true,
    String baseCurrency = 'SGD',
    int budgetMinor = 0,
    Map<String, List<String>>? travelPreferences,
    Map<String, dynamic>? aiBudgetSummary,
  }) async {
    createTripWithStopsCallCount++;
    final tripId = FirestoreTripRepository.deterministicAiTripId(
      uid,
      saveOperationId,
    );

    if (failNextAtomicSaveError != null) {
      final err = failNextAtomicSaveError!;
      failNextAtomicSaveError = null;
      // Atomic failure: ZERO Trip and ZERO Stops written!
      throw err;
    }

    // Idempotent recovery: if already committed under this saveOperationId, return existing Trip
    final existingIdx = _trips.indexWhere((t) => t.id == tripId);
    if (existingIdx != -1) {
      return _trips[existingIdx];
    }

    final now = DateTime.now();
    final isFlexible = travelDateMode == TravelDateMode.flexibleDuration ||
        startDate == null ||
        endDate == null;
    final trip = Trip(
      id: tripId,
      title: title.trim().isEmpty ? 'Untitled Trip' : title.trim(),
      destination: TripDestination(
        city: destinationCity,
        country: destinationCountry,
        lat: destinationLat,
        lng: destinationLng,
      ),
      travelDateMode: isFlexible
          ? TravelDateMode.flexibleDuration
          : TravelDateMode.specificDates,
      startDate: isFlexible ? null : startDate,
      endDate: isFlexible ? null : endDate,
      tripDuration: (tripDuration ??
              (!isFlexible ? (endDate.difference(startDate).inDays + 1) : 1))
          .clamp(1, 30),
      preferredTravelPeriod: preferredTravelPeriod,
      groupSize: groupSize,
      budgetType: budgetType,
      budgetCurrency: budgetCurrency,
      userBudgetMinor: userBudgetMinor,
      status: TripStatus.upcoming,
      createdBy: uid,
      createdWithAI: createdWithAI,
      aiSaveOperationId: saveOperationId,
      travelPreferences: travelPreferences,
      aiBudgetSummary: aiBudgetSummary,
      memberIds: [uid],
      members: {
        uid: TripMember(
          uid: uid,
          name: ownerName,
          initials: ownerInitials,
          role: 'owner',
          photoUrl: ownerPhotoUrl,
        ),
      },
      ledgerConfig: TripLedgerConfig(
        baseCurrency: baseCurrency,
        budgetMinor: budgetMinor,
      ),
      stopCount: stops.length,
      totalSpentMinor: 0,
      updatedAt: now,
    );

    final createdStops = <TripStop>[
      for (int i = 0; i < stops.length; i++)
        TripStop(
          id: 'stop_$i',
          dayIndex: stops[i].dayIndex,
          orderRank: stops[i].orderRank,
          title: stops[i].title,
          category: stops[i].category,
          startTime: stops[i].startTime,
          endTime: stops[i].endTime,
          statusBadge: stops[i].statusBadge,
          note: stops[i].note,
          address: stops[i].address,
          lat: stops[i].lat,
          lng: stops[i].lng,
          imageUrl: stops[i].imageUrl,
          pricing: stops[i].pricing,
          transitToNext: stops[i].transitToNext,
          updatedBy: uid,
        ),
    ];

    _trips.insert(0, trip);
    _stopsByTrip[tripId] = createdStops;
    _tripsController.add(null);
    _stopsController.add(tripId);

    if (simulateNetworkDropAfterCommit) {
      simulateNetworkDropAfterCommit = false;
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
        message: 'Simulated network interruption after server commit.',
      );
    }

    return trip;
  }

  @override
  Future<void> updateTrip(Trip trip) async {
    final idx = _trips.indexWhere((t) => t.id == trip.id);
    if (idx != -1) {
      _trips[idx] = trip.copyWith(updatedAt: DateTime.now());
      _tripsController.add(null);
    }
  }

  @override
  Future<void> updateTripBudget(
    String tripId,
    int budgetMinor, {
    String? ownerUid,
    String? budgetType,
    String? budgetCurrency,
  }) async {
    final idx = _trips.indexWhere((t) => t.id == tripId);
    if (idx != -1) {
      final current = _trips[idx];
      if (ownerUid != null && current.createdBy != ownerUid) {
        throw StateError('Only the trip owner can edit the trip budget.');
      }
      final cleanMinor = budgetMinor < 0 ? 0 : budgetMinor;
      final cleanType = budgetType?.trim().toUpperCase();
      final resolvedCurrency = (budgetCurrency?.trim().isNotEmpty == true)
          ? budgetCurrency!.trim().toUpperCase()
          : current.ledgerConfig.settlementCurrency;
      _trips[idx] = current.copyWith(
        ledgerConfig: current.ledgerConfig.copyWith(budgetMinor: cleanMinor),
        userBudgetMinor: cleanMinor,
        budgetCurrency: resolvedCurrency,
        budgetType: (cleanType == 'PER_PERSON' || cleanType == 'TOTAL_GROUP')
            ? cleanType
            : current.budgetType,
        updatedAt: DateTime.now(),
      );
      _tripsController.add(null);
    }
  }

  @override
  Future<void> updateMyMemberBudget({
    required String tripId,
    required String uid,
    required int myBudgetMinor,
  }) async {
    final idx = _trips.indexWhere((t) => t.id == tripId);
    if (idx != -1) {
      final current = _trips[idx];
      if (!current.memberIds.contains(uid)) {
        throw StateError('Only trip members can update their personal budget.');
      }
      final nextMap =
          Map<String, int>.from(current.ledgerConfig.memberBudgetsMinor);
      nextMap[uid] = myBudgetMinor < 0 ? 0 : myBudgetMinor;
      _trips[idx] = current.copyWith(
        ledgerConfig: current.ledgerConfig.copyWith(memberBudgetsMinor: nextMap),
        updatedAt: DateTime.now(),
      );
      _tripsController.add(null);
    }
  }

  @override
  Future<void> updateWholeGroupBudget({
    required String tripId,
    required String ownerUid,
    required int newGroupBudgetMinor,
    required Map<String, int> memberBudgetsMinor,
    required int unjoinedSlotBudgetMinor,
    required String budgetCurrency,
  }) async {
    final idx = _trips.indexWhere((t) => t.id == tripId);
    if (idx != -1) {
      final current = _trips[idx];
      if (current.createdBy != ownerUid) {
        throw StateError('Only the trip owner can edit the group budget.');
      }
      final cleanGroup = newGroupBudgetMinor < 0 ? 0 : newGroupBudgetMinor;
      final cleanMembers = <String, int>{};
      memberBudgetsMinor.forEach((k, v) {
        cleanMembers[k] = v < 0 ? 0 : v;
      });
      _trips[idx] = current.copyWith(
        ledgerConfig: current.ledgerConfig.copyWith(
          budgetMinor: cleanGroup,
          memberBudgetsMinor: cleanMembers,
          unjoinedSlotBudgetMinor:
              unjoinedSlotBudgetMinor < 0 ? 0 : unjoinedSlotBudgetMinor,
        ),
        userBudgetMinor: cleanGroup,
        budgetType: 'TOTAL_GROUP',
        budgetCurrency: budgetCurrency.trim().toUpperCase(),
        updatedAt: DateTime.now(),
      );
      _tripsController.add(null);
    }
  }

  @override
  Future<void> moveTripToTrash(String tripId, {String? ownerUid}) async {
    final idx = _trips.indexWhere((t) => t.id == tripId);
    if (idx != -1) {
      final trip = _trips[idx];
      if (ownerUid != null && trip.createdBy != ownerUid) {
        throw StateError('Only the trip owner can move this trip to trash.');
      }
      final resolvedOwner = trip.createdBy;
      final ownerMember = trip.members[resolvedOwner] ??
          TripMember(
            uid: resolvedOwner,
            name: 'Owner',
            initials: 'OW',
            role: 'owner',
          );
      _trips[idx] = trip.copyWith(
        status: TripStatus.trashed,
        memberIds: [resolvedOwner],
        members: {resolvedOwner: ownerMember},
        updatedAt: DateTime.now(),
      );
      _tripsController.add(null);
    }
  }

  @override
  Future<void> restoreTripFromTrash(String tripId, {String? ownerUid}) async {
    final idx = _trips.indexWhere((t) => t.id == tripId);
    if (idx != -1) {
      final trip = _trips[idx];
      if (ownerUid != null && trip.createdBy != ownerUid) {
        throw StateError('Only the trip owner can restore a trashed trip.');
      }
      final restoredStatus =
          trip.copyWith(status: TripStatus.upcoming).effectiveStatus();
      _trips[idx] = trip.copyWith(
        status: restoredStatus,
        updatedAt: DateTime.now(),
      );
      _tripsController.add(null);
    }
  }

  @override
  Future<void> deleteTripPermanently(String tripId, {String? ownerUid}) async {
    final idx = _trips.indexWhere((t) => t.id == tripId);
    if (idx != -1 && ownerUid != null && _trips[idx].createdBy != ownerUid) {
      throw StateError('Only the trip owner can permanently delete this trip.');
    }
    _trips.removeWhere((t) => t.id == tripId);
    _stopsByTrip.remove(tripId);
    _versionsByTrip.remove(tripId);
    _tripsController.add(null);
  }

  @override
  Future<TripStop> addStop(String tripId, TripStop stop) async {
    final list = _stopsByTrip.putIfAbsent(tripId, () => []);
    final created = TripStop(
      id: 'stop-test-${++_idSeq}',
      dayIndex: stop.dayIndex,
      orderRank: stop.orderRank,
      title: stop.title,
      category: stop.category,
      startTime: stop.startTime,
      endTime: stop.endTime,
      statusBadge: stop.statusBadge,
      note: stop.note,
      address: stop.address,
      lat: stop.lat,
      lng: stop.lng,
      imageUrl: stop.imageUrl,
      pricing: stop.pricing,
      transitToNext: stop.transitToNext,
      updatedBy: stop.updatedBy,
    );
    list.add(created);
    final idx = _trips.indexWhere((t) => t.id == tripId);
    if (idx != -1) {
      _trips[idx] = _trips[idx].copyWith(stopCount: list.length);
      _tripsController.add(null);
    }
    _stopsController.add(tripId);
    return created;
  }

  @override
  Future<List<TripStop>> batchAddStops(
    String tripId,
    List<TripStop> stops,
  ) async {
    final err = failNextBatchAddError;
    if (err != null) {
      failNextBatchAddError = null;
      throw err;
    }
    final created = <TripStop>[];
    for (final s in stops) {
      created.add(await addStop(tripId, s));
    }
    return created;
  }

  @override
  Future<void> updateStop(String tripId, TripStop stop) async {
    final list = _stopsByTrip[tripId];
    if (list == null) return;
    final idx = list.indexWhere((s) => s.id == stop.id);
    if (idx != -1) {
      list[idx] = stop;
      _stopsController.add(tripId);
    }
  }

  @override
  Future<void> reorderStop(
    String tripId,
    String stopId,
    double newOrderRank,
  ) async {
    final list = _stopsByTrip[tripId];
    if (list == null) return;
    final idx = list.indexWhere((s) => s.id == stopId);
    if (idx != -1) {
      list[idx] = list[idx].copyWith(orderRank: newOrderRank);
      _stopsController.add(tripId);
    }
  }

  @override
  Future<void> deleteStop(String tripId, String stopId) async {
    final list = _stopsByTrip[tripId];
    if (list == null) return;
    list.removeWhere((s) => s.id == stopId);
    final idx = _trips.indexWhere((t) => t.id == tripId);
    if (idx != -1) {
      _trips[idx] = _trips[idx].copyWith(stopCount: list.length);
      _tripsController.add(null);
    }
    _stopsController.add(tripId);
  }

  @override
  Future<void> batchCommitItineraryEdits({
    required String tripId,
    required List<TripStop> updatedStops,
    required List<String> deletedStopIds,
  }) async {
    final list = _stopsByTrip.putIfAbsent(tripId, () => []);
    for (final s in updatedStops) {
      final idx = list.indexWhere((existing) => existing.id == s.id);
      if (idx != -1) {
        list[idx] = s;
      } else {
        list.add(s);
      }
    }
    if (deletedStopIds.isNotEmpty) {
      final deletedSet = deletedStopIds.toSet();
      list.removeWhere((s) => deletedSet.contains(s.id));
    }
    final tripIdx = _trips.indexWhere((t) => t.id == tripId);
    if (tripIdx != -1) {
      _trips[tripIdx] = _trips[tripIdx].copyWith(
        stopCount: list.length,
        updatedAt: DateTime.now(),
      );
      _tripsController.add(null);
    }
    _stopsController.add(tripId);
  }

  @override
  Future<void> recordAutoVersion({
    required Trip trip,
    required List<TripStop> stops,
    Trip? beforeTrip,
    List<TripStop>? beforeStops,
    required String summary,
    required String savedByUid,
    required String savedByName,
    String? savedByInitials,
    String? savedByPhotoUrl,
    bool forceNew = false,
    DateTime? now,
  }) async {
    final timestamp = now ?? DateTime.now();
    final afterFingerprint = TripVersionSnapshot.computeFingerprint(
      title: trip.title,
      travelDateMode: trip.travelDateMode,
      startDate: trip.startDate,
      endDate: trip.endDate,
      tripDuration: trip.totalDays,
      coverPhotoUrl: trip.coverPhotoUrl,
      stops: stops,
    );
    final snapshotTrip = beforeTrip ?? trip;
    final snapshotStops = beforeStops ?? stops;
    final snapshotFingerprint = TripVersionSnapshot.computeFingerprint(
      title: snapshotTrip.title,
      travelDateMode: snapshotTrip.travelDateMode,
      startDate: snapshotTrip.startDate,
      endDate: snapshotTrip.endDate,
      tripDuration: snapshotTrip.totalDays,
      coverPhotoUrl: snapshotTrip.coverPhotoUrl,
      stops: snapshotStops,
    );
    if (!forceNew &&
        beforeTrip != null &&
        beforeStops != null &&
        snapshotFingerprint == afterFingerprint) {
      return;
    }

    final versions = _versionsByTrip.putIfAbsent(trip.id, () => []);
    if (versions.isNotEmpty) {
      final latest = versions.first;
      if (!forceNew && latest.latestAppliedFingerprint == afterFingerprint) {
        return;
      }
      final withinWindow = timestamp.difference(latest.windowStartAt).abs() <
          const Duration(minutes: 5);
      final lowerSummary = summary.toLowerCase();
      final incomingIsMilestone =
          lowerSummary == 'created the trip' ||
              lowerSummary == 'restored a previous version' ||
              lowerSummary == 'saved before version restore' ||
              lowerSummary.startsWith('updated itinerary through ask ai');
      if (!forceNew &&
          !latest.isMilestone &&
          !incomingIsMilestone &&
          savedByUid.trim().isNotEmpty &&
          latest.savedByUid.trim() == savedByUid.trim() &&
          withinWindow) {
        versions[0] = TripVersionSnapshot(
          id: latest.id,
          tripId: trip.id,
          label: TripVersionSnapshot.mergeSummaries(latest.label, summary),
          savedByUid: savedByUid,
          savedByName: savedByName,
          savedByInitials: savedByInitials ?? latest.initials,
          savedByPhotoUrl: savedByPhotoUrl ?? latest.savedByPhotoUrl,
          createdAt: timestamp,
          windowStartAt: latest.windowStartAt,
          updatedAt: timestamp,
          // Preserve pre-merge original snapshot!
          title: latest.title,
          travelDateMode: latest.travelDateMode,
          startDate: latest.startDate,
          endDate: latest.endDate,
          tripDuration: latest.tripDuration,
          coverPhotoUrl: latest.coverPhotoUrl,
          stops: latest.stops,
          changeFingerprint: latest.changeFingerprint,
          latestAppliedFingerprint: afterFingerprint,
        );
        _versionsController.add(trip.id);
        return;
      }
    }

    versions.insert(
      0,
      TripVersionSnapshot(
        id: 'ver-${++_idSeq}',
        tripId: trip.id,
        label: summary,
        savedByUid: savedByUid,
        savedByName: savedByName,
        savedByInitials: savedByInitials ?? '',
        savedByPhotoUrl: savedByPhotoUrl,
        createdAt: timestamp,
        windowStartAt: timestamp,
        updatedAt: timestamp,
        title: snapshotTrip.title,
        travelDateMode: snapshotTrip.travelDateMode,
        startDate: snapshotTrip.startDate,
        endDate: snapshotTrip.endDate,
        tripDuration: snapshotTrip.totalDays,
        coverPhotoUrl: snapshotTrip.coverPhotoUrl,
        stops: List<TripStop>.from(snapshotStops),
        changeFingerprint: snapshotFingerprint,
        latestAppliedFingerprint: afterFingerprint,
      ),
    );
    versions.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (versions.length > 10) {
      versions.removeRange(10, versions.length);
    }
    _versionsController.add(trip.id);
  }

  @override
  Future<void> saveVersionSnapshot({
    required Trip trip,
    required List<TripStop> stops,
    required String label,
    required String savedByUid,
    required String savedByName,
  }) async {
    await recordAutoVersion(
      trip: trip,
      stops: stops,
      summary: label,
      savedByUid: savedByUid,
      savedByName: savedByName,
    );
  }

  @override
  Future<void> restoreVersionSnapshot({
    required Trip currentTrip,
    required List<TripStop> currentStops,
    required TripVersionSnapshot version,
    required String restoredByUid,
    required String restoredByName,
    String? restoredByInitials,
    String? restoredByPhotoUrl,
  }) async {
    if (currentTrip.createdBy != restoredByUid) {
      throw StateError('Only the trip owner can restore a previous version.');
    }
    final now = DateTime.now();
    await recordAutoVersion(
      trip: currentTrip,
      stops: currentStops,
      summary: 'Saved before version restore',
      savedByUid: restoredByUid,
      savedByName: restoredByName,
      savedByInitials: restoredByInitials,
      savedByPhotoUrl: restoredByPhotoUrl,
      forceNew: true,
      now: now,
    );
    _stopsByTrip[currentTrip.id] = List<TripStop>.from(version.stops);
    final idx = _trips.indexWhere((t) => t.id == currentTrip.id);
    Trip updatedTrip = currentTrip;
    if (idx != -1) {
      updatedTrip = currentTrip.copyWith(
        title: version.title,
        travelDateMode: version.travelDateMode,
        startDate: version.startDate,
        endDate: version.endDate,
        clearDates: version.travelDateMode == TravelDateMode.flexibleDuration ||
            version.startDate == null ||
            version.endDate == null,
        tripDuration: version.tripDuration,
        coverPhotoUrl: version.coverPhotoUrl,
        clearCoverPhoto: version.coverPhotoUrl == null,
        stopCount: version.stops.length,
        updatedAt: now.add(const Duration(milliseconds: 20)),
      );
      _trips[idx] = updatedTrip;
      _tripsController.add(null);
    }
    _stopsController.add(currentTrip.id);
    await recordAutoVersion(
      trip: updatedTrip,
      stops: version.stops,
      summary: 'Restored a previous version',
      savedByUid: restoredByUid,
      savedByName: restoredByName,
      savedByInitials: restoredByInitials,
      savedByPhotoUrl: restoredByPhotoUrl,
      forceNew: true,
      now: now.add(const Duration(milliseconds: 50)),
    );
  }

  @override
  Future<void> syncMemberProfileAcrossTrips({
    required String uid,
    required String name,
    required String initials,
    String? photoUrl,
  }) async {
    for (int i = 0; i < _trips.length; i++) {
      final trip = _trips[i];
      final existing = trip.members[uid];
      if (existing == null) continue;
      final updatedMembers = Map<String, TripMember>.from(trip.members);
      updatedMembers[uid] = TripMember(
        uid: uid,
        name: name,
        initials: initials,
        role: existing.role,
        photoUrl: photoUrl,
      );
      _trips[i] = trip.copyWith(members: updatedMembers);
    }
    _tripsController.add(null);
  }

  @override
  Future<void> updateTripMemberRole({
    required String tripId,
    required String memberUid,
    required String role,
  }) async {
    final idx = _trips.indexWhere((t) => t.id == tripId);
    if (idx == -1) return;
    final trip = _trips[idx];
    final existing = trip.members[memberUid];
    if (existing == null) return;
    final updatedMembers = Map<String, TripMember>.from(trip.members);
    updatedMembers[memberUid] = TripMember(
      uid: existing.uid,
      name: existing.name,
      initials: existing.initials,
      role: role,
    );
    _trips[idx] = trip.copyWith(
      members: updatedMembers,
      updatedAt: DateTime.now(),
    );
    _tripsController.add(null);
  }

  @override
  Future<void> removeTripMember({
    required String tripId,
    required String memberUid,
  }) async {
    final idx = _trips.indexWhere((t) => t.id == tripId);
    if (idx == -1) return;
    final trip = _trips[idx];
    final updatedIds = trip.memberIds.where((id) => id != memberUid).toList();
    final updatedMembers = Map<String, TripMember>.from(trip.members)
      ..remove(memberUid);
    _trips[idx] = trip.copyWith(
      memberIds: updatedIds,
      members: updatedMembers,
      updatedAt: DateTime.now(),
    );
    _tripsController.add(null);
  }
}

class FakeExpenseRepository implements ExpenseRepository {
  FakeExpenseRepository()
      : _byTrip = {
          'trip-sg-2026': [
            ExpenseItem(
              id: 'exp-1',
              title: 'Maxwell Hainanese Chicken Rice & Kopi',
              category: 'Food',
              amountMinor: 2850,
              currency: 'SGD',
              baseAmountMinor: 2850,
              fxRateUsed: 1.0,
              paidBy: kTestUid,
              splitMode: ExpenseSplitMode.equal,
              participants: const [kTestUid, kTestPartnerUid],
              shares: const {kTestUid: 1425, kTestPartnerUid: 1425},
              visibility: ExpenseVisibility.group,
              spentAt: DateTime(2026, 9, 22, 12, 30),
              createdBy: kTestUid,
            ),
            ExpenseItem(
              id: 'exp-2',
              title: 'Gardens by the Bay Cloud Forest Tickets',
              category: 'Tickets',
              amountMinor: 11200,
              currency: 'SGD',
              baseAmountMinor: 11200,
              fxRateUsed: 1.0,
              paidBy: kTestUid,
              splitMode: ExpenseSplitMode.equal,
              participants: const [kTestUid, kTestPartnerUid],
              shares: const {kTestUid: 5600, kTestPartnerUid: 5600},
              visibility: ExpenseVisibility.group,
              spentAt: DateTime(2026, 9, 22, 15, 0),
              createdBy: kTestUid,
            ),
            ExpenseItem(
              id: 'exp-3',
              title: 'Private Souvenir Book',
              category: 'Shopping',
              amountMinor: 3500,
              currency: 'SGD',
              baseAmountMinor: 3500,
              fxRateUsed: 1.0,
              paidBy: kTestUid,
              splitMode: ExpenseSplitMode.equal,
              participants: const [kTestUid],
              shares: const {kTestUid: 3500},
              visibility: ExpenseVisibility.private,
              spentAt: DateTime(2026, 9, 23, 14, 0),
              createdBy: kTestUid,
            ),
          ],
        };

  final Map<String, List<ExpenseItem>> _byTrip;
  final _controller = StreamController<String>.broadcast();
  int _seq = 200;

  List<ExpenseItem> _visible(
    String tripId,
    String uid,
  ) {
    final all = _byTrip[tripId] ?? const <ExpenseItem>[];
    return all
        .where((e) => !e.isPersonal || e.createdBy == uid)
        .toList()
      ..sort((a, b) => b.spentAt.compareTo(a.spentAt));
  }

  @override
  Stream<List<ExpenseItem>> watchExpenses(
    String tripId,
    String uid, {
    Set<String> sharedPersonalUids = const {},
  }) async* {
    yield _visible(tripId, uid);
    await for (final changedId in _controller.stream) {
      if (changedId == tripId) {
        yield _visible(tripId, uid);
      }
    }
  }

  @override
  Future<ExpenseItem> addExpense(String tripId, ExpenseItem expense) async {
    final created = expense.copyWith(id: 'exp-test-${++_seq}');
    _byTrip.putIfAbsent(tripId, () => []).insert(0, created);
    _controller.add(tripId);
    return created;
  }

  @override
  Future<void> updateExpense(
    String tripId,
    ExpenseItem previous,
    ExpenseItem updated,
  ) async {
    final list = _byTrip[tripId];
    if (list == null) return;
    final idx = list.indexWhere((e) => e.id == updated.id);
    if (idx != -1) {
      list[idx] = updated;
      _controller.add(tripId);
    }
  }

  @override
  Future<void> deleteExpense(String tripId, ExpenseItem expense) async {
    _byTrip[tripId]?.removeWhere((e) => e.id == expense.id);
    _controller.add(tripId);
  }
}

class FakeAiConversationRepository implements AiConversationRepository {
  FakeAiConversationRepository({Map<String, List<AiConversation>>? initial})
      : _byUser = initial ?? {};

  final Map<String, List<AiConversation>> _byUser;
  final _controller = StreamController<String>.broadcast();

  List<AiConversation> _listFor(String uid) {
    final list = List<AiConversation>.from(_byUser[uid] ?? const []);
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  @override
  Stream<List<AiConversation>> watchConversations(String uid) async* {
    yield _listFor(uid);
    await for (final changedUid in _controller.stream) {
      if (changedUid == uid) yield _listFor(uid);
    }
  }

  @override
  Future<void> saveConversation(String uid, AiConversation conversation) async {
    final list = _byUser.putIfAbsent(uid, () => []);
    final idx = list.indexWhere((c) => c.id == conversation.id);
    if (idx == -1) {
      list.insert(0, conversation);
    } else {
      list[idx] = conversation;
    }
    _controller.add(uid);
  }

  @override
  Future<void> deleteConversation(String uid, String conversationId) async {
    _byUser[uid]?.removeWhere((c) => c.id == conversationId);
    _controller.add(uid);
  }
}

class FakeAskAiRepository implements AskAiRepository {
  FakeAskAiRepository({this.onSendMessage});

  final Future<AiTurnResult> Function({
    required String conversationId,
    required String prompt,
    required TravelPlanningState planningState,
    TravelTaste? travelTaste,
    Map<String, dynamic>? structuredSelection,
    AiRouteCard? currentRouteCard,
  })? onSendMessage;

  TravelPlanningState _mergeState(
    TravelPlanningState base, {
    String? destination,
    String? countryCode,
    String? destinationCurrency,
    double? destinationLat,
    double? destinationLng,
    String? travelDateMode,
    int? tripDuration,
    int? groupSize,
    double? budgetAmount,
    String? budgetCurrency,
    String? budgetCurrencySource,
    String? budgetType,
    List<String>? travelInterests,
    String? generationStatus,
  }) {
    return TravelPlanningState(
      conversationId: base.conversationId,
      userId: base.userId,
      linkedTripId: base.linkedTripId,
      linkedTripTitle: base.linkedTripTitle,
      existingStopTitles: base.existingStopTitles,
      destination: destination ?? base.destination,
      countryCode: countryCode ?? base.countryCode,
      destinationLat: destinationLat ?? base.destinationLat,
      destinationLng: destinationLng ?? base.destinationLng,
      travelDateMode: travelDateMode ?? base.travelDateMode,
      startDate: base.startDate,
      endDate: base.endDate,
      tripDuration: tripDuration ?? base.tripDuration,
      preferredTravelPeriod: base.preferredTravelPeriod,
      groupSize: groupSize ?? base.groupSize,
      budgetAmount: budgetAmount ?? base.budgetAmount,
      budgetCurrency: budgetCurrency ?? base.budgetCurrency,
      budgetCurrencySource: budgetCurrencySource ?? base.budgetCurrencySource,
      budgetType: budgetType ?? base.budgetType,
      destinationCurrency: destinationCurrency ?? base.destinationCurrency,
      budgetInUSD: base.budgetInUSD,
      travelInterests: travelInterests ?? base.travelInterests,
      additionalPreferences: base.additionalPreferences,
      generationStatus: generationStatus ?? base.generationStatus,
    );
  }

  @override
  Future<AiTurnResult> sendMessage({
    required String conversationId,
    required String prompt,
    required TravelPlanningState planningState,
    TravelTaste? travelTaste,
    List<AiChatMessage> history = const [],
    Map<String, dynamic>? structuredSelection,
    AiRouteCard? currentRouteCard,
    void Function(AiProgressUpdate update)? onProgress,
    CancelToken? cancelToken,
  }) async {
    if (onSendMessage != null) {
      return onSendMessage!(
        conversationId: conversationId,
        prompt: prompt,
        planningState: planningState,
        travelTaste: travelTaste,
        structuredSelection: structuredSelection,
        currentRouteCard: currentRouteCard,
      );
    }

    var state = planningState;
    final lower = prompt.toLowerCase();

    if (state.destination == null && lower.contains('tokyo')) {
      state = _mergeState(
        state,
        destination: 'Tokyo, Japan',
        countryCode: 'JP',
        destinationCurrency: 'JPY',
        destinationLat: 35.6762,
        destinationLng: 139.6503,
      );
    }

    if (structuredSelection != null) {
      final mode = structuredSelection['travelDateMode'] as String?;
      final dur = structuredSelection['tripDuration'] as int?;
      final interests =
          (structuredSelection['travelInterests'] as List?)?.cast<String>();
      if (mode == 'FLEXIBLE_DURATION' && dur == null) {
        return AiTurnResult(
          planningState: _mergeState(
            state,
            travelDateMode: 'FLEXIBLE_DURATION',
            generationStatus: 'WAITING_FOR_USER',
          ),
          message: AiChatMessage(
            id: 'ai-${DateTime.now().microsecondsSinceEpoch}',
            role: 'assistant',
            text:
                'How many days would you like to spend in ${state.destination ?? 'your destination'}?',
            createdAt: DateTime.now(),
            uiAction: 'FLEXIBLE_DURATION_SELECTOR',
            provider: 'planning-engine',
          ),
        );
      }
      if (dur != null) {
        state = _mergeState(
          state,
          travelDateMode: 'FLEXIBLE_DURATION',
          tripDuration: dur,
        );
      }
      if (interests != null && interests.isNotEmpty) {
        state = _mergeState(state, travelInterests: interests);
      }
    }

    if (lower.contains('friends') && lower.contains('rm3,000')) {
      state = _mergeState(
        state,
        groupSize: 3,
        budgetAmount: 3000,
        budgetCurrency: 'MYR',
        budgetCurrencySource: 'USER_EXPLICIT',
        budgetType: 'PER_PERSON',
      );
    }

    if (state.destination != null &&
        state.tripDuration == null &&
        state.travelDateMode == null) {
      return AiTurnResult(
        planningState: _mergeState(state, generationStatus: 'WAITING_FOR_USER'),
        message: AiChatMessage(
          id: 'ai-${DateTime.now().microsecondsSinceEpoch}',
          role: 'assistant',
          text:
              'Do you have specific travel dates, or would you prefer a flexible trip duration?',
          createdAt: DateTime.now(),
          uiAction: 'DATE_MODE_SELECTOR',
          provider: 'planning-engine',
        ),
      );
    }

    if (state.groupSize == null || state.budgetAmount == null) {
      return AiTurnResult(
        planningState: _mergeState(state, generationStatus: 'WAITING_FOR_USER'),
        message: AiChatMessage(
          id: 'ai-${DateTime.now().microsecondsSinceEpoch}',
          role: 'assistant',
          text: 'How many people are travelling and what is your budget?',
          createdAt: DateTime.now(),
          provider: 'planning-engine',
        ),
      );
    }

    if (state.travelInterests.isEmpty) {
      return AiTurnResult(
        planningState: _mergeState(state, generationStatus: 'WAITING_FOR_USER'),
        message: AiChatMessage(
          id: 'ai-${DateTime.now().microsecondsSinceEpoch}',
          role: 'assistant',
          text: 'What are your travel interests?',
          createdAt: DateTime.now(),
          uiAction: 'TRAVEL_INTERESTS_SELECTOR',
          provider: 'planning-engine',
        ),
      );
    }

    final days = state.tripDuration ?? 5;
    final city = (state.destination ?? 'Tokyo, Japan').split(',').first.trim();
    final stops = List.generate(
      days * 2,
      (i) => AiStopDraft(
        dayIndex: (i ~/ 2) + 1,
        title: '$city Stop ${i + 1}',
        category: i.isEven ? 'Culture' : 'Food',
        startTime: i.isEven ? '09:30' : '12:30',
        endTime: i.isEven ? '11:30' : '14:00',
        note: 'Curated local stop in $city.',
        address: '$city Central',
        lat: state.destinationLat ?? 35.6762,
        lng: state.destinationLng ?? 139.6503,
        estimatedCostUsd: 15,
        estimatedCostMinor: 225000,
      ),
    );

    final card = AiRouteCard(
      title: '$city $days-Day Personalized Itinerary',
      city: city,
      country: 'Japan',
      countryCode: state.countryCode ?? 'JP',
      travelDateMode: TravelDateMode.fromString(state.travelDateMode),
      tripDuration: days,
      days: days,
      currency: state.destinationCurrency ?? 'JPY',
      totalEstimatedBudgetMinor: 225000 * stops.length,
      highlights: const ['Culture', 'Food'],
      stops: stops,
    );

    return AiTurnResult(
      planningState: _mergeState(state, generationStatus: 'COMPLETED'),
      message: AiChatMessage(
        id: 'ai-${DateTime.now().microsecondsSinceEpoch}',
        role: 'assistant',
        text: 'Your personalized $days-day itinerary for $city is ready.',
        createdAt: DateTime.now(),
        routeCard: card,
        provider: 'gemini-2.5-flash',
      ),
    );
  }

  int researchPricingCalls = 0;

  @override
  Future<Map<String, PlacePricing>> researchPlacePricing({
    required List<Map<String, dynamic>> places,
    CancelToken? cancelToken,
  }) async {
    researchPricingCalls++;
    return const {};
  }

  @override
  Stream<Map<String, PlacePricing>> researchPlacePricingStream({
    required List<Map<String, dynamic>> places,
    CancelToken? cancelToken,
  }) async* {
    final res = await researchPlacePricing(
      places: places,
      cancelToken: cancelToken,
    );
    if (res.isNotEmpty) yield res;
  }

  @override
  Future<AiBudgetSummary?> recalculateBudget({
    required List<AiStopDraft> stops,
    required AiBudgetSummary currentSummary,
    String pricingStatus = 'COMPLETE',
    bool? budgetIncludesAccommodation,
    bool? budgetIncludesFlights,
    CancelToken? cancelToken,
  }) async =>
      null;
}

class FakeGeoWeatherRepository implements GeoWeatherRepository {
  FakeGeoWeatherRepository({this.hasRainRisk = false});

  final bool hasRainRisk;

  @override
  Future<List<PlaceSuggestion>> searchPlaces({
    required String query,
    double? lat,
    double? lng,
  }) async {
    return const [
      PlaceSuggestion(
        placeId: 'place-1',
        title: 'Armenian Street',
        address: 'George Town, Penang',
        city: 'Penang',
        country: 'Malaysia',
        category: 'Heritage',
        lat: 5.4149,
        lng: 100.3371,
      ),
    ];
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
    return DayWeatherForecast(
      date: dateYmd,
      condition: 'Partly Cloudy',
      minTempC: hasRainRisk ? 24 : 26,
      maxTempC: hasRainRisk ? 31 : 32,
      rainAlert: hasRainRisk
          ? const RainAlertInfo(
              hasRainRisk: true,
              peakProbability: 100,
              windowStart: '13:00',
              windowEnd: '21:00',
              summary: '100% rain likelihood between 13:00 and 21:00.',
              suggestion:
                  'Consider shifting outdoor heritage walks earlier or swapping into an indoor museum or cafe.',
            )
          : const RainAlertInfo(
              hasRainRisk: false,
              peakProbability: 15,
              windowStart: '14:00',
              windowEnd: '16:00',
              summary: 'Clear skies expected.',
              suggestion: 'Great weather for outdoor exploration.',
            ),
      provider: 'open-meteo',
    );
  }
}

class FakeFxRatesRepository implements FxRatesRepository {
  FakeFxRatesRepository({this.unavailable = false});

  final bool unavailable;

  /// Per-USD anchor rates used solely for deterministic multi-currency unit tests.
  static const Map<String, double> _perUsd = {
    'USD': 1.0,
    'SGD': 1.35,
    'MYR': 4.45,
    'CNY': 7.25,
    'JPY': 152.0,
    'KRW': 1380.0,
    'THB': 34.5,
    'EUR': 0.92,
    'GBP': 0.79,
    'AUD': 1.53,
    'TWD': 32.2,
    'VND': 25400.0,
    'IDR': 15800.0,
  };

  @override
  Future<FxRatesBundle> getRates(String baseCurrency) async {
    final base = baseCurrency.toUpperCase();
    if (unavailable) {
      return FxRatesBundle(
        base: base,
        rates: {base: 1.0},
        provider: 'identity-fallback',
        fetchedAt: DateTime(2026, 12, 10).toIso8601String(),
        cached: false,
      );
    }
    final basePerUsd = _perUsd[base] ?? 1.0;
    final rates = <String, double>{base: 1.0};
    for (final entry in _perUsd.entries) {
      rates[entry.key] = entry.value / basePerUsd;
    }
    return FxRatesBundle(
      base: base,
      rates: rates,
      provider: 'exchangerate-api',
      fetchedAt: DateTime(2026, 12, 10).toIso8601String(),
      cached: true,
    );
  }
}

class FakeInviteRepository implements InviteRepository {
  FakeInviteRepository({
    DateTime Function()? clock,
    this.onAcceptInvite,
  }) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Future<AcceptInviteResult> Function(String token)? onAcceptInvite;
  final Map<String, InviteLinkResult> _activeByTrip = {};
  int _seq = 0;

  @override
  Future<InviteLinkResult?> getActiveInvite(String tripId) async {
    final existing = _activeByTrip[tripId];
    if (existing == null) return null;
    final exp = existing.expiresAtDate;
    if (exp != null && !_clock().toUtc().isBefore(exp.toUtc())) {
      return null;
    }
    return existing;
  }

  @override
  Future<InviteLinkResult> createInvite(String tripId) async {
    final existing = await getActiveInvite(tripId);
    if (existing != null) {
      return InviteLinkResult(
        token: existing.token,
        tripId: existing.tripId,
        createdAt: existing.createdAt,
        expiresAt: existing.expiresAt,
        maxUses: existing.maxUses,
        invitePath: existing.invitePath,
        reused: true,
      );
    }

    final now = _clock().toUtc();
    final token = 'test-invite-$tripId-${++_seq}';
    final created = InviteLinkResult(
      token: token,
      tripId: tripId,
      createdAt: now.toIso8601String(),
      expiresAt: now.add(const Duration(hours: 24)).toIso8601String(),
      maxUses: 10,
      invitePath: '/invite/$token',
      reused: false,
    );
    _activeByTrip[tripId] = created;
    return created;
  }

  @override
  Future<AcceptInviteResult> acceptInvite(String token) async {
    if (onAcceptInvite != null) return onAcceptInvite!(token);
    return const AcceptInviteResult(
      joined: true,
      alreadyMember: false,
      tripId: 'trip-sg-2026',
      tripTitle: 'Singapore Culinary & Heritage Walk',
    );
  }
  final List<String> revokedTripIds = [];

  @override
  Future<void> revokeTripInvites(String tripId) async {
    revokedTripIds.add(tripId);
    _activeByTrip.remove(tripId);
  }
}

class FakePhase4ToolsRepository implements Phase4ToolsRepository {
  @override
  Future<String?> uploadImageToCloudinary(
    PickedImageData image, {
    String folder = 'receipts',
    void Function(double progress)? onProgress,
  }) async =>
      null;

  @override
  Future<String> uploadImageStrict(
    PickedImageData image, {
    String folder = 'covers',
    void Function(double progress)? onProgress,
  }) async {
    onProgress?.call(1.0);
    return 'https://res.cloudinary.com/demo/image/upload/planora/$folder/${image.fileName}';
  }

  Object? failNextVisionChatError;
  ReceiptScanResult? nextScanReceiptOverride;
  int visionChatCalls = 0;
  String? lastVisionPrompt;
  PickedImageData? lastVisionImage;

  @override
  Future<ReceiptScanResult> scanReceipt(
    PickedImageData image, {
    required String defaultCurrency,
    String? receiptUrl,
  }) async {
    if (nextScanReceiptOverride != null) {
      return nextScanReceiptOverride!;
    }
    return ReceiptScanResult(
      merchant: 'Tiong Bahru Bakery & Kopi',
      amountMinor: 2450,
      currency: defaultCurrency,
      category: 'Food',
      confidence: 'high',
      items: const [ReceiptLineItem(name: 'Kouign-Amann', amount: 6.5)],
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
      summary: 'Izakaya menu.',
      items: [
        TranslatedPhotoItem(
          original: '鶏もも塩焼き',
          english: 'Charcoal-Grilled Chicken Thigh with Sea Salt',
        ),
      ],
    );
  }

  @override
  Future<VisionChatResult> analyzeImageChat(
    PickedImageData image, {
    String? prompt,
    String? conversationContext,
    CancelToken? cancelToken,
  }) async {
    visionChatCalls++;
    lastVisionPrompt = prompt;
    lastVisionImage = image;
    final err = failNextVisionChatError;
    if (err != null) {
      failNextVisionChatError = null;
      throw err;
    }
    final p = (prompt ?? '').toLowerCase();
    if (p.contains('mandarin') || p.contains('chinese')) {
      return const VisionChatResult(
        reply: 'BRT 服务已恢复正常运作，感谢您的耐心等待。',
        detectedLanguage: 'Malay / English',
        suggestions: ['Summarize in English'],
        provider: 'gemini-vision-test',
      );
    }
    if (p.contains('translate')) {
      return const VisionChatResult(
        reply:
            'Detected language: Japanese\n• 味玉ラーメン — Ramen with Seasoned Soft-Boiled Egg (¥1,100)\n• 餃子 — Pan-Fried Gyoza (¥450)',
        detectedLanguage: 'Japanese',
        suggestions: ['Explain dietary allergens'],
        provider: 'gemini-vision-test',
      );
    }
    return const VisionChatResult(
      reply:
          'This photo shows the Petronas Twin Towers in Kuala Lumpur. The Skybridge on floors 41–42 is best booked online in advance.',
      suggestions: ['Add Petronas Twin Towers to my plan'],
      provider: 'gemini-vision-test',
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
    return const ParseLinkResult(
      sourceTitle: 'Parsed Singapore Guide',
      summary: 'Extracted 3 stops.',
      detectedCity: 'Singapore',
      fetchedFromUrl: false,
      places: [
        ParsedLinkPlace(
          title: 'Tiong Bahru Market',
          category: 'Dining',
          dayIndex: 1,
          startTime: '09:30',
          endTime: '11:00',
          note: 'Local hawker breakfast.',
          address: '30 Seng Poh Rd, Singapore',
          lat: 1.2852,
          lng: 103.8323,
          verifiedCoordinates: true,
        ),
        ParsedLinkPlace(
          title: 'National Gallery Singapore',
          category: 'Heritage',
          dayIndex: 1,
          startTime: '13:30',
          endTime: '15:30',
          note: 'Art museum.',
          address: '1 St Andrew Rd, Singapore',
          lat: 1.2903,
          lng: 103.8515,
          verifiedCoordinates: true,
        ),
        ParsedLinkPlace(
          title: 'Marina Barrage',
          category: 'Nature',
          dayIndex: 2,
          startTime: '17:30',
          endTime: '19:00',
          note: 'Sunset views.',
          address: '8 Marina Gardens Dr, Singapore',
          lat: 1.2806,
          lng: 103.8706,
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
    return const RouteJudgeResult(
      score: 88,
      verdict: 'Well-Balanced Route',
      summary: 'Strong neighborhood clustering with realistic pacing.',
      totalStops: 2,
      busiestDay: 1,
      avgStopsPerDay: 2.0,
      estimatedTotalKm: 1.4,
      strengths: ['Stops are clustered cleanly in nearby districts.'],
      issues: [
        RouteJudgeIssue(
          dayIndex: 1,
          severity: 'low',
          title: 'Add a short afternoon coffee break',
          detail: 'Back-to-back midday stops leave little rest buffer.',
          fixSuggestion: 'Add a 30-minute cafe break around 15:00.',
        ),
      ],
    );
  }
}

/// Builds a fresh set of test-only Riverpod provider overrides.
List<Override> createPlanoraTestOverrides({
  FakeAuthRepository? authRepo,
  FakeProfileRepository? profileRepo,
  FakeTripRepository? tripRepo,
  FakeExpenseRepository? expenseRepo,
  FakeAiConversationRepository? aiConvRepo,
  AskAiRepository? askAiRepo,
  GeoWeatherRepository? geoRepo,
  FxRatesRepository? fxRepo,
  InviteRepository? inviteRepo,
  Phase4ToolsRepository? phase4Repo,
  List<Override> extra = const [],
}) {
  final auth = authRepo ?? FakeAuthRepository(signedIn: true);
  final profile = profileRepo ?? FakeProfileRepository();
  final trips = tripRepo ?? FakeTripRepository();
  final expenses = expenseRepo ?? FakeExpenseRepository();
  final aiConv = aiConvRepo ?? FakeAiConversationRepository();
  final askAi = askAiRepo ?? FakeAskAiRepository();
  final geo = geoRepo ?? FakeGeoWeatherRepository();
  final fx = fxRepo ?? FakeFxRatesRepository();
  final invite = inviteRepo ?? FakeInviteRepository();
  final phase4 = phase4Repo ?? FakePhase4ToolsRepository();

  return [
    authRepositoryProvider.overrideWithValue(auth),
    profileRepositoryProvider.overrideWithValue(profile),
    tripRepositoryProvider.overrideWithValue(trips),
    expenseRepositoryProvider.overrideWithValue(expenses),
    aiConversationRepositoryProvider.overrideWithValue(aiConv),
    askAiRepositoryProvider.overrideWithValue(askAi),
    geoWeatherRepositoryProvider.overrideWithValue(geo),
    fxRatesRepositoryProvider.overrideWithValue(fx),
    inviteRepositoryProvider.overrideWithValue(invite),
    phase4ToolsRepositoryProvider.overrideWithValue(phase4),
    ...extra,
  ];
}
