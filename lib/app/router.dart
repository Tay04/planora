import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../core/responsive/planora_adaptive_scaffold.dart';
import '../core/utils/deep_link_utils.dart';
import '../features/ask_ai/presentation/ask_ai_screen.dart';
import '../features/auth/presentation/auth_screen.dart';
import '../features/auth/presentation/welcome_screen.dart';
import '../features/expense_tracker/presentation/expense_screen.dart';
import '../features/expense_tracker/presentation/overall_spending_screen.dart';
import '../features/expense_tracker/presentation/record_book_settings_screen.dart';
import '../features/itinerary/presentation/invite_accept_screen.dart';
import '../features/itinerary/presentation/plan_settings_screen.dart';
import '../features/itinerary/presentation/trip_detail_screen.dart';
import '../features/itinerary/presentation/version_history_screen.dart';
import '../features/plan_hub/presentation/new_trip_screen.dart';
import '../features/plan_hub/presentation/plan_screen.dart';
import '../features/profile/presentation/edit_profile_screen.dart';
import '../features/profile/presentation/plan_trash_screen.dart';
import '../features/profile/presentation/profile_screen.dart';
import '../features/profile/presentation/travel_taste_wizard_screen.dart';
import 'app_providers.dart';

/// Notifier that bridges Riverpod auth state changes into GoRouter's refreshListenable.
class _RouterAuthRefresh extends ChangeNotifier {
  _RouterAuthRefresh(Ref ref) {
    ref.listen(authStateProvider, (previous, next) {
      if (!_disposed) notifyListeners();
    });
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Declarative GoRouter with auth route guard & cross-platform deep-link support
/// (Android App Links, iOS Universal Links, custom `planora://`, and Flutter Web).
final planoraRouterProvider = Provider<GoRouter>((ref) {
  final rootNavigatorKey = GlobalKey<NavigatorState>();
  final refresh = _RouterAuthRefresh(ref);
  var isDisposed = false;

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/plan',
    // Replace rather than push browser history entries on Web so Bottom
    // Navigation and in-app route transitions never build a browser back stack
    // that iOS Safari's left-edge swipe gesture could swipe back through.
    // In-app Back buttons still use GoRouter's internal navigation stack.
    routerNeglect: true,
    refreshListenable: refresh,
    redirect: (context, state) {
      if (isDisposed) return null;
      final authState = ref.read(authStateProvider);
      final user = authState.value;
      final isAuthenticated = user != null;
      final onWelcomeRoute = state.matchedLocation == '/welcome';
      final onAuthRoute = state.matchedLocation == '/auth';

      // Extract invite token from any supported deep-link form:
      // /invite/<token>, /#/invite/<token>, or planora://invite/<token>.
      final incomingInviteToken = DeepLinkUtils.extractInviteToken(state.uri);

      if (!isAuthenticated) {
        if (incomingInviteToken != null) {
          // Preserve token across sign-in/registration so the user joins automatically.
          Future.microtask(() {
            if (!isDisposed) {
              ref
                  .read(pendingInviteTokenProvider.notifier)
                  .setToken(incomingInviteToken);
            }
          });
          return '/auth';
        }
        if (onAuthRoute || onWelcomeRoute) return null;
        final pendingToken = ref.read(pendingInviteTokenProvider);
        if (pendingToken != null && pendingToken.isNotEmpty) {
          return '/auth';
        }
        return '/welcome';
      }

      // Normalize custom scheme / hash invite links into canonical `/invite/:token`
      if (incomingInviteToken != null &&
          state.matchedLocation != '/invite/$incomingInviteToken') {
        return '/invite/$incomingInviteToken';
      }

      if (onAuthRoute || onWelcomeRoute) {
        final pendingToken = ref.read(pendingInviteTokenProvider);
        if (pendingToken != null && pendingToken.isNotEmpty) {
          Future.microtask(() {
            if (!isDisposed) {
              ref.read(pendingInviteTokenProvider.notifier).clear();
            }
          });
          return '/invite/$pendingToken';
        }
        return '/plan';
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/welcome',
        name: 'welcome',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const WelcomeScreen(),
      ),
      GoRoute(
        path: '/auth',
        name: 'auth',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final isSignUp = state.uri.queryParameters['mode'] == 'signup';
          return AuthScreen(initialRegister: isSignUp);
        },
      ),
      StatefulShellRoute(
        builder: (context, state, navigationShell) {
          return PlanoraAdaptiveScaffold(navigationShell: navigationShell);
        },
        navigatorContainerBuilder: (context, navigationShell, children) {
          return _FadeIndexedBranchContainer(
            currentIndex: navigationShell.currentIndex,
            children: children,
          );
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
                builder: (context, state) => ExpenseScreen(
                  initialTripId: state.uri.queryParameters['tripId'],
                ),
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
        path: '/plan/:tripId/settings',
        name: 'plan-settings',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final tripId = state.pathParameters['tripId']!;
          return PlanSettingsScreen(tripId: tripId);
        },
      ),
      GoRoute(
        path: '/plan/:tripId/versions',
        name: 'plan-versions',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) {
          final tripId = state.pathParameters['tripId']!;
          return VersionHistoryScreen(tripId: tripId);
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
        path: '/profile/edit',
        name: 'edit-profile',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const EditProfileScreen(),
      ),
      GoRoute(
        path: '/profile/trash',
        name: 'plan-trash',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const PlanTrashScreen(),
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
    ],
  );

  ref.onDispose(() {
    isDisposed = true;
    refresh.dispose();
    router.dispose();
  });

  return router;
});

/// Preserves every StatefulShellBranch's full widget state and scroll position
/// (never re-initializing pages or re-fetching APIs) while cross-fading cleanly
/// on tab switches and respecting `MediaQuery.disableAnimationsOf(context)`.
class _FadeIndexedBranchContainer extends StatefulWidget {
  const _FadeIndexedBranchContainer({
    required this.currentIndex,
    required this.children,
  });

