import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/firebase/firebase_bootstrap.dart';
import '../core/network/planora_api_client.dart';
import '../features/ask_ai/data/ask_ai_repository.dart';
import '../features/ask_ai/data/phase4_tools_repository.dart';
import '../features/auth/data/auth_repository.dart';
import '../features/expense_tracker/data/expense_repository.dart';
import '../features/expense_tracker/data/fx_invite_repository.dart';
import '../features/expense_tracker/domain/expense_models.dart';
import '../features/itinerary/data/geo_weather_repository.dart';
import '../features/plan_hub/data/trip_repository.dart';
import '../features/plan_hub/domain/trip_models.dart';
import '../features/profile/data/profile_repository.dart';
import '../features/profile/domain/user_profile.dart';

/// Active AuthRepository backed by live Firebase Authentication.
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  if (FirebaseBootstrap.isReady) {
    return FirebaseAuthRepository(FirebaseAuth.instance);
  }
  return UnconfiguredAuthRepository();
});

/// Active ProfileRepository backed by live Cloud Firestore.
final profileRepositoryProvider = Provider<ProfileRepository>((ref) {
  return FirestoreProfileRepository(FirebaseFirestore.instance);
});

/// Active TripRepository backed by live Cloud Firestore.
final tripRepositoryProvider = Provider<TripRepository>((ref) {
  return FirestoreTripRepository(FirebaseFirestore.instance);
});

/// Real-time authenticated user stream.
final authStateProvider = StreamProvider<AppUser?>((ref) {
  final repo = ref.watch(authRepositoryProvider);
  return repo.authStateChanges();
});

/// Real-time UserProfile stream for the currently signed-in traveler.
final userProfileProvider = StreamProvider<UserProfile?>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return Stream<UserProfile?>.value(null);
  final repo = ref.watch(profileRepositoryProvider);
  return repo.watchProfile(user.uid);
});

/// Real-time non-PII public avatar mirror (`user_avatars/{uid}`) so every member's
/// latest Profile Photo propagates live across all screens and collaborator devices.
final userAvatarProvider =
    StreamProvider.family<UserAvatarData?, String>((ref, uid) {
  final trimmed = uid.trim();
  if (trimmed.isEmpty) return Stream<UserAvatarData?>.value(null);
  final repo = ref.watch(profileRepositoryProvider);
  return repo.watchUserAvatar(trimmed);
});

/// Active (non-trashed) trips stream.
final tripsStreamProvider = StreamProvider<List<Trip>>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return Stream<List<Trip>>.value(const []);
  final repo = ref.watch(tripRepositoryProvider);
  return repo.watchTrips(user.uid);
});

/// Trashed trips stream for Profile -> Plan Trash recovery.
final trashedTripsStreamProvider = StreamProvider<List<Trip>>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return Stream<List<Trip>>.value(const []);
  final repo = ref.watch(tripRepositoryProvider);
  return repo.watchTrashedTrips(user.uid);
});

/// Saved folders stream for the Plan Hub spotlight.
final savedFoldersStreamProvider = StreamProvider<List<SavedFolder>>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return Stream<List<SavedFolder>>.value(const []);
  final repo = ref.watch(tripRepositoryProvider);
  return repo.watchSavedFolders(user.uid);
});

/// Single trip stream by ID.
final tripDetailProvider = StreamProvider.family<Trip?, String>((ref, tripId) {
  final repo = ref.watch(tripRepositoryProvider);
  return repo.watchTrip(tripId);
});

/// Ordered stops stream for a trip.
final tripStopsProvider =
    StreamProvider.family<List<TripStop>, String>((ref, tripId) {
  final repo = ref.watch(tripRepositoryProvider);
  return repo.watchStops(tripId);
});

/// Real saved version history snapshots stream for a trip (`trips/{tripId}/versions`).
final tripVersionsProvider =
    StreamProvider.family<List<TripVersionSnapshot>, String>((ref, tripId) {
  final repo = ref.watch(tripRepositoryProvider);
  return repo.watchVersions(tripId);
});

/// Shared Dio API client for Express BFF calls (`/api/v1/*`).
final planoraApiClientProvider = Provider<PlanoraApiClient>(
  (ref) => PlanoraApiClient(),
);

/// Active Geo & Weather repository backed by the live Planora Express BFF.
final geoWeatherRepositoryProvider = Provider<GeoWeatherRepository>((ref) {
  return LiveGeoWeatherRepository(ref.watch(planoraApiClientProvider));
});

/// Active Ask AI repository backed by the live Planora Express BFF (Gemini -> Groq fallback).
final askAiRepositoryProvider = Provider<AskAiRepository>((ref) {
  return LiveAskAiRepository(ref.watch(planoraApiClientProvider));
});

/// Active Phase 4 Advanced AI & Vision repository (Receipt OCR, Photo Translate,
/// Parse Link, Itinerary Judge, and Cloudinary signed uploads).
final phase4ToolsRepositoryProvider = Provider<Phase4ToolsRepository>((ref) {
  return LivePhase4ToolsRepository(ref.watch(planoraApiClientProvider));
});

/// Strictly UID-isolated Ask AI conversation persistence repository.
final aiConversationRepositoryProvider =
    Provider<AiConversationRepository>((ref) {
  return FirestoreAiConversationRepository(FirebaseFirestore.instance);
});

/// Real-time Ask AI conversations bound strictly to the authenticated Firebase UID.
/// Returns an empty list on sign-out or for brand-new users (zero default conversations!).
final aiConversationsStreamProvider = StreamProvider<List<AiConversation>>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return Stream<List<AiConversation>>.value(const []);
  final repo = ref.watch(aiConversationRepositoryProvider);
  return repo.watchConversations(user.uid);
});

