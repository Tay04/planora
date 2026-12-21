import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import '../../firebase_options.dart';

/// Handles safe, cross-platform Firebase initialization (Android, iOS, Web).
///
/// Initialization order:
/// 1. Optional runtime `--dart-define=FIREBASE_API_KEY=...` override (for CI).
/// 2. Generated `DefaultFirebaseOptions.currentPlatform` for project `planora-456d0`.
/// 3. Optional local Firebase Emulator Suite (`--dart-define=USE_FIREBASE_EMULATOR=true`).
class FirebaseBootstrap {
  FirebaseBootstrap._();

  static bool _initialized = false;
  static String? _statusMessage;

  static bool get isReady => _initialized;
  static String? get statusMessage => _statusMessage;

  static const String _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const String _appId = String.fromEnvironment('FIREBASE_APP_ID');
  static const String _messagingSenderId =
      String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
  static const String _projectId =
      String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const String _authDomain =
      String.fromEnvironment('FIREBASE_AUTH_DOMAIN');
  static const bool _useEmulator =
      bool.fromEnvironment('USE_FIREBASE_EMULATOR', defaultValue: false);

  static Future<bool> initialize() async {
    if (_initialized) return true;

    try {
      if (Firebase.apps.isNotEmpty) {
        _initialized = true;
      } else if (_apiKey.isNotEmpty && _appId.isNotEmpty && _projectId.isNotEmpty) {
        await Firebase.initializeApp(
          options: FirebaseOptions(
            apiKey: _apiKey,
            appId: _appId,
            messagingSenderId: _messagingSenderId,
            projectId: _projectId,
            authDomain: _authDomain.isEmpty ? null : _authDomain,
          ),
        );
        _initialized = true;
      } else {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
        _initialized = true;
      }

      if (_useEmulator && _initialized) {
        final host = defaultTargetPlatform == TargetPlatform.android && !kIsWeb
            ? '10.0.2.2'
            : '127.0.0.1';
        await FirebaseAuth.instance.useAuthEmulator(host, 9099);
        FirebaseFirestore.instance.useFirestoreEmulator(host, 8080);
        _statusMessage = 'Connected to local Firebase Emulator Suite ($host).';
      } else {
        _statusMessage = 'Connected to Firebase project planora-456d0.';
      }

      // Enable offline persistence for mobile & web multi-tab sync.
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      );

      return _initialized;
    } catch (e) {
      _initialized = false;
      _statusMessage =
          'Firebase initialization failed. Please check your network connection and restart the app.';
      debugPrint('[Planora FirebaseBootstrap] Skipped live init: $e');
      return false;
    }
  }
}
