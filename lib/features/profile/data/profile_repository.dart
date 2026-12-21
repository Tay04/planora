import 'package:cloud_firestore/cloud_firestore.dart';
import '../../auth/data/auth_repository.dart';
import '../domain/user_profile.dart';

/// Minimal non-PII public avatar record stored in `user_avatars/{uid}` so
/// collaborators receive real-time Profile Photo updates without ever exposing
/// private `users/{uid}` profile fields (email, homeCity, gender, preferences).
class UserAvatarData {
  const UserAvatarData({
    required this.uid,
    required this.displayName,
    required this.initials,
    this.photoUrl,
  });

  final String uid;
  final String displayName;
  final String initials;
  final String? photoUrl;

  factory UserAvatarData.fromProfile(UserProfile profile) => UserAvatarData(
        uid: profile.uid,
        displayName: profile.displayName,
        initials: profile.initials,
        photoUrl: profile.photoUrl,
      );

  factory UserAvatarData.fromMap(String uid, Map<String, dynamic> map) {
    final rawPhoto = (map['photoUrl'] as String?)?.trim();
    final rawName = (map['displayName'] as String?)?.trim() ?? 'Traveler';
    final rawInitials = (map['initials'] as String?)?.trim();
    return UserAvatarData(
      uid: uid,
      displayName: rawName.isEmpty ? 'Traveler' : rawName,
      initials: (rawInitials == null || rawInitials.isEmpty) ? 'TR' : rawInitials,
      photoUrl: (rawPhoto == null || rawPhoto.isEmpty) ? null : rawPhoto,
    );
  }
}

abstract class ProfileRepository {
  Stream<UserProfile?> watchProfile(String uid);
  Stream<UserAvatarData?> watchUserAvatar(String uid);
  Future<UserProfile?> fetchLatestProfile(String uid);
  Future<UserProfile> ensureProfile(AppUser user);
  Future<void> updateProfile(UserProfile profile);
}

/// Real Cloud Firestore profile repository (`users/{uid}`) with automatic
/// non-PII public avatar mirroring (`user_avatars/{uid}`).
class FirestoreProfileRepository implements ProfileRepository {
  FirestoreProfileRepository(this._firestore);

  final FirebaseFirestore _firestore;
  final Map<String, String> _lastSyncedAvatarSig = {};

  DocumentReference<Map<String, dynamic>> _doc(String uid) =>
      _firestore.collection('users').doc(uid);

  DocumentReference<Map<String, dynamic>> _avatarDoc(String uid) =>
      _firestore.collection('user_avatars').doc(uid);

  Future<void> _syncPublicAvatar(UserProfile profile) async {
    final cleanName = profile.displayName.trim().isEmpty
        ? 'Traveler'
        : profile.displayName.trim();
    final cleanInitials =
        profile.initials.trim().isEmpty ? 'TR' : profile.initials.trim();
    final cleanPhoto = profile.photoUrl?.trim();
    final effectivePhoto =
        (cleanPhoto == null || cleanPhoto.isEmpty) ? null : cleanPhoto;
    final sig = '$cleanName|$cleanInitials|${effectivePhoto ?? ""}';
    if (_lastSyncedAvatarSig[profile.uid] == sig) return;
    _lastSyncedAvatarSig[profile.uid] = sig;

    try {
      await _avatarDoc(profile.uid).set({
        'displayName': cleanName.length > 60 ? cleanName.substring(0, 60) : cleanName,
        'initials':
            cleanInitials.length > 4 ? cleanInitials.substring(0, 4) : cleanInitials,
        'photoUrl': effectivePhoto,
        'updatedAt': Timestamp.now(),
      });
    } catch (_) {
      // Best-effort mirror; allow retry on next emission/save.
      _lastSyncedAvatarSig.remove(profile.uid);
    }
  }

  @override
  Stream<UserProfile?> watchProfile(String uid) {
    return _doc(uid).snapshots().map((snap) {
      final data = snap.data();
      if (!snap.exists || data == null) return null;
      final profile = UserProfile.fromMap(snap.id, data);
      // Backfill public avatar mirror automatically for already-uploaded photos.
      _syncPublicAvatar(profile);
      return profile;
    });
  }

  @override
  Stream<UserAvatarData?> watchUserAvatar(String uid) {
    return _avatarDoc(uid).snapshots().map((snap) {
      final data = snap.data();
      if (!snap.exists || data == null) return null;
      return UserAvatarData.fromMap(snap.id, data);
    });
  }

  @override
  Future<UserProfile?> fetchLatestProfile(String uid) async {
    final snap = await _doc(uid).get(const GetOptions(source: Source.serverAndCache));
    final data = snap.data();
    if (!snap.exists || data == null) return null;
    return UserProfile.fromMap(snap.id, data);
  }

  @override
  Future<UserProfile> ensureProfile(AppUser user) async {
    final snap = await _doc(user.uid).get();
    if (snap.exists && snap.data() != null) {
      final existing = UserProfile.fromMap(snap.id, snap.data()!);
      await _syncPublicAvatar(existing);
      return existing;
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
    await _syncPublicAvatar(fresh);
    return fresh;
  }

  @override
  Future<void> updateProfile(UserProfile profile) async {
    final stamped = profile.copyWith(updatedAt: DateTime.now());
    // Full clean document write ensures no stray legacy fields ever fail
    // Firestore Security Rules' `hasOnlyAllowedFields` validator while keeping
    // immutable `email` and all required fields strictly valid.
    await _doc(profile.uid).set(stamped.toMap());
    // Mirror non-PII avatar metadata so collaborators see the new photo live.
    _lastSyncedAvatarSig.remove(profile.uid);
    await _syncPublicAvatar(stamped);
  }
}
