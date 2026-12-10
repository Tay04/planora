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

/// Controls the independent client-side Offline Demo Mode.
/// Kept strictly separate from live Firebase mode and backend AI_MOCK_MODE.
class OfflineDemoModeNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;

  void setEnabled(bool enabled) => state = enabled;
}

final offlineDemoModeProvider =
    NotifierProvider<OfflineDemoModeNotifier, bool>(
  OfflineDemoModeNotifier.new,
);

/// Singleton demo repository instances so edits persist while Demo Mode is active.
final _demoAuthRepoProvider = Provider<OfflineDemoAuthRepository>(
  (ref) => OfflineDemoAuthRepository(),
);
final _demoProfileRepoProvider = Provider<OfflineDemoProfileRepository>(
  (ref) => OfflineDemoProfileRepository(),
);
final _demoTripRepoProvider = Provider<OfflineDemoTripRepository>(
  (ref) => OfflineDemoTripRepository(),
);
final _demoAiConvRepoProvider = Provider<OfflineDemoAiConversationRepository>(
  (ref) => OfflineDemoAiConversationRepository(),
);
final _demoExpenseRepoProvider = Provider<OfflineDemoExpenseRepository>(
  (ref) => OfflineDemoExpenseRepository(),
);

/// Active AuthRepository — swaps cleanly between Offline Demo Mode and Firebase Auth.
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final isDemo = ref.watch(offlineDemoModeProvider);
  if (isDemo) return ref.watch(_demoAuthRepoProvider);
  if (FirebaseBootstrap.isReady) {
    return FirebaseAuthRepository(FirebaseAuth.instance);
  }
  return UnconfiguredAuthRepository();
});

/// Active ProfileRepository.
final profileRepositoryProvider = Provider<ProfileRepository>((ref) {
  final isDemo = ref.watch(offlineDemoModeProvider);
  if (isDemo || !FirebaseBootstrap.isReady) {
    return ref.watch(_demoProfileRepoProvider);
  }
  return FirestoreProfileRepository(FirebaseFirestore.instance);
});

/// Active TripRepository.
final tripRepositoryProvider = Provider<TripRepository>((ref) {
  final isDemo = ref.watch(offlineDemoModeProvider);
  if (isDemo || !FirebaseBootstrap.isReady) {
    return ref.watch(_demoTripRepoProvider);
  }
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

/// Shared Dio API client for Express BFF calls (`/api/v1/*`).
final planoraApiClientProvider = Provider<PlanoraApiClient>(
  (ref) => PlanoraApiClient(),
);

/// Active Geo & Weather repository (swaps cleanly between Offline Demo Mode and Live BFF).
final geoWeatherRepositoryProvider = Provider<GeoWeatherRepository>((ref) {
  final isDemo = ref.watch(offlineDemoModeProvider);
  if (isDemo) return OfflineDemoGeoWeatherRepository();
  return LiveGeoWeatherRepository(ref.watch(planoraApiClientProvider));
});

/// Active Ask AI repository (swaps cleanly between Offline Demo Mode and Live BFF).
final askAiRepositoryProvider = Provider<AskAiRepository>((ref) {
  final isDemo = ref.watch(offlineDemoModeProvider);
  if (isDemo) return OfflineDemoAskAiRepository();
  return LiveAskAiRepository(ref.watch(planoraApiClientProvider));
});

/// Active Phase 4 Advanced AI & Vision repository (Receipt OCR, Photo Translate,
/// Parse Link, Itinerary Judge, and Cloudinary signed uploads).
final phase4ToolsRepositoryProvider = Provider<Phase4ToolsRepository>((ref) {
  final isDemo = ref.watch(offlineDemoModeProvider);
  if (isDemo) return OfflineDemoPhase4ToolsRepository();
  return LivePhase4ToolsRepository(ref.watch(planoraApiClientProvider));
});

/// Strictly UID-isolated Ask AI conversation persistence repository.
final aiConversationRepositoryProvider =
    Provider<AiConversationRepository>((ref) {
  final isDemo = ref.watch(offlineDemoModeProvider);
  if (isDemo || !FirebaseBootstrap.isReady) {
    return ref.watch(_demoAiConvRepoProvider);
  }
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

/// Active Expense repository (Firestore dual-query private/group sync vs Offline Demo).
final expenseRepositoryProvider = Provider<ExpenseRepository>((ref) {
  final isDemo = ref.watch(offlineDemoModeProvider);
  if (isDemo || !FirebaseBootstrap.isReady) {
    return ref.watch(_demoExpenseRepoProvider);
  }
  return FirestoreExpenseRepository(FirebaseFirestore.instance);
});

/// Real-time Expense stream for a given trip ID.
/// Honors per-user Privacy Settings (`personalVisibilityByUid`) while keeping
/// Group and Split expenses shared across all trip members.
final tripExpensesProvider =
    StreamProvider.family<List<ExpenseItem>, String>((ref, tripId) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return Stream<List<ExpenseItem>>.value(const []);
  final sharedKey = ref.watch(
    tripDetailProvider(tripId).select((tripAsync) {
      final uids =
          tripAsync.value?.ledgerConfig.sharedPersonalUids.toList() ?? const [];
      uids.sort();
      return uids.join(',');
    }),
  );
  final sharedUids = sharedKey.isEmpty
      ? const <String>{}
      : sharedKey.split(',').toSet();
  final repo = ref.watch(expenseRepositoryProvider);
  return repo.watchExpenses(
    tripId,
    user.uid,
    sharedPersonalUids: sharedUids,
  );
});

/// Active 24h cached Multi-Currency FX Rates repository.
final fxRatesRepositoryProvider = Provider<FxRatesRepository>((ref) {
  final isDemo = ref.watch(offlineDemoModeProvider);
  if (isDemo) return OfflineDemoFxRatesRepository();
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
  final isDemo = ref.watch(offlineDemoModeProvider);
  if (isDemo) return OfflineDemoInviteRepository();
  return LiveInviteRepository(ref.watch(planoraApiClientProvider));
});
