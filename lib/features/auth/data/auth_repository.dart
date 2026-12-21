import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import '../../../firebase_options.dart';

/// Lightweight authenticated user identity independent of Firebase SDK types.
class AppUser {
  const AppUser({
    required this.uid,
    required this.email,
    required this.displayName,
    this.emailVerified = true,
  });

  final String uid;
  final String email;
  final String displayName;
  final bool emailVerified;
}

class AuthFailure implements Exception {
  const AuthFailure(
    this.message, {
    this.code,
    this.requiresEmailVerification = false,
  });
  final String message;
  final String? code;
  final bool requiresEmailVerification;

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

  Future<void> resendVerificationEmail({
    required String email,
    required String password,
  });

  Future<AppUser> signInWithGoogle();

  Future<void> sendPasswordReset(String email);

  Future<void> updateAuthProfile({String? displayName, String? photoUrl});

  Future<void> signOut();
}

/// Production Firebase Authentication implementation (Android, iOS, Flutter Web).
class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository(this._auth);

  final FirebaseAuth _auth;
  Future<void>? _googleInitFuture;

  static final ActionCodeSettings _verificationActionCodeSettings =
      ActionCodeSettings(
    url: 'https://planora-456d0.web.app/auth',
    handleCodeInApp: false,
  );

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
    // Strictly block unverified accounts from entering the authenticated app shell.
    if (user == null || !user.emailVerified) return null;
    return AppUser(
      uid: user.uid,
      email: user.email ?? '',
      displayName: user.displayName?.trim().isNotEmpty == true
          ? user.displayName!.trim()
          : (user.email?.split('@').first ?? 'Traveler'),
      emailVerified: user.emailVerified,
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
      await cred.user?.reload();
      final freshUser = _auth.currentUser ?? cred.user;
      if (freshUser == null) {
        throw const AuthFailure('Unable to sign in. Please try again.');
      }
      if (!freshUser.emailVerified) {
        await _auth.signOut();
        throw const AuthFailure(
          'Please verify your email before signing in.',
          code: 'email-not-verified',
          requiresEmailVerification: true,
        );
      }
      final mapped = _mapUser(freshUser);
      if (mapped == null) {
        throw const AuthFailure('Unable to sign in. Please try again.');
      }
      return mapped;
    } on AuthFailure {
      rethrow;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_friendlyError(e.code), code: e.code);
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
      final createdUser = cred.user;
      if (createdUser == null) {
        throw const AuthFailure('Unable to create account. Please try again.');
      }
      await createdUser.updateDisplayName(displayName.trim());
      try {
        await createdUser.sendEmailVerification(_verificationActionCodeSettings);
        debugPrint(
          '[Auth] Initial verification email accepted by Firebase for uid=${createdUser.uid}',
        );
      } on FirebaseAuthException catch (e) {
        debugPrint(
          '[Auth] Initial sendEmailVerification failed: code=${e.code} message=${e.message}',
        );
        await _auth.signOut();
        throw AuthFailure(
          e.code == 'too-many-requests'
              ? 'Account created, but too many verification emails were requested. Please wait a minute and check your inbox or spam/junk folder.'
              : 'Account created, but we could not send the verification email (${_friendlyError(e.code)}). Please enter your password and tap Resend Verification Email.',
          code: e.code,
          requiresEmailVerification: true,
        );
      } catch (e) {
        debugPrint('[Auth] Initial sendEmailVerification error: $e');
        await _auth.signOut();
        throw const AuthFailure(
          'Account created, but we could not send the verification email. Please check your connection, enter your password, and tap Resend Verification Email.',
          code: 'verification-send-failed',
          requiresEmailVerification: true,
        );
      }
      // Immediately sign out so the user must verify email and manually sign in.
      await _auth.signOut();
      return AppUser(
        uid: createdUser.uid,
        email: createdUser.email ?? email.trim(),
        displayName: displayName.trim(),
        emailVerified: false,
      );
    } on AuthFailure {
      rethrow;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_friendlyError(e.code), code: e.code);
    }
  }

  @override
  Future<void> resendVerificationEmail({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim();
    if (normalizedEmail.isEmpty || password.isEmpty) {
      throw const AuthFailure(
        'Please enter your email and password to resend the verification email.',
        code: 'missing-credentials',
      );
    }

    try {
      final cred = await _auth.signInWithEmailAndPassword(
        email: normalizedEmail,
        password: password,
      );
      await cred.user?.reload();
      final freshUser = _auth.currentUser ?? cred.user;
      if (freshUser == null) {
        throw const AuthFailure(
          'Account not found. Please create an account first.',
          code: 'user-not-found',
        );
      }
      if (freshUser.emailVerified) {
        throw const AuthFailure(
          'Your email is already verified. Please sign in to continue.',
          code: 'already-verified',
        );
      }
      await freshUser.sendEmailVerification(_verificationActionCodeSettings);
      debugPrint(
        '[Auth] Resend verification email accepted by Firebase for uid=${freshUser.uid}',
      );
    } on AuthFailure {
      rethrow;
    } on FirebaseAuthException catch (e) {
      debugPrint(
        '[Auth] resendVerificationEmail failed: code=${e.code} message=${e.message}',
      );
      if (e.code == 'too-many-requests') {
        throw const AuthFailure(
          'Too many verification email requests. Please wait a minute and check your inbox or spam/junk folder before trying again.',
          code: 'too-many-requests',
        );
      }
      throw AuthFailure(_friendlyError(e.code), code: e.code);
    } finally {
      // Never leave an unverified account signed in after attempting resend.
      await _auth.signOut().catchError((_) {});
    }
  }

  Future<User> _authenticateWithGoogleRaw() async {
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
    await cred.user?.reload();
    final freshUser = _auth.currentUser ?? cred.user;
    if (freshUser == null) {
      throw const AuthFailure('Google sign-in was cancelled.');
    }
    return freshUser;
  }

  @override
  Future<AppUser> signInWithGoogle() async {
    try {
      final freshUser = await _authenticateWithGoogleRaw();
      if (!freshUser.emailVerified) {
        try {
          await freshUser.sendEmailVerification(_verificationActionCodeSettings);
        } catch (e) {
          debugPrint('[Auth] Google unverified sendEmailVerification error: $e');
        }
        await signOut();
        throw const AuthFailure(
          'Please verify your email before signing in.',
          code: 'email-not-verified',
          requiresEmailVerification: true,
        );
      }

      final mapped = _mapUser(freshUser);
      if (mapped == null) {
        throw const AuthFailure('Google sign-in was cancelled.');
      }
      return mapped;
    } on AuthFailure {
      rethrow;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_friendlyError(e.code), code: e.code);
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
  Future<void> updateAuthProfile({
    String? displayName,
    String? photoUrl,
  }) async {
    final user = _auth.currentUser;
    if (user == null) return;
    if (displayName != null && displayName.trim().isNotEmpty) {
      await user.updateDisplayName(displayName.trim());
    }
    if (photoUrl != null) {
      final clean = photoUrl.trim();
      await user.updatePhotoURL(clean.isEmpty ? null : clean);
    }
    try {
      await user.reload();
    } catch (_) {
      // Non-fatal if offline/reloading is throttled.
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

  String _friendlyError(String code) => mapFirebaseAuthErrorCode(code);
}

/// Maps Firebase Authentication error codes to clear user-facing English messages
/// while preserving Firebase Email Enumeration Protection (`invalid-credential`).
String mapFirebaseAuthErrorCode(String code) => switch (code) {
      'user-not-found' => 'Account not found. Please create an account first.',
      'wrong-password' => 'Incorrect password. Please try again.',
      'invalid-credential' =>
        'Incorrect email or password. Please check and try again.',
      'invalid-email' => 'Please enter a valid email address.',
      'email-not-verified' => 'Please verify your email before signing in.',
      'network-request-failed' =>
        'Network error. Please check your connection and try again.',
      'expired-action-code' =>
        'This verification link has expired. Please request a new verification email.',
      'invalid-action-code' =>
        'This verification link is invalid or has already been used. Please request a new one.',
      'user-disabled' => 'This account has been disabled.',
      'email-already-in-use' =>
        'An account already exists with this email address.',
      'weak-password' => 'Password must be at least 6 characters long.',
      'too-many-requests' =>
        'Too many attempts. Please wait a moment and try again.',
      'popup-closed-by-user' => 'Sign-in window was closed before completing.',
      _ => 'Authentication failed ($code). Please try again.',
    };

/// Fallback repository used only when Firebase fails to initialize.
class UnconfiguredAuthRepository implements AuthRepository {
  @override
  Stream<AppUser?> authStateChanges() => Stream<AppUser?>.value(null);

  @override
  AppUser? get currentUser => null;

  Never _fail() => throw const AuthFailure(
        'Firebase Authentication is currently unavailable. Please check your connection and restart the app.',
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
  Future<void> resendVerificationEmail({
    required String email,
    required String password,
  }) async =>
      _fail();

  @override
  Future<AppUser> signInWithGoogle() async => _fail();

  @override
  Future<void> sendPasswordReset(String email) async => _fail();

  @override
  Future<void> updateAuthProfile({String? displayName, String? photoUrl}) async {}

  @override
  Future<void> signOut() async {}
}
