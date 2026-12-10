import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../../../firebase_options.dart';
import '../../plan_hub/data/demo_fixtures.dart';

/// Lightweight authenticated user identity independent of Firebase SDK types.
class AppUser {
  const AppUser({
    required this.uid,
    required this.email,
    required this.displayName,
    this.isDemo = false,
  });

  final String uid;
  final String email;
  final String displayName;
  final bool isDemo;
}

class AuthFailure implements Exception {
  const AuthFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

abstract class AuthRepository {
  Stream<AppUser?> authStateChanges();
  AppUser? get currentUser;

  Future<AppUser> signInWithEmail({
    required String email,
    required String password,
  });

  Future<AppUser> registerWithEmail({
    required String displayName,
    required String email,
    required String password,
  });

  Future<AppUser> signInWithGoogle();

  Future<void> sendPasswordReset(String email);

  Future<void> signOut();
}

/// Production Firebase Authentication implementation (Android, iOS, Flutter Web).
class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository(this._auth);

  final FirebaseAuth _auth;
  Future<void>? _googleInitFuture;

  /// Ensures google_sign_in 7.2+ is initialized once on mobile platforms only.
  /// On Web, we skip GoogleSignIn.initialize() completely and use FirebaseAuth
  /// signInWithPopup to avoid DWDS hangs and logout crashes.
  Future<void> _ensureGoogleSignInInitialized() {
    if (kIsWeb) return Future<void>.value();
    return _googleInitFuture ??= GoogleSignIn.instance.initialize(
      serverClientId: DefaultFirebaseOptions.googleServerClientId,
    );
  }

  AppUser? _mapUser(User? user) {
    if (user == null) return null;
    return AppUser(
      uid: user.uid,
      email: user.email ?? '',
      displayName: user.displayName?.trim().isNotEmpty == true
          ? user.displayName!.trim()
          : (user.email?.split('@').first ?? 'Traveler'),
    );
  }

  @override
  Stream<AppUser?> authStateChanges() =>
      _auth.authStateChanges().map(_mapUser);

  @override
  AppUser? get currentUser => _mapUser(_auth.currentUser);

  @override
  Future<AppUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final cred = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final mapped = _mapUser(cred.user);
      if (mapped == null) {
        throw const AuthFailure('Unable to sign in. Please try again.');
      }
      return mapped;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_friendlyError(e.code));
    }
  }

  @override
  Future<AppUser> registerWithEmail({
    required String displayName,
    required String email,
    required String password,
  }) async {
    try {
      final cred = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      await cred.user?.updateDisplayName(displayName.trim());
      await cred.user?.reload();
      final mapped = _mapUser(_auth.currentUser ?? cred.user);
      if (mapped == null) {
        throw const AuthFailure('Account created, please sign in.');
      }
      return mapped;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_friendlyError(e.code));
    }
  }

  @override
  Future<AppUser> signInWithGoogle() async {
    try {
      final UserCredential cred;
      if (kIsWeb) {
        // Web uses Firebase Auth popup to avoid google_sign_in Web client-id hangs.
        final provider = GoogleAuthProvider();
        cred = await _auth.signInWithPopup(provider);
      } else {
        // Android & iOS use google_sign_in 7.2+ authenticate() -> Firebase credential.
        await _ensureGoogleSignInInitialized();
        final GoogleSignInAccount googleUser =
            await GoogleSignIn.instance.authenticate();
        final GoogleSignInAuthentication googleAuth = googleUser.authentication;
        final idToken = googleAuth.idToken;
        if (idToken == null || idToken.isEmpty) {
          throw const AuthFailure(
            'Google sign-in did not return an identity token. Please try again.',
          );
        }
        final credential = GoogleAuthProvider.credential(idToken: idToken);
        cred = await _auth.signInWithCredential(credential);
      }
      final mapped = _mapUser(cred.user);
      if (mapped == null) {
        throw const AuthFailure('Google sign-in was cancelled.');
      }
      return mapped;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_friendlyError(e.code));
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw const AuthFailure('Google sign-in was cancelled.');
      }
      throw AuthFailure(
        'Google sign-in failed (${e.code.name}). Please check your Google Play / SHA-1 setup and try again.',
      );
    }
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_friendlyError(e.code));
    }
  }

  @override
  Future<void> signOut() async {
    if (!kIsWeb && _googleInitFuture != null) {
      try {
        await _googleInitFuture;
        await GoogleSignIn.instance.signOut();
      } catch (_) {
        // Ignore if user signed in with email/password instead of Google.
      }
    }
    await _auth.signOut();
  }

  String _friendlyError(String code) => switch (code) {
        'invalid-email' => 'Please enter a valid email address.',
        'user-disabled' => 'This account has been disabled.',
        'user-not-found' ||
        'wrong-password' ||
        'invalid-credential' =>
          'Incorrect email or password. Please check and try again.',
        'email-already-in-use' =>
          'An account already exists with this email address.',
        'weak-password' => 'Password must be at least 6 characters long.',
        'too-many-requests' =>
          'Too many attempts. Please wait a moment and try again.',
        'popup-closed-by-user' => 'Sign-in window was closed before completing.',
        _ => 'Authentication failed ($code). Please try again.',
      };
}

/// Fallback repository used only when Firebase has not been linked yet (non-demo mode).
class UnconfiguredAuthRepository implements AuthRepository {
  @override
  Stream<AppUser?> authStateChanges() => Stream<AppUser?>.value(null);

  @override
  AppUser? get currentUser => null;

  Never _fail() => throw const AuthFailure(
        'Firebase is not configured yet. Run "flutterfire configure" or tap "Continue in Offline Demo Mode".',
      );

  @override
  Future<AppUser> signInWithEmail({
    required String email,
    required String password,
  }) async =>
      _fail();

  @override
  Future<AppUser> registerWithEmail({
    required String displayName,
    required String email,
    required String password,
  }) async =>
      _fail();

  @override
  Future<AppUser> signInWithGoogle() async => _fail();

  @override
  Future<void> sendPasswordReset(String email) async => _fail();

  @override
  Future<void> signOut() async {}
}

/// Offline Demo Mode authentication repository (independent Capstone failsafe).
class OfflineDemoAuthRepository implements AuthRepository {
  OfflineDemoAuthRepository() {
    _current = _demoUser;
  }

  static const AppUser _demoUser = AppUser(
    uid: DemoFixtures.demoUid,
    email: 'maya.lin@planora.demo',
    displayName: 'Maya Lin',
    isDemo: true,
  );

  AppUser? _current;
  final _controller = StreamController<AppUser?>.broadcast();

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
    _current = _demoUser;
    _controller.add(_current);
    return _demoUser;
  }

  @override
  Future<AppUser> registerWithEmail({
    required String displayName,
    required String email,
    required String password,
  }) async {
    _current = AppUser(
      uid: DemoFixtures.demoUid,
      email: email.trim().isEmpty ? _demoUser.email : email.trim(),
      displayName: displayName.trim().isEmpty ? _demoUser.displayName : displayName.trim(),
      isDemo: true,
    );
    _controller.add(_current);
    return _current!;
  }

  @override
  Future<AppUser> signInWithGoogle() async {
    _current = _demoUser;
    _controller.add(_current);
    return _demoUser;
  }

  @override
  Future<void> sendPasswordReset(String email) async {}

  @override
  Future<void> signOut() async {
    _current = null;
    _controller.add(null);
  }
}
