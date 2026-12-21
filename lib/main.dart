import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'app/router.dart';
import 'core/firebase/firebase_bootstrap.dart';
import 'core/theme/planora_colors.dart';
import 'core/theme/planora_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Use clean path URLs (/invite/:token) on Flutter Web so the exact same URL
  // works for Android App Links, iOS Universal Links, and Firebase Hosting Web.
  usePathUrlStrategy();
  await FirebaseBootstrap.initialize();
  runApp(const ProviderScope(child: PlanoraApp()));
}

/// Root widget for Planora (Android, iOS, and Flutter Web).
class PlanoraApp extends ConsumerWidget {
  const PlanoraApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(planoraRouterProvider);

    return MaterialApp.router(
      title: 'Planora — AI Travel Planner',
      debugShowCheckedModeBanner: false,
      theme: PlanoraTheme.light(),
      routerConfig: router,
      builder: (context, child) {
        return LayoutBuilder(
          builder: (context, constraints) {
            // Guard against transient degenerate browser viewports on Windows/Chrome
            // (e.g. 1.4x1.4px frames while minimizing or docking DevTools) so
            // Scaffold/AppBar never throw spurious RenderFlex overflow errors.
            if (constraints.maxWidth < 160 || constraints.maxHeight < 100) {
              return const ColoredBox(color: PlanoraColors.canvas);
            }
            return child ?? const SizedBox.shrink();
          },
        );
      },
    );
  }
}
