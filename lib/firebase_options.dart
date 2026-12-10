// File generated from Firebase CLI apps:sdkconfig for project planora-456d0.
// ignore_for_file: type=lint
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Default [FirebaseOptions] for use with your Firebase apps in `planora-456d0`.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      case TargetPlatform.macOS:
        return ios;
      case TargetPlatform.windows:
        return web;
      case TargetPlatform.linux:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for linux.',
        );
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not supported for this platform.',
        );
    }
  }

  /// Web OAuth 2.0 client ID (client_type 3) used as `serverClientId` on mobile
  /// so Google Sign-In returns a Firebase-verifiable ID token.
  static const String googleServerClientId =
      '108495794172-iqqrmcactoqulct99qhqhlmfuc3djggp.apps.googleusercontent.com';

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyCQXRzKvJXNLown3ErBGPj6_p_ZZekWz98',
    appId: '1:108495794172:web:187d5b51087e5382ca8c79',
    messagingSenderId: '108495794172',
    projectId: 'planora-456d0',
    authDomain: 'planora-456d0.firebaseapp.com',
    storageBucket: 'planora-456d0.firebasestorage.app',
    measurementId: 'G-B7BC658CSW',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyC6DJ__TPAxyssmjs4cpRGdckXqGUsHuXI',
    appId: '1:108495794172:android:0cbe9cbba2885819ca8c79',
    messagingSenderId: '108495794172',
    projectId: 'planora-456d0',
    storageBucket: 'planora-456d0.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyDWAzWnSVo9bPy4XkT-2QWtFxk6FgBHQDo',
    appId: '1:108495794172:ios:39ae92c297fee379ca8c79',
    messagingSenderId: '108495794172',
    projectId: 'planora-456d0',
    storageBucket: 'planora-456d0.firebasestorage.app',
    iosClientId:
        '108495794172-f526e3mq565436jrn3rb4eb58m2ovpf7.apps.googleusercontent.com',
    iosBundleId: 'com.example.planora',
  );
}
