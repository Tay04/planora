import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../auth/data/auth_repository.dart';
import '../../plan_hub/data/demo_fixtures.dart';
import '../domain/user_profile.dart';

abstract class ProfileRepository {
  Stream<UserProfile?> watchProfile(String uid);
  Future<UserProfile> ensureProfile(AppUser user);
  Future<void> updateProfile(UserProfile profile);
}

/// Real Cloud Firestore profile repository (`users/{uid}`).
class FirestoreProfileRepository implements ProfileRepository {
  FirestoreProfileRepository(this._firestore);

  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> _doc(String uid) =>
      _firestore.collection('users').doc(uid);

  @override
  Stream<UserProfile?> watchProfile(String uid) {
    return _doc(uid).snapshots().map((snap) {
      final data = snap.data();
      if (!snap.exists || data == null) return null;
      return UserProfile.fromMap(snap.id, data);
    });
  }

  @override
  Future<UserProfile> ensureProfile(AppUser user) async {
    final snap = await _doc(user.uid).get();
    if (snap.exists && snap.data() != null) {
      return UserProfile.fromMap(snap.id, snap.data()!);
    }

    final handleSeed = user.displayName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]'), '');
    final fresh = UserProfile(
      uid: user.uid,
      email: user.email,
      displayName: user.displayName,
      handle: '@${handleSeed.isEmpty ? 'traveler' : handleSeed}',
      homeCity: 'Kuala Lumpur, MY',
      defaultCurrency: 'SGD',
      travelTaste: TravelTaste.empty(),
      stats: TravelStats.zero(),
      updatedAt: DateTime.now(),
    );

    await _doc(user.uid).set(fresh.toMap());
    return fresh;
  }

  @override
  Future<void> updateProfile(UserProfile profile) async {
    await _doc(profile.uid).set(
      profile.copyWith(updatedAt: DateTime.now()).toMap(),
      SetOptions(merge: true),
    );
  }
}

/// Reactive in-memory profile repository for Offline Demo Mode.
class OfflineDemoProfileRepository implements ProfileRepository {
  UserProfile _profile = DemoFixtures.initialProfile();
  final _controller = StreamController<UserProfile?>.broadcast();

  @override
  Stream<UserProfile?> watchProfile(String uid) async* {
    yield _profile;
    yield* _controller.stream;
  }

  @override
  Future<UserProfile> ensureProfile(AppUser user) async => _profile;

  @override
  Future<void> updateProfile(UserProfile profile) async {
    _profile = profile.copyWith(updatedAt: DateTime.now());
    _controller.add(_profile);
  }
}