/// Optional prefilled prompt passed from Weather Alert -> Ask AI screen.
class PendingAiPromptNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void setPrompt(String? prompt) => state = prompt;
}

final pendingAiPromptProvider =
    NotifierProvider<PendingAiPromptNotifier, String?>(
  PendingAiPromptNotifier.new,
);

/// Existing Trip Plan passed from TripDetailScreen -> AskAiScreen so AI binds
/// a dedicated conversation and reads all existing trip fields without re-asking.
class PendingAiTripContextNotifier extends Notifier<Trip?> {
  @override
  Trip? build() => null;

  void setTrip(Trip? trip) => state = trip;
}

final pendingAiTripContextProvider =
    NotifierProvider<PendingAiTripContextNotifier, Trip?>(
  PendingAiTripContextNotifier.new,
);

/// Weather forecast query key for Plan Daily's Weather Alert card.
typedef WeatherQuery = ({double lat, double lng, String dateYmd});

final dayWeatherProvider =
    FutureProvider.family<DayWeatherForecast?, WeatherQuery>((ref, query) {
  final repo = ref.watch(geoWeatherRepositoryProvider);
  return repo.getWeatherForecast(
    lat: query.lat,
    lng: query.lng,
    dateYmd: query.dateYmd,
  );
});

/// Active Expense repository backed by live Cloud Firestore dual-query sync.
final expenseRepositoryProvider = Provider<ExpenseRepository>((ref) {
  return FirestoreExpenseRepository(FirebaseFirestore.instance);
});

/// Real-time Expense stream for a given trip ID.
/// Merges shared (`group`) trip expenses with ONLY the signed-in user's own
/// private personal expenses (`createdBy == user.uid`).
final tripExpensesProvider =
    StreamProvider.family<List<ExpenseItem>, String>((ref, tripId) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return Stream<List<ExpenseItem>>.value(const []);
  final repo = ref.watch(expenseRepositoryProvider);
  return repo.watchExpenses(tripId, user.uid);
});

/// Selected Trip ID for the Expense Tracker (`/expense`).
/// Automatically populated when opening Expense Tracker from a specific Trip Plan
/// so the user lands directly on that trip's expenses & settings.
class SelectedExpenseTripIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void setTripId(String? tripId) {
    final trimmed = tripId?.trim();
    state = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}

final selectedExpenseTripIdProvider =
    NotifierProvider<SelectedExpenseTripIdNotifier, String?>(
  SelectedExpenseTripIdNotifier.new,
);

/// Active 24h cached Multi-Currency FX Rates repository.
final fxRatesRepositoryProvider = Provider<FxRatesRepository>((ref) {
  return LiveFxRatesRepository(ref.watch(planoraApiClientProvider));
});

/// Cached FX rates bundle for a trip's base currency.
final fxRatesProvider =
    FutureProvider.family<FxRatesBundle, String>((ref, baseCurrency) {
  final repo = ref.watch(fxRatesRepositoryProvider);
  return repo.getRates(baseCurrency);
});

/// Pending collaborative invite token preserved when a signed-out user opens
/// an `/invite/:token` deep link, so sign-in/registration automatically joins the trip.
class PendingInviteTokenNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void setToken(String? token) {
    final trimmed = token?.trim();
    state = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  void clear() => state = null;
}

final pendingInviteTokenProvider =
    NotifierProvider<PendingInviteTokenNotifier, String?>(
  PendingInviteTokenNotifier.new,
);

/// Active 24-hour Collaborative Invite Link repository.
final inviteRepositoryProvider = Provider<InviteRepository>((ref) {
  return LiveInviteRepository(ref.watch(planoraApiClientProvider));
});

/// Canonical authenticated editor identity for Version History records.
typedef VersionActor = ({
  String uid,
  String name,
  String initials,
  String? photoUrl,
});

/// Resolves the ACTUAL currently signed-in user's UID, Display Name, Initials,
/// and Profile Photo strictly from Firebase Auth + `users/{uid}` (never defaults
/// to the Trip Owner!).
Future<VersionActor> resolveVersionActor(
  dynamic ref,
  Trip trip,
) async {
  final authUser =
      ref.read(authStateProvider).value ?? ref.read(authRepositoryProvider).currentUser;
  final uid = (authUser?.uid as String?)?.trim() ?? '';

  UserProfile? profile = ref.read(userProfileProvider).value as UserProfile?;
  if (uid.isNotEmpty && (profile == null || profile.uid != uid)) {
    try {
      profile = await ref.read(profileRepositoryProvider).fetchLatestProfile(uid)
          as UserProfile?;
    } catch (_) {
      // Fallback cleanly to trip member record / auth display name below.
    }
  }

  final member = uid.isNotEmpty ? trip.members[uid] : null;
  final rawName = (profile != null &&
          profile.uid == uid &&
          profile.displayName.trim().isNotEmpty)
      ? profile.displayName.trim()
      : ((member != null && member.name.trim().isNotEmpty)
          ? member.name.trim()
          : ((authUser?.displayName as String?)?.trim().isNotEmpty == true
              ? (authUser!.displayName as String).trim()
              : 'Traveler'));

  String computeInitials(String fullName) {
    final parts = fullName
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'TR';
    if (parts.length == 1) {
      final w = parts.first;
      return w.substring(0, w.length >= 2 ? 2 : 1).toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  final initials = (profile != null && profile.uid == uid)
      ? profile.initials
      : (member?.initials.trim().isNotEmpty == true
          ? member!.initials.trim()
          : computeInitials(rawName));

  final photoUrl = (profile != null && profile.uid == uid && profile.photoUrl != null)
      ? profile.photoUrl
      : member?.photoUrl;

  return (
    uid: uid,
    name: rawName,
    initials: initials,
    photoUrl: photoUrl,
  );
}
