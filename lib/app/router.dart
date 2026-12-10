import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/responsive/planora_adaptive_scaffold.dart';
import '../core/utils/deep_link_utils.dart';
import '../features/ask_ai/presentation/ask_ai_screen.dart';
import '../features/auth/presentation/auth_screen.dart';
import '../features/design_system/design_system_showcase_screen.dart';
import '../features/expense_tracker/presentation/expense_screen.dart';
import '../features/expense_tracker/presentation/overall_spending_screen.dart';
import '../features/expense_tracker/presentation/record_book_settings_screen.dart';
import '../features/itinerary/presentation/invite_accept_screen.dart';
import '../features/itinerary/presentation/trip_detail_screen.dart';
import '../features/plan_hub/presentation/new_trip_screen.dart';
import '../features/plan_hub/presentation/plan_screen.dart';
import '../features/profile/presentation/profile_screen.dart';
import '../features/profile/presentation/travel_taste_wizard_screen.dart';
import 'app_providers.dart';

/// Notifier that bridges Riverpod auth state changes into GoRouter's refreshListenable.
class _RouterAuthRefresh extends ChangeNotifier {
  _RouterAuthRefresh(Ref ref) {
    ref.listen(authStateProvider, (previous, next) => notifyListeners());
    ref.listen(offlineDemoModeProvider, (previous, next) => notifyListeners());
  }
}

/// Declarative GoRouter with auth route guard & cross-platform deep-link support
/// (Android App Links, iOS Universal Links, custom `planora://`, and Flutter Web).
final planoraRouterProvider = Provider<GoRouter>((ref) {
  final rootNavigatorKey = GlobalKey<NavigatorState>();
  final refresh = _RouterAuthRefresh(ref);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/plan',
    refreshListenable: refresh,
    redirect: (context, state) {
      final isDemo = ref.read(offlineDemoModeProvider);
      final authState = ref.read(authStateProvider);
      final user = authState.value;
      final isAuthenticated = isDemo || user != null;
      final onAuthRoute = state.matchedLocation == '/auth';
      final onDesignSystem = state.matchedLocation == '/design-system';

      // Extract invite token from any supported deep-link form:
      // /invite/<token>, /#/invite/<token>, or planora://invite/<token>.
      final incomingInviteToken = DeepLinkUtils.extractInviteToken(state.uri);

      if (onDesignSystem) return null;

      if (!isAuthenticated) {
        if (incomingInviteToken != null) {
          // Preserve token across sign-in/registration so the user joins automatically.
          Future.microtask(
            () => ref
                .read(pendingInviteTokenProvider.notifier)
                .setToken(incomingInviteToken),
          );
        }
        return onAuthRoute ? null : '/auth';
      }

      // Normalize custom scheme / hash invite links into canonical `/invite/:token`
      if (incomingInviteToken != null &&
          state.matchedLocation != '/invite/$incomingInviteToken') {
        return '/invite/$incomingInviteToken';
      }

      if (onAuthRoute) {
        final pendingToken = ref.read(pendingInviteTokenProvider);
        if (pendingToken != null && pendingToken.isNotEmpty) {
          Future.microtask(
            () => ref.read(pendingInviteTokenProvider.notifier).clear(),
          );
          return '/invite/$pendingToken';
        }
        return '/plan';
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/auth',
        name: 'auth',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const AuthScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return PlanoraAdaptiveScaffold(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/plan',
                name: 'plan',
                builder: (context, state) => const PlanScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/expense',
                name: 'expense',
                builder: (context, state) => const ExpenseScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/ask-ai',
                name: 'ask-ai',
                builder: (context, state) => const AskAiScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profile',
                name: 'profile',
                builder: (context, state) => const ProfileScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/plan/new',
        name: 'new-trip',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const NewTripScreen(),
      ),
      GoRoute(
        path: '/plan/:tripId',
        name: 'trip-detail',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final tripId = state.pathParameters['tripId']!;
          return TripDetailScreen(tripId: tripId);
        },
      ),
      GoRoute(
        path: '/expense/:tripId/settings',
        name: 'record-book-settings',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final tripId = state.pathParameters['tripId']!;
          return RecordBookSettingsScreen(tripId: tripId);
        },
      ),
      GoRoute(
        path: '/expense/:tripId/overview',
        name: 'overall-spending',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final tripId = state.pathParameters['tripId']!;
          return OverallSpendingScreen(tripId: tripId);
        },
      ),
      GoRoute(
        path: '/profile/travel-taste',
        name: 'travel-taste-wizard',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const TravelTasteWizardScreen(),
      ),
      GoRoute(
        path: '/invite/:token',
        name: 'invite-accept',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final token = state.pathParameters['token'] ?? '';
          return InviteAcceptScreen(token: token);
        },
      ),
      GoRoute(
        path: '/design-system',
        name: 'design-system',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const DesignSystemShowcaseScreen(),
      ),
    ],
  );
});