  final int currentIndex;
  final List<Widget> children;

  @override
  State<_FadeIndexedBranchContainer> createState() =>
      _FadeIndexedBranchContainerState();
}

class _FadeIndexedBranchContainerState
    extends State<_FadeIndexedBranchContainer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeIn;
  late final Animation<double> _fadeOut;
  int? _previousIndex;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
      value: 1.0,
    );
    _fadeIn = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _fadeOut = ReverseAnimation(_fadeIn);
    _controller.addStatusListener(_onStatusChanged);
  }

  void _onStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.completed && _previousIndex != null) {
      if (mounted) {
        setState(() => _previousIndex = null);
      }
    }
  }

  @override
  void didUpdateWidget(covariant _FadeIndexedBranchContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex) {
      final reduceMotion = MediaQuery.disableAnimationsOf(context);
      if (reduceMotion) {
        _previousIndex = null;
        _controller.value = 1.0;
      } else {
        _previousIndex = oldWidget.currentIndex;
        _controller.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onStatusChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeIdx = widget.currentIndex;
    final prevIdx = _previousIndex;
    final isTransitioning = prevIdx != null && _controller.isAnimating;

    return Stack(
      fit: StackFit.expand,
      children: List.generate(widget.children.length, (index) {
        final isCurrent = index == activeIdx;
        final isPrevious = isTransitioning && index == prevIdx;
        final isVisible = isCurrent || isPrevious;

        Widget branch = widget.children[index];
        if (isCurrent) {
          branch = FadeTransition(opacity: _fadeIn, child: branch);
        } else if (isPrevious) {
          branch = FadeTransition(opacity: _fadeOut, child: branch);
        }

        return Offstage(
          offstage: !isVisible,
          child: TickerMode(
            enabled: isCurrent,
            child: IgnorePointer(
              ignoring: !isCurrent,
              child: branch,
            ),
          ),
        );
      }),
    );
  }
}
