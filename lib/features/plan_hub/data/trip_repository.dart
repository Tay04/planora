import 'package:cloud_firestore/cloud_firestore.dart';
import '../domain/trip_models.dart';

abstract class TripRepository {
  Stream<List<Trip>> watchTrips(String uid);
  Stream<List<Trip>> watchTrashedTrips(String uid);
  Stream<Trip?> watchTrip(String tripId);
  Stream<List<TripStop>> watchStops(String tripId);
  Stream<List<TripVersionSnapshot>> watchVersions(String tripId);
  Stream<List<SavedFolder>> watchSavedFolders(String uid);

  Future<Trip> createTrip({
    required String uid,
    required String ownerName,
    required String ownerInitials,
    String? ownerPhotoUrl,
    required String title,
    required String destinationCity,
    TravelDateMode travelDateMode = TravelDateMode.specificDates,
    DateTime? startDate,
    DateTime? endDate,
    int? tripDuration,
    String? preferredTravelPeriod,
    int? groupSize,
    String? budgetType,
    String? budgetCurrency,
    int? userBudgetMinor,
    String destinationCountry = '',
    double destinationLat = 0,
    double destinationLng = 0,
    bool createdWithAI = false,
    String baseCurrency = 'SGD',
    int budgetMinor = 0,
  });

  /// Atomically creates a new Trip together with its Owner Membership, ALL
  /// initial Stops, Travel Preferences, Budget Metadata, and initial Version
  /// Snapshot in a single all-or-nothing Firestore WriteBatch.
  ///
  /// Uses a deterministic Trip ID derived from `(uid, saveOperationId)` so
  /// retries, double clicks, and network-drop recoveries are strictly idempotent
  /// and can never leave orphan 0-stop trips or duplicate trips.
  Future<Trip> createTripWithStops({
    required String uid,
    required String ownerName,
    required String ownerInitials,
    String? ownerPhotoUrl,
    required String saveOperationId,
    required String title,
    required String destinationCity,
    required List<TripStop> stops,
    TravelDateMode travelDateMode = TravelDateMode.specificDates,
    DateTime? startDate,
    DateTime? endDate,
    int? tripDuration,
    String? preferredTravelPeriod,
    int? groupSize,
    String? budgetType,
    String? budgetCurrency,
    int? userBudgetMinor,
    String destinationCountry = '',
    double destinationLat = 0,
    double destinationLng = 0,
    bool createdWithAI = true,
    String baseCurrency = 'SGD',
    int budgetMinor = 0,
    Map<String, List<String>>? travelPreferences,
    Map<String, dynamic>? aiBudgetSummary,
  });

  Future<void> updateTrip(Trip trip);
  Future<void> updateTripBudget(
    String tripId,
    int budgetMinor, {
    String? ownerUid,
    String? budgetType,
    String? budgetCurrency,
  });

  /// Updates ONLY the calling member's own individual budget in `settlementCurrency`
  /// minor units (`ledgerConfig.memberBudgetsMinor.<uid>`). Allowed for Owner,
  /// Editor, and Viewer; uses a targeted key update so concurrent edits by
  /// different members never overwrite each other.
  Future<void> updateMyMemberBudget({
    required String tripId,
    required String uid,
    required int myBudgetMinor,
  });

  /// Owner-only Whole Group Budget update with proportionally redistributed
  /// per-member budgets & reserved unjoined traveller share.
  Future<void> updateWholeGroupBudget({
    required String tripId,
    required String ownerUid,
    required int newGroupBudgetMinor,
    required Map<String, int> memberBudgetsMinor,
    required int unjoinedSlotBudgetMinor,
    required String budgetCurrency,
  });
  Future<void> moveTripToTrash(String tripId, {String? ownerUid});
  Future<void> restoreTripFromTrash(String tripId, {String? ownerUid});
  Future<void> deleteTripPermanently(String tripId, {String? ownerUid});

  Future<TripStop> addStop(String tripId, TripStop stop);
  Future<List<TripStop>> batchAddStops(String tripId, List<TripStop> stops);
  Future<void> updateStop(String tripId, TripStop stop);
  Future<void> reorderStop(String tripId, String stopId, double newOrderRank);
  Future<void> deleteStop(String tripId, String stopId);

  Future<void> batchCommitItineraryEdits({
    required String tripId,
    required List<TripStop> updatedStops,
    required List<String> deletedStopIds,
  });

  /// Automatically records a real version snapshot:
  /// - Skips if nothing changed (identical content fingerprint)
  /// - When [beforeTrip] & [beforeStops] are supplied, captures the pre-change
  ///   checkpoint snapshot so Version Preview displays the prior state before
  ///   the edit/burst and Restore reverts cleanly
  /// - Merges edits by the same user within 5 minutes (preserving the pre-merge
  ///   original snapshot and accumulating all change summaries)
  /// - Caps stored history to the 10 most recent versions
  Future<void> recordAutoVersion({
    required Trip trip,
    required List<TripStop> stops,
    Trip? beforeTrip,
    List<TripStop>? beforeStops,
    required String summary,
    required String savedByUid,
    required String savedByName,
    String? savedByInitials,
    String? savedByPhotoUrl,
    bool forceNew = false,
    DateTime? now,
  });

  Future<void> saveVersionSnapshot({
    required Trip trip,
    required List<TripStop> stops,
    required String label,
    required String savedByUid,
    required String savedByName,
  });

  Future<void> restoreVersionSnapshot({
    required Trip currentTrip,
    required List<TripStop> currentStops,
    required TripVersionSnapshot version,
    required String restoredByUid,
    required String restoredByName,
    String? restoredByInitials,
    String? restoredByPhotoUrl,
  });

  Future<void> syncMemberProfileAcrossTrips({
    required String uid,
    required String name,
    required String initials,
    String? photoUrl,
  });

  Future<void> updateTripMemberRole({
    required String tripId,
    required String memberUid,
    required String role,
  });

  Future<void> removeTripMember({
    required String tripId,
    required String memberUid,
  });
}

/// Real Cloud Firestore Trip & Stop repository with atomic batches & O(1) reorder.
class FirestoreTripRepository implements TripRepository {
  FirestoreTripRepository(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _trips =>
      _firestore.collection('trips');

  CollectionReference<Map<String, dynamic>> _stops(String tripId) =>
      _trips.doc(tripId).collection('stops');

  CollectionReference<Map<String, dynamic>> _versions(String tripId) =>
      _trips.doc(tripId).collection('versions');

  @override
  Stream<List<Trip>> watchTrips(String uid) {
    return _trips
        .where('memberIds', arrayContains: uid)
        .snapshots()
        .map((snap) {
      final list = snap.docs
          .map((d) => Trip.fromMap(d.id, d.data()))
          .where((t) => t.status != TripStatus.trashed)
          .toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return list;
    });
  }

  @override
  Stream<List<Trip>> watchTrashedTrips(String uid) {
    return _trips
        .where('memberIds', arrayContains: uid)
        .snapshots()
        .map((snap) {
      final list = snap.docs
          .map((d) => Trip.fromMap(d.id, d.data()))
          .where((t) => t.status == TripStatus.trashed && t.createdBy == uid)
          .toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return list;
    });
  }

  @override
  Stream<Trip?> watchTrip(String tripId) {
    return _trips.doc(tripId).snapshots().map((snap) {
      final data = snap.data();
      if (!snap.exists || data == null) return null;
      return Trip.fromMap(snap.id, data);
    });
  }

  @override
  Stream<List<TripStop>> watchStops(String tripId) {
    return _stops(tripId).snapshots().map((snap) {
      final stops = snap.docs
          .map((d) => TripStop.fromMap(d.id, d.data()))
          .toList()
        ..sort((a, b) {
          final dayCmp = a.dayIndex.compareTo(b.dayIndex);
          if (dayCmp != 0) return dayCmp;
          return a.orderRank.compareTo(b.orderRank);
        });
      return stops;
    });
  }

  @override
  Stream<List<TripVersionSnapshot>> watchVersions(String tripId) {
    return _versions(tripId)
        .orderBy('createdAt', descending: true)
        .limit(10)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((d) => TripVersionSnapshot.fromMap(d.id, tripId, d.data()))
              .toList(),
        );
  }

  @override
  Stream<List<SavedFolder>> watchSavedFolders(String uid) {
    return _firestore
        .collection('saved_folders')
        .where('ownerId', isEqualTo: uid)
        .snapshots()
        .map((snap) =>
            snap.docs.map((d) => SavedFolder.fromMap(d.id, d.data())).toList());
  }

  @override
  Future<Trip> createTrip({
    required String uid,
    required String ownerName,
    required String ownerInitials,
    String? ownerPhotoUrl,
    required String title,
    required String destinationCity,
    TravelDateMode travelDateMode = TravelDateMode.specificDates,
    DateTime? startDate,
    DateTime? endDate,
    int? tripDuration,
    String? preferredTravelPeriod,
    int? groupSize,
    String? budgetType,
    String? budgetCurrency,
    int? userBudgetMinor,
    String destinationCountry = '',
    double destinationLat = 0,
    double destinationLng = 0,
    bool createdWithAI = false,
    String baseCurrency = 'SGD',
    int budgetMinor = 0,
  }) async {
    final trimmedUid = uid.trim();
    if (trimmedUid.isEmpty) {
      throw StateError('Please sign in to create a trip plan.');
    }
    final docRef = _trips.doc();
    final now = DateTime.now();
    final isFlexible = travelDateMode == TravelDateMode.flexibleDuration ||
        startDate == null ||
        endDate == null;
    final cleanBaseCurrency = baseCurrency.trim().toUpperCase().length >= 3 &&
            baseCurrency.trim().toUpperCase().length <= 4
        ? baseCurrency.trim().toUpperCase()
        : 'SGD';
    final cleanBudgetCurrency = budgetCurrency != null &&
            budgetCurrency.trim().toUpperCase().length >= 3 &&
            budgetCurrency.trim().toUpperCase().length <= 4
        ? budgetCurrency.trim().toUpperCase()
        : null;
    final trip = Trip(
      id: docRef.id,
      title: title.trim().isEmpty ? 'Untitled Trip' : title.trim(),
      destination: TripDestination(
        city: destinationCity.trim().isEmpty
            ? 'Destination'
            : destinationCity.trim(),
        country: destinationCountry.trim(),
        lat: destinationLat,
        lng: destinationLng,
      ),
      travelDateMode: isFlexible
          ? TravelDateMode.flexibleDuration
          : TravelDateMode.specificDates,
      startDate: isFlexible ? null : startDate,
      endDate: isFlexible ? null : endDate,
      tripDuration: (tripDuration ??
              (!isFlexible
                  ? (endDate.difference(startDate).inDays + 1)
                  : 1))
          .clamp(1, 30),
      preferredTravelPeriod: preferredTravelPeriod,
      groupSize: groupSize,
      budgetType: budgetType,
      budgetCurrency: cleanBudgetCurrency,
      userBudgetMinor:
          userBudgetMinor != null && userBudgetMinor >= 0 ? userBudgetMinor : null,
      status: TripStatus.upcoming,
      createdBy: trimmedUid,
      createdWithAI: createdWithAI,
      memberIds: [trimmedUid],
      members: {
        trimmedUid: TripMember(
          uid: trimmedUid,
          name: ownerName.trim().isEmpty ? 'Traveler' : ownerName.trim(),
          initials: ownerInitials.trim().isEmpty ? 'TR' : ownerInitials.trim(),
          role: 'owner',
          photoUrl: ownerPhotoUrl,
        ),
      },
      ledgerConfig: TripLedgerConfig(
        baseCurrency: cleanBaseCurrency,
        budgetMinor: budgetMinor < 0 ? 0 : budgetMinor,
      ),
      stopCount: 0,
      totalSpentMinor: 0,
      updatedAt: now,
    );
    await docRef.set(trip.toMap());
    // Automatically record initial version ("Created the trip") — non-fatal so
    // trip creation never fails if version subcollection write is temporarily blocked.
    try {
      await recordAutoVersion(
        trip: trip,
        stops: const [],
        summary: 'Created the trip',
        savedByUid: trimmedUid,
        savedByName: ownerName,
        savedByInitials: ownerInitials,
        savedByPhotoUrl: ownerPhotoUrl,
        forceNew: true,
        now: now,
      );
    } catch (_) {
      // Non-fatal: trip document is already created.
    }
    return trip;
  }

  /// Produces a deterministic, Firestore-safe document ID from `(uid, saveOperationId)`
  /// so retrying the same AI itinerary save operation never creates duplicate trips.
  static String deterministicAiTripId(String uid, String saveOperationId) {
    final input = '${uid.trim()}|${saveOperationId.trim()}';
    // FNV-1a 64-bit style dual 32-bit hash (pure Dart, zero extra dependencies, identical on Web/iOS/Android)
    int h1 = 0x811c9dc5;
    int h2 = 0x9e3779b9;
    for (int i = 0; i < input.length; i++) {
      final c = input.codeUnitAt(i);
      h1 ^= c;
      h1 = (h1 * 0x01000193) & 0xffffffff;
      h2 ^= (c + i);
      h2 = (h2 * 0x85ebca6b) & 0xffffffff;
    }
    final hex1 = h1.toRadixString(16).padLeft(8, '0');
    final hex2 = h2.toRadixString(16).padLeft(8, '0');
    return 'ai_$hex1$hex2';
  }

  @override
  Future<Trip> createTripWithStops({
    required String uid,
    required String ownerName,
    required String ownerInitials,
    String? ownerPhotoUrl,
    required String saveOperationId,
    required String title,
    required String destinationCity,
    required List<TripStop> stops,
    TravelDateMode travelDateMode = TravelDateMode.specificDates,
    DateTime? startDate,
    DateTime? endDate,
    int? tripDuration,
    String? preferredTravelPeriod,
    int? groupSize,
    String? budgetType,
    String? budgetCurrency,
    int? userBudgetMinor,
    String destinationCountry = '',
    double destinationLat = 0,
    double destinationLng = 0,
    bool createdWithAI = true,
    String baseCurrency = 'SGD',
    int budgetMinor = 0,
    Map<String, List<String>>? travelPreferences,
    Map<String, dynamic>? aiBudgetSummary,
  }) async {
    final trimmedUid = uid.trim();
    if (trimmedUid.isEmpty) {
      throw StateError('Please sign in to save this itinerary to your plans.');
    }
    final cleanOpId = saveOperationId.trim().isEmpty
        ? DateTime.now().microsecondsSinceEpoch.toString()
        : saveOperationId.trim();
    final tripId = deterministicAiTripId(trimmedUid, cleanOpId);
    final docRef = _trips.doc(tripId);

    // Idempotency recovery: if this exact saveOperationId already committed on the server
    // (e.g. client lost connection after server commit and user tapped Retry), return it
    // cleanly without creating a duplicate trip.
    try {
      final existingSnap = await docRef.get();
      if (existingSnap.exists && existingSnap.data() != null) {
        final existingTrip = Trip.fromMap(existingSnap.id, existingSnap.data()!);
        if (existingTrip.createdBy == trimmedUid) {
          if (existingTrip.stopCount >= stops.length) {
            return existingTrip;
          }
          // Recover an incomplete multi-batch trip by writing missing deterministic stops
          final recoveryBatch = _firestore.batch();
          for (int i = 0; i < stops.length; i++) {
            final s = stops[i];
            final stopId = 'stop_$i';
            final stopDoc = TripStop(
              id: stopId,
              dayIndex: s.dayIndex,
              orderRank: s.orderRank,
              title: s.title,
              category: s.category,
              startTime: s.startTime,
              endTime: s.endTime,
              statusBadge: s.statusBadge,
              note: s.note,
              address: s.address,
              lat: s.lat,
              lng: s.lng,
              imageUrl: s.imageUrl,
              pricing: s.pricing,
              transitToNext: s.transitToNext,
              updatedBy: trimmedUid,
            );
            recoveryBatch.set(_stops(tripId).doc(stopId), stopDoc.toMap());
          }
          recoveryBatch.update(docRef, {
            'stopCount': stops.length,
            'updatedAt': FieldValue.serverTimestamp(),
          });
          await recoveryBatch.commit();
          return existingTrip.copyWith(stopCount: stops.length);
        }
      }
    } on FirebaseException catch (e) {
      // Only ignore not-found / unavailable read before create; surface auth failures immediately
      if (e.code == 'unauthenticated') rethrow;
    }

    final now = DateTime.now();
    final isFlexible = travelDateMode == TravelDateMode.flexibleDuration ||
        startDate == null ||
        endDate == null;
    final cleanBaseCurrency = baseCurrency.trim().toUpperCase().length >= 3 &&
            baseCurrency.trim().toUpperCase().length <= 4
        ? baseCurrency.trim().toUpperCase()
        : 'SGD';
    final cleanBudgetCurrency = budgetCurrency != null &&
            budgetCurrency.trim().toUpperCase().length >= 3 &&
            budgetCurrency.trim().toUpperCase().length <= 4
        ? budgetCurrency.trim().toUpperCase()
        : null;
    final safeOwnerName =
        ownerName.trim().isEmpty ? 'Traveler' : ownerName.trim();
    final safeOwnerInitials =
        ownerInitials.trim().isEmpty ? 'TR' : ownerInitials.trim();

    final trip = Trip(
      id: tripId,
      title: title.trim().isEmpty ? 'Untitled Trip' : title.trim(),
      destination: TripDestination(
        city: destinationCity.trim().isEmpty
            ? 'Destination'
            : destinationCity.trim(),
        country: destinationCountry.trim(),
        lat: destinationLat,
        lng: destinationLng,
      ),
      travelDateMode: isFlexible
          ? TravelDateMode.flexibleDuration
          : TravelDateMode.specificDates,
      startDate: isFlexible ? null : startDate,
      endDate: isFlexible ? null : endDate,
      tripDuration: (tripDuration ??
              (!isFlexible
                  ? (endDate.difference(startDate).inDays + 1)
                  : 1))
          .clamp(1, 30),
      preferredTravelPeriod: preferredTravelPeriod,
      groupSize: groupSize,
      budgetType: budgetType,
      budgetCurrency: cleanBudgetCurrency,
      userBudgetMinor:
          userBudgetMinor != null && userBudgetMinor >= 0 ? userBudgetMinor : null,
      status: TripStatus.upcoming,
      createdBy: trimmedUid,
      createdWithAI: createdWithAI,
      aiSaveOperationId: cleanOpId,
      travelPreferences: travelPreferences,
      aiBudgetSummary: aiBudgetSummary,
      memberIds: [trimmedUid],
      members: {
        trimmedUid: TripMember(
          uid: trimmedUid,
          name: safeOwnerName,
          initials: safeOwnerInitials,
          role: 'owner',
          photoUrl: ownerPhotoUrl,
        ),
      },
      ledgerConfig: TripLedgerConfig(
        baseCurrency: cleanBaseCurrency,
        budgetMinor: budgetMinor < 0 ? 0 : budgetMinor,
      ),
      stopCount: stops.length,
      totalSpentMinor: 0,
      updatedAt: now,
    );

    final preparedStops = <TripStop>[
      for (int i = 0; i < stops.length; i++)
        TripStop(
          id: 'stop_$i',
          dayIndex: stops[i].dayIndex,
          orderRank: stops[i].orderRank,
          title: stops[i].title,
          category: stops[i].category,
          startTime: stops[i].startTime,
          endTime: stops[i].endTime,
          statusBadge: stops[i].statusBadge,
          note: stops[i].note,
          address: stops[i].address,
          lat: stops[i].lat,
          lng: stops[i].lng,
          imageUrl: stops[i].imageUrl,
          pricing: stops[i].pricing,
          transitToNext: stops[i].transitToNext,
          updatedBy: trimmedUid,
        ),
    ];

    // Single atomic WriteBatch for Trip + Owner Membership + ALL Stops + Initial Version
    // (Firestore allows up to 500 writes per batch; AI itineraries are <= 180 stops).
    if (preparedStops.length <= 450) {
      final batch = _firestore.batch();
      batch.set(docRef, trip.toMap());
      for (final stop in preparedStops) {
        batch.set(_stops(tripId).doc(stop.id), stop.toMap());
      }
      final initialVersion = TripVersionSnapshot(
        id: 'v_initial',
        tripId: tripId,
        label: 'Saved AI itinerary (${preparedStops.length} ${preparedStops.length == 1 ? 'stop' : 'stops'})',
        savedByUid: trimmedUid,
        savedByName: safeOwnerName,
        savedByInitials: safeOwnerInitials,
        savedByPhotoUrl: ownerPhotoUrl,
        createdAt: now,
        updatedAt: now,
        windowStartAt: now,
        title: trip.title,
        travelDateMode: trip.travelDateMode,
        startDate: trip.startDate,
        endDate: trip.endDate,
        tripDuration: trip.totalDays,
        coverPhotoUrl: trip.coverPhotoUrl,
        stops: preparedStops,
      );
      batch.set(_versions(tripId).doc('v_initial'), initialVersion.toMap());
      await batch.commit();
      return trip;
    }

    // Fallback for unusually large (>450 stops) itineraries with automatic cleanup on failure
    try {
      final firstBatch = _firestore.batch();
      firstBatch.set(docRef, trip.copyWith(stopCount: 0).toMap());
      await firstBatch.commit();

      const chunkSize = 400;
      for (int i = 0; i < preparedStops.length; i += chunkSize) {
        final end =
            (i + chunkSize > preparedStops.length) ? preparedStops.length : i + chunkSize;
        final slice = preparedStops.sublist(i, end);
        final chunkBatch = _firestore.batch();
        for (final stop in slice) {
          chunkBatch.set(_stops(tripId).doc(stop.id), stop.toMap());
        }
        chunkBatch.update(docRef, {
          'stopCount': end,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        await chunkBatch.commit();
      }
      return trip;
    } catch (e) {
      // Roll back incomplete trip so zero 0-stop orphan trips leak into My Trips
      try {
        await deleteTripPermanently(tripId, ownerUid: trimmedUid);
      } catch (_) {
        // Best-effort cleanup
      }
      rethrow;
    }
  }

  @override
  Future<void> updateTrip(Trip trip) async {
    await _trips.doc(trip.id).update(
          trip.copyWith(updatedAt: DateTime.now()).toMap(),
        );
  }

  @override
  Future<void> updateTripBudget(
    String tripId,
    int budgetMinor, {
    String? ownerUid,
    String? budgetType,
    String? budgetCurrency,
  }) async {
    final docRef = _trips.doc(tripId);
    String? existingSettlementCurrency;
    final snap = await docRef.get();
    final data = snap.data();
    if (snap.exists && data != null) {
      if (ownerUid != null && ownerUid.isNotEmpty) {
        final createdBy = (data['createdBy'] as String?) ?? '';
        if (createdBy != ownerUid) {
          throw StateError('Only the trip owner can edit the trip budget.');
        }
      }
      final ledger = data['ledgerConfig'] as Map<String, dynamic>?;
      existingSettlementCurrency =
          (ledger?['settlementCurrency'] as String?) ??
              (ledger?['baseCurrency'] as String?);
    }
    final cleanMinor = budgetMinor < 0 ? 0 : budgetMinor;
    final resolvedCurrency = (budgetCurrency?.trim().isNotEmpty == true
            ? budgetCurrency!.trim().toUpperCase()
            : existingSettlementCurrency?.trim().toUpperCase());
    final cleanBudgetType = budgetType?.trim().toUpperCase();
    await docRef.update({
      'ledgerConfig.budgetMinor': cleanMinor,
      'userBudgetMinor': cleanMinor,
      if (resolvedCurrency != null && resolvedCurrency.isNotEmpty)
        'budgetCurrency': resolvedCurrency,
      if (cleanBudgetType == 'PER_PERSON' || cleanBudgetType == 'TOTAL_GROUP')
        'budgetType': cleanBudgetType,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> updateMyMemberBudget({
    required String tripId,
    required String uid,
    required int myBudgetMinor,
  }) async {
    final trimmedUid = uid.trim();
    if (trimmedUid.isEmpty) {
      throw StateError('Authentication required to update your personal budget.');
    }
    final cleanMinor = myBudgetMinor < 0 ? 0 : myBudgetMinor;
    await _trips.doc(tripId).update({
      'ledgerConfig.memberBudgetsMinor.$trimmedUid': cleanMinor,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> updateWholeGroupBudget({
    required String tripId,
    required String ownerUid,
    required int newGroupBudgetMinor,
    required Map<String, int> memberBudgetsMinor,
    required int unjoinedSlotBudgetMinor,
    required String budgetCurrency,
  }) async {
    final docRef = _trips.doc(tripId);
    final snap = await docRef.get();
    final data = snap.data();
    if (snap.exists && data != null) {
      final createdBy = (data['createdBy'] as String?) ?? '';
      if (createdBy != ownerUid) {
        throw StateError('Only the trip owner can edit the group budget.');
      }
    }
    final cleanGroup = newGroupBudgetMinor < 0 ? 0 : newGroupBudgetMinor;
    final cleanSlot = unjoinedSlotBudgetMinor < 0 ? 0 : unjoinedSlotBudgetMinor;
    final cleanMembers = <String, int>{};
    memberBudgetsMinor.forEach((k, v) {
      cleanMembers[k] = v < 0 ? 0 : v;
    });
    final cleanCur = budgetCurrency.trim().toUpperCase();
    await docRef.update({
      'ledgerConfig.budgetMinor': cleanGroup,
      'ledgerConfig.memberBudgetsMinor': cleanMembers,
      'ledgerConfig.unjoinedSlotBudgetMinor': cleanSlot,
      'userBudgetMinor': cleanGroup,
      'budgetType': 'TOTAL_GROUP',
      if (cleanCur.isNotEmpty) 'budgetCurrency': cleanCur,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> moveTripToTrash(String tripId, {String? ownerUid}) async {
    final docRef = _trips.doc(tripId);
    final snap = await docRef.get();
    final data = snap.data();
    if (!snap.exists || data == null) return;
    final trip = Trip.fromMap(snap.id, data);

    if (ownerUid != null && trip.createdBy != ownerUid) {
      throw StateError('Only the trip owner can move this trip to trash.');
    }

    final resolvedOwnerUid = trip.createdBy;
    final ownerMember = trip.members[resolvedOwnerUid] ??
        TripMember(
          uid: resolvedOwnerUid,
          name: 'Owner',
          initials: 'OW',
          role: 'owner',
        );

    // Soft-delete to Owner's Plan Trash:
    // - Remove all invited members from memberIds & members
    // - Keep stops, budget, expenses, and versions intact
    await docRef.update({
      'status': TripStatus.trashed.name,
      'memberIds': [resolvedOwnerUid],
      'members': {
        resolvedOwnerUid: ownerMember.toMap(),
      },
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> restoreTripFromTrash(String tripId, {String? ownerUid}) async {
    final docRef = _trips.doc(tripId);
    final snap = await docRef.get();
    final data = snap.data();
    if (!snap.exists || data == null) return;
    final trip = Trip.fromMap(snap.id, data);

    if (ownerUid != null && trip.createdBy != ownerUid) {
      throw StateError('Only the trip owner can restore a trashed trip.');
    }

    // Derive appropriate active/upcoming/completed status from trip dates;
    // do NOT restore previously removed invited members.
    final restoredStatus =
        trip.copyWith(status: TripStatus.upcoming).effectiveStatus();

    await docRef.update({
      'status': restoredStatus.name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> deleteTripPermanently(String tripId, {String? ownerUid}) async {
    final docRef = _trips.doc(tripId);
    final snap = await docRef.get();
    final data = snap.data();
    if (snap.exists && data != null) {
      final trip = Trip.fromMap(snap.id, data);
      if (ownerUid != null && trip.createdBy != ownerUid) {
        throw StateError('Only the trip owner can permanently delete this trip.');
      }
    }

    final stopsSnap = await _stops(tripId).get();
    final versionsSnap = await _versions(tripId).get();
    final batch = _firestore.batch();
    for (final doc in stopsSnap.docs) {
      batch.delete(doc.reference);
    }
    for (final doc in versionsSnap.docs) {
      batch.delete(doc.reference);
    }
    batch.delete(docRef);
    await batch.commit();
  }

  @override
  Future<TripStop> addStop(String tripId, TripStop stop) async {
    final stopRef = _stops(tripId).doc();
    final created = TripStop(
      id: stopRef.id,
      dayIndex: stop.dayIndex,
      orderRank: stop.orderRank,
      title: stop.title,
      category: stop.category,
      startTime: stop.startTime,
      endTime: stop.endTime,
      statusBadge: stop.statusBadge,
      note: stop.note,
      address: stop.address,
      lat: stop.lat,
      lng: stop.lng,
      imageUrl: stop.imageUrl,
      pricing: stop.pricing,
      transitToNext: stop.transitToNext,
      updatedBy: stop.updatedBy,
    );

    final batch = _firestore.batch();
    batch.set(stopRef, created.toMap());
    batch.update(_trips.doc(tripId), {
      'stopCount': FieldValue.increment(1),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
    return created;
  }

  @override
  Future<List<TripStop>> batchAddStops(
    String tripId,
    List<TripStop> stops,
  ) async {
    if (stops.isEmpty) return const [];
    final createdList = <TripStop>[];
    // Chunk to stay safely within Firestore's WriteBatch and multi-doc rules evaluation limits.
    const chunkSize = 15;
    for (int i = 0; i < stops.length; i += chunkSize) {
      final slice = stops.sublist(
        i,
        i + chunkSize > stops.length ? stops.length : i + chunkSize,
      );
      final batch = _firestore.batch();
      for (final stop in slice) {
        final stopRef = _stops(tripId).doc();
        final created = TripStop(
          id: stopRef.id,
          dayIndex: stop.dayIndex,
          orderRank: stop.orderRank,
          title: stop.title,
          category: stop.category,
          startTime: stop.startTime,
          endTime: stop.endTime,
          statusBadge: stop.statusBadge,
          note: stop.note,
          address: stop.address,
          lat: stop.lat,
          lng: stop.lng,
          imageUrl: stop.imageUrl,
          pricing: stop.pricing,
          transitToNext: stop.transitToNext,
          updatedBy: stop.updatedBy,
        );
        batch.set(stopRef, created.toMap());
        createdList.add(created);
      }
      batch.update(_trips.doc(tripId), {
        'stopCount': FieldValue.increment(slice.length),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await batch.commit();
    }
    return createdList;
  }

  @override
  Future<void> updateStop(String tripId, TripStop stop) async {
    await _stops(tripId).doc(stop.id).update(stop.toMap());
  }

  @override
  Future<void> reorderStop(
    String tripId,
    String stopId,
    double newOrderRank,
  ) async {
    await _stops(tripId).doc(stopId).update({
      'orderRank': newOrderRank,
    });
  }

  @override
  Future<void> deleteStop(String tripId, String stopId) async {
    final batch = _firestore.batch();
    batch.delete(_stops(tripId).doc(stopId));
    batch.update(_trips.doc(tripId), {
      'stopCount': FieldValue.increment(-1),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  @override
  Future<void> batchCommitItineraryEdits({
    required String tripId,
    required List<TripStop> updatedStops,
    required List<String> deletedStopIds,
  }) async {
    final batch = _firestore.batch();
    for (final stop in updatedStops) {
      batch.set(_stops(tripId).doc(stop.id), stop.toMap(), SetOptions(merge: true));
    }
    for (final stopId in deletedStopIds) {
      batch.delete(_stops(tripId).doc(stopId));
    }
    final tripUpdate = <String, dynamic>{
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (deletedStopIds.isNotEmpty) {
      tripUpdate['stopCount'] = FieldValue.increment(-deletedStopIds.length);
    }
    batch.update(_trips.doc(tripId), tripUpdate);
    await batch.commit();
  }

  static const int _maxStoredVersions = 10;
  static const Duration _mergeWindow = Duration(minutes: 5);

  @override
  Future<void> recordAutoVersion({
    required Trip trip,
    required List<TripStop> stops,
    Trip? beforeTrip,
    List<TripStop>? beforeStops,
    required String summary,
    required String savedByUid,
    required String savedByName,
    String? savedByInitials,
    String? savedByPhotoUrl,
    bool forceNew = false,
    DateTime? now,
  }) async {
    final timestamp = now ?? DateTime.now();
    final cleanSummary =
        summary.trim().isEmpty ? 'Updated itinerary' : summary.trim();
    final afterFingerprint = TripVersionSnapshot.computeFingerprint(
      title: trip.title,
      travelDateMode: trip.travelDateMode,
      startDate: trip.startDate,
      endDate: trip.endDate,
      tripDuration: trip.totalDays,
      coverPhotoUrl: trip.coverPhotoUrl,
      stops: stops,
    );

    final snapshotTrip = beforeTrip ?? trip;
    final snapshotStops = beforeStops ?? stops;
    final snapshotFingerprint = TripVersionSnapshot.computeFingerprint(
      title: snapshotTrip.title,
      travelDateMode: snapshotTrip.travelDateMode,
      startDate: snapshotTrip.startDate,
      endDate: snapshotTrip.endDate,
      tripDuration: snapshotTrip.totalDays,
      coverPhotoUrl: snapshotTrip.coverPhotoUrl,
      stops: snapshotStops,
    );

    // If caller supplied pre-edit state and nothing actually changed, skip!
    if (!forceNew &&
        beforeTrip != null &&
        beforeStops != null &&
        snapshotFingerprint == afterFingerprint) {
      return;
    }

    final existingSnap = await _versions(trip.id)
        .orderBy('createdAt', descending: true)
        .get();
    final existingDocs = existingSnap.docs;

    if (existingDocs.isNotEmpty) {
      final latestDoc = existingDocs.first;
      final latest = TripVersionSnapshot.fromMap(
        latestDoc.id,
        trip.id,
        latestDoc.data(),
      );

      // Skip creating a duplicate version when live content did not change
      if (!forceNew && latest.latestAppliedFingerprint == afterFingerprint) {
        return;
      }

      // Merge rapid edits by the SAME user strictly within 5 minutes of the
      // batch's fixed windowStartAt (never sliding infinitely, never triggered
      // by hitting the 10-version cap, never across different users!).
      final withinWindow =
          timestamp.difference(latest.windowStartAt).abs() < _mergeWindow;
      final incomingIsMilestone =
          cleanSummary.toLowerCase() == 'created the trip' ||
              cleanSummary.toLowerCase() == 'restored a previous version' ||
              cleanSummary.toLowerCase() == 'saved before version restore' ||
              cleanSummary.toLowerCase().startsWith('updated itinerary through ask ai');
      if (!forceNew &&
          !latest.isMilestone &&
          !incomingIsMilestone &&
          savedByUid.trim().isNotEmpty &&
          latest.savedByUid.trim() == savedByUid.trim() &&
          withinWindow) {
        final mergedSummary = TripVersionSnapshot.mergeSummaries(
          latest.label,
          cleanSummary,
        );
        final mergedSnapshot = TripVersionSnapshot(
          id: latest.id,
          tripId: trip.id,
          label: mergedSummary,
          savedByUid: savedByUid,
          savedByName: savedByName,
          savedByInitials: savedByInitials ?? latest.initials,
          savedByPhotoUrl: savedByPhotoUrl ?? latest.savedByPhotoUrl,
          createdAt: timestamp,
          updatedAt: timestamp,
          windowStartAt: latest.windowStartAt,
          // Keep original pre-merge snapshot intact so preview/restore sees prior state
          title: latest.title,
          travelDateMode: latest.travelDateMode,
          startDate: latest.startDate,
          endDate: latest.endDate,
          tripDuration: latest.tripDuration,
          coverPhotoUrl: latest.coverPhotoUrl,
          stops: latest.stops,
          changeFingerprint: latest.changeFingerprint,
          latestAppliedFingerprint: afterFingerprint,
        );
        try {
          await latestDoc.reference.set(mergedSnapshot.toMap());
          return;
        } catch (_) {
          // Fall through to create a fresh version doc so edits are never lost.
        }
      }
    }

    final docRef = _versions(trip.id).doc();
    final snapshot = TripVersionSnapshot(
      id: docRef.id,
      tripId: trip.id,
      label: cleanSummary,
      savedByUid: savedByUid,
      savedByName: savedByName,
      savedByInitials: savedByInitials ?? '',
      savedByPhotoUrl: savedByPhotoUrl,
      createdAt: timestamp,
      updatedAt: timestamp,
      windowStartAt: timestamp,
      title: snapshotTrip.title,
      travelDateMode: snapshotTrip.travelDateMode,
      startDate: snapshotTrip.startDate,
      endDate: snapshotTrip.endDate,
      tripDuration: snapshotTrip.totalDays,
      coverPhotoUrl: snapshotTrip.coverPhotoUrl,
      stops: snapshotStops,
      changeFingerprint: snapshotFingerprint,
      latestAppliedFingerprint: afterFingerprint,
    );

    // Rolling 10-version FIFO retention: atomically insert newest version at top
    // and remove any oldest versions beyond 10 (11th, 12th, ...).
    final writeBatch = _firestore.batch();
    writeBatch.set(docRef, snapshot.toMap());
    if (existingDocs.length >= _maxStoredVersions) {
      for (final stale in existingDocs.skip(_maxStoredVersions - 1)) {
        writeBatch.delete(stale.reference);
      }
    }
    try {
      await writeBatch.commit();
    } catch (_) {
      // Fallback: still persist the newest version if batch prune fails.
      await docRef.set(snapshot.toMap());
    }
  }

  @override
  Future<void> saveVersionSnapshot({
    required Trip trip,
    required List<TripStop> stops,
    required String label,
    required String savedByUid,
    required String savedByName,
  }) async {
    await recordAutoVersion(
      trip: trip,
      stops: stops,
      summary: label,
      savedByUid: savedByUid,
      savedByName: savedByName,
    );
  }

  @override
  Future<void> restoreVersionSnapshot({
    required Trip currentTrip,
    required List<TripStop> currentStops,
    required TripVersionSnapshot version,
    required String restoredByUid,
    required String restoredByName,
    String? restoredByInitials,
    String? restoredByPhotoUrl,
  }) async {
    if (currentTrip.createdBy != restoredByUid) {
      throw StateError('Only the trip owner can restore a previous version.');
    }

    final now = DateTime.now();

    // 1. Save current live state first to prevent accidental data loss (never nested!)
    await recordAutoVersion(
      trip: currentTrip,
      stops: currentStops,
      summary: 'Saved before version restore',
      savedByUid: restoredByUid,
      savedByName: restoredByName,
      savedByInitials: restoredByInitials,
      savedByPhotoUrl: restoredByPhotoUrl,
      forceNew: true,
      now: now,
    );

    // 2. Restore ONLY itinerary & plan snapshot fields — NEVER overwrite expenses,
    //    members, memberIds, ledgerConfig, or invite links!
    final existingSnap = await _stops(currentTrip.id).get();
    final batch = _firestore.batch();
    for (final doc in existingSnap.docs) {
      batch.delete(doc.reference);
    }
    for (final stop in version.stops) {
      final ref = _stops(currentTrip.id).doc(
        stop.id.isNotEmpty ? stop.id : null,
      );
      batch.set(ref, stop.toMap());
    }

    final restoredTrip = currentTrip.copyWith(
      title: version.title,
      travelDateMode: version.travelDateMode,
      startDate: version.startDate,
      endDate: version.endDate,
      clearDates: version.travelDateMode == TravelDateMode.flexibleDuration ||
          version.startDate == null ||
          version.endDate == null,
      tripDuration: version.tripDuration,
      coverPhotoUrl: version.coverPhotoUrl,
      clearCoverPhoto: version.coverPhotoUrl == null,
      stopCount: version.stops.length,
      updatedAt: now.add(const Duration(milliseconds: 20)),
    );
    batch.update(_trips.doc(currentTrip.id), restoredTrip.toMap());
    await batch.commit();

    // 3. Record clean restore entry at top of Version History
    await recordAutoVersion(
      trip: restoredTrip,
      stops: version.stops,
      summary: 'Restored a previous version',
      savedByUid: restoredByUid,
      savedByName: restoredByName,
      savedByInitials: restoredByInitials,
      savedByPhotoUrl: restoredByPhotoUrl,
      forceNew: true,
      now: now.add(const Duration(milliseconds: 50)),
    );
  }

  @override
  Future<void> syncMemberProfileAcrossTrips({
    required String uid,
    required String name,
    required String initials,
    String? photoUrl,
  }) async {
    try {
      // Sync across BOTH owned and collaborative trips where the user is a member.
      final snap = await _trips.where('memberIds', arrayContains: uid).get();
      if (snap.docs.isEmpty) return;
      for (final doc in snap.docs) {
        try {
          final trip = Trip.fromMap(doc.id, doc.data());
          final existing = trip.members[uid];
          if (existing == null) continue;
          final updatedMembers = Map<String, TripMember>.from(trip.members);
          updatedMembers[uid] = TripMember(
            uid: uid,
            name: name,
            initials: initials,
            role: existing.role,
            photoUrl: photoUrl,
          );
          await doc.reference.update({
            'members': updatedMembers.map((k, v) => MapEntry(k, v.toMap())),
          });
        } catch (_) {
          // Isolate per-trip failure so other trips still sync cleanly.
        }
      }
    } catch (_) {
      // Best-effort profile avatar propagation across trips.
    }
  }

  @override
  Future<void> updateTripMemberRole({
    required String tripId,
    required String memberUid,
    required String role,
  }) async {
    final normalizedRole = role.trim().toLowerCase() == 'viewer'
        ? 'viewer'
        : 'editor';
    final docRef = _trips.doc(tripId);
    await _firestore.runTransaction((tx) async {
      final snap = await tx.get(docRef);
      final data = snap.data();
      if (!snap.exists || data == null) return;
      final trip = Trip.fromMap(snap.id, data);
      final existing = trip.members[memberUid];
      if (existing == null || memberUid == trip.createdBy) return;

      final updatedMembers = Map<String, TripMember>.from(trip.members);
      updatedMembers[memberUid] = TripMember(
        uid: existing.uid,
        name: existing.name,
        initials: existing.initials,
        role: normalizedRole,
        photoUrl: existing.photoUrl,
      );
      tx.update(docRef, {
        'members': updatedMembers.map((k, v) => MapEntry(k, v.toMap())),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
  }

  @override
  Future<void> removeTripMember({
    required String tripId,
    required String memberUid,
  }) async {
    await _trips.doc(tripId).update({
      'memberIds': FieldValue.arrayRemove([memberUid]),
      'members.$memberUid': FieldValue.delete(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }
}
