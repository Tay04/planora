import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../domain/trip_models.dart';
import 'demo_fixtures.dart';

abstract class TripRepository {
  Stream<List<Trip>> watchTrips(String uid);
  Stream<List<Trip>> watchTrashedTrips(String uid);
  Stream<Trip?> watchTrip(String tripId);
  Stream<List<TripStop>> watchStops(String tripId);
  Stream<List<SavedFolder>> watchSavedFolders(String uid);

  Future<Trip> createTrip({
    required String uid,
    required String ownerName,
    required String ownerInitials,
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

  Future<void> updateTrip(Trip trip);
  Future<void> updateTripBudget(String tripId, int budgetMinor);
  Future<void> moveTripToTrash(String tripId);
  Future<void> restoreTripFromTrash(String tripId);
  Future<void> deleteTripPermanently(String tripId);

  Future<TripStop> addStop(String tripId, TripStop stop);
  Future<void> updateStop(String tripId, TripStop stop);
  Future<void> reorderStop(String tripId, String stopId, double newOrderRank);
  Future<void> deleteStop(String tripId, String stopId);
}

/// Real Cloud Firestore Trip & Stop repository with atomic batches & O(1) reorder.
class FirestoreTripRepository implements TripRepository {
  FirestoreTripRepository(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _trips =>
      _firestore.collection('trips');

  CollectionReference<Map<String, dynamic>> _stops(String tripId) =>
      _trips.doc(tripId).collection('stops');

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
          .where((t) => t.status == TripStatus.trashed)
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
    final docRef = _trips.doc();
    final now = DateTime.now();
    final isFlexible = travelDateMode == TravelDateMode.flexibleDuration ||
        startDate == null ||
        endDate == null;
    final trip = Trip(
      id: docRef.id,
      title: title.trim(),
      destination: TripDestination(
        city: destinationCity.trim(),
        country: destinationCountry.trim(),
        lat: destinationLat,
        lng: destinationLng,
      ),
      travelDateMode: isFlexible
          ? TravelDateMode.flexibleDuration
          : TravelDateMode.specificDates,
      startDate: isFlexible ? null : startDate,
      endDate: isFlexible ? null : endDate,
      tripDuration: tripDuration ??
          (!isFlexible
              ? (endDate.difference(startDate).inDays + 1).clamp(1, 30)
              : 1),
      preferredTravelPeriod: preferredTravelPeriod,
      groupSize: groupSize,
      budgetType: budgetType,
      budgetCurrency: budgetCurrency,
      userBudgetMinor: userBudgetMinor,
      status: TripStatus.upcoming,
      createdBy: uid,
      createdWithAI: createdWithAI,
      memberIds: [uid],
      members: {
        uid: TripMember(
          uid: uid,
          name: ownerName,
          initials: ownerInitials,
          role: 'owner',
        ),
      },
      ledgerConfig: TripLedgerConfig(
        baseCurrency: baseCurrency,
        budgetMinor: budgetMinor,
      ),
      stopCount: 0,
      totalSpentMinor: 0,
      updatedAt: now,
    );
    await docRef.set(trip.toMap());
    return trip;
  }

  @override
  Future<void> updateTrip(Trip trip) async {
    await _trips.doc(trip.id).update(
          trip.copyWith(updatedAt: DateTime.now()).toMap(),
        );
  }

  @override
  Future<void> updateTripBudget(String tripId, int budgetMinor) async {
    await _trips.doc(tripId).update({
      'ledgerConfig.budgetMinor': budgetMinor < 0 ? 0 : budgetMinor,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> moveTripToTrash(String tripId) async {
    await _trips.doc(tripId).update({
      'status': TripStatus.trashed.name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> restoreTripFromTrash(String tripId) async {
    await _trips.doc(tripId).update({
      'status': TripStatus.upcoming.name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<void> deleteTripPermanently(String tripId) async {
    final stopsSnap = await _stops(tripId).get();
    final batch = _firestore.batch();
    for (final doc in stopsSnap.docs) {
      batch.delete(doc.reference);
    }
    batch.delete(_trips.doc(tripId));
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
}

/// Interactive in-memory Trip repository for Offline Demo Mode (full live CRUD & reorder).
class OfflineDemoTripRepository implements TripRepository {
  OfflineDemoTripRepository()
      : _trips = List<Trip>.from(DemoFixtures.initialTrips()),
        _stopsByTrip = DemoFixtures.initialStopsByTrip()
            .map((k, v) => MapEntry(k, List<TripStop>.from(v))),
        _folders = List<SavedFolder>.from(DemoFixtures.initialSavedFolders());

  final List<Trip> _trips;
  final Map<String, List<TripStop>> _stopsByTrip;
  final List<SavedFolder> _folders;
  final _tripsController = StreamController<void>.broadcast();
  final _stopsController = StreamController<String>.broadcast();
  int _idSeq = 100;

  List<Trip> _activeTrips() =>
      _trips.where((t) => t.status != TripStatus.trashed).toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  List<Trip> _trashedTrips() =>
      _trips.where((t) => t.status == TripStatus.trashed).toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  List<TripStop> _sortedStops(String tripId) {
    final list = List<TripStop>.from(_stopsByTrip[tripId] ?? const []);
    list.sort((a, b) {
      final d = a.dayIndex.compareTo(b.dayIndex);
      if (d != 0) return d;
      return a.orderRank.compareTo(b.orderRank);
    });
    return list;
  }

  void _emitTrips() => _tripsController.add(null);
  void _emitStops(String tripId) => _stopsController.add(tripId);

  @override
  Stream<List<Trip>> watchTrips(String uid) async* {
    yield _activeTrips();
    await for (final _ in _tripsController.stream) {
      yield _activeTrips();
    }
  }

  @override
  Stream<List<Trip>> watchTrashedTrips(String uid) async* {
    yield _trashedTrips();
    await for (final _ in _tripsController.stream) {
      yield _trashedTrips();
    }
  }

  @override
  Stream<Trip?> watchTrip(String tripId) async* {
    Trip? findTrip() {
      for (final t in _trips) {
        if (t.id == tripId) return t;
      }
      return null;
    }

    yield findTrip();
    await for (final _ in _tripsController.stream) {
      yield findTrip();
    }
  }

  @override
  Stream<List<TripStop>> watchStops(String tripId) async* {
    yield _sortedStops(tripId);
    await for (final changedId in _stopsController.stream) {
      if (changedId == tripId) {
        yield _sortedStops(tripId);
      }
    }
  }

  @override
  Stream<List<SavedFolder>> watchSavedFolders(String uid) async* {
    yield List<SavedFolder>.unmodifiable(_folders);
  }

  @override
  Future<Trip> createTrip({
    required String uid,
    required String ownerName,
    required String ownerInitials,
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
    _idSeq += 1;
    final isFlexible = travelDateMode == TravelDateMode.flexibleDuration ||
        startDate == null ||
        endDate == null;
    final trip = Trip(
      id: 'demo-trip-$_idSeq',
      title: title.trim(),
      destination: TripDestination(
        city: destinationCity.trim(),
        country: destinationCountry.trim(),
        lat: destinationLat,
        lng: destinationLng,
      ),
      travelDateMode: isFlexible
          ? TravelDateMode.flexibleDuration
          : TravelDateMode.specificDates,
      startDate: isFlexible ? null : startDate,
      endDate: isFlexible ? null : endDate,
      tripDuration: tripDuration ??
          (!isFlexible
              ? (endDate.difference(startDate).inDays + 1).clamp(1, 30)
              : 1),
      preferredTravelPeriod: preferredTravelPeriod,
      groupSize: groupSize,
      budgetType: budgetType,
      budgetCurrency: budgetCurrency,
      userBudgetMinor: userBudgetMinor,
      status: TripStatus.upcoming,
      createdBy: uid,
      createdWithAI: createdWithAI,
      memberIds: [uid],
      members: {
        uid: TripMember(
          uid: uid,
          name: ownerName,
          initials: ownerInitials,
          role: 'owner',
        ),
      },
      ledgerConfig: TripLedgerConfig(
        baseCurrency: baseCurrency,
        budgetMinor: budgetMinor,
      ),
      stopCount: 0,
      totalSpentMinor: 0,
      updatedAt: DateTime.now(),
    );
    _trips.insert(0, trip);
    _stopsByTrip[trip.id] = [];
    _emitTrips();
    return trip;
  }

  @override
  Future<void> updateTrip(Trip trip) async {
    final idx = _trips.indexWhere((t) => t.id == trip.id);
    if (idx != -1) {
      _trips[idx] = trip.copyWith(updatedAt: DateTime.now());
      _emitTrips();
    }
  }

  @override
  Future<void> updateTripBudget(String tripId, int budgetMinor) async {
    final idx = _trips.indexWhere((t) => t.id == tripId);
    if (idx != -1) {
      final current = _trips[idx];
      _trips[idx] = current.copyWith(
        ledgerConfig: current.ledgerConfig.copyWith(
          budgetMinor: budgetMinor < 0 ? 0 : budgetMinor,
        ),
        updatedAt: DateTime.now(),
      );
      _emitTrips();
    }
  }

  @override
  Future<void> moveTripToTrash(String tripId) async {
    final idx = _trips.indexWhere((t) => t.id == tripId);
    if (idx != -1) {
      _trips[idx] = _trips[idx].copyWith(
        status: TripStatus.trashed,
        updatedAt: DateTime.now(),
      );
      _emitTrips();
    }
  }

  @override
  Future<void> restoreTripFromTrash(String tripId) async {
    final idx = _trips.indexWhere((t) => t.id == tripId);
    if (idx != -1) {
      _trips[idx] = _trips[idx].copyWith(
        status: TripStatus.upcoming,
        updatedAt: DateTime.now(),
      );
      _emitTrips();
    }
  }

  @override
  Future<void> deleteTripPermanently(String tripId) async {
    _trips.removeWhere((t) => t.id == tripId);
    _stopsByTrip.remove(tripId);
    _emitTrips();
  }

  @override
  Future<TripStop> addStop(String tripId, TripStop stop) async {
    _idSeq += 1;
    final created = TripStop(
      id: 'demo-stop-$_idSeq',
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
      transitToNext: stop.transitToNext,
      updatedBy: stop.updatedBy,
    );
    final list = _stopsByTrip.putIfAbsent(tripId, () => []);
    list.add(created);

    final idx = _trips.indexWhere((t) => t.id == tripId);
    if (idx != -1) {
      _trips[idx] = _trips[idx].copyWith(
        stopCount: list.length,
        updatedAt: DateTime.now(),
      );
      _emitTrips();
    }
    _emitStops(tripId);
    return created;
  }

  @override
  Future<void> updateStop(String tripId, TripStop stop) async {
    final list = _stopsByTrip[tripId];
    if (list == null) return;
    final idx = list.indexWhere((s) => s.id == stop.id);
    if (idx != -1) {
      list[idx] = stop;
      _emitStops(tripId);
    }
  }

  @override
  Future<void> reorderStop(
    String tripId,
    String stopId,
    double newOrderRank,
  ) async {
    final list = _stopsByTrip[tripId];
    if (list == null) return;
    final idx = list.indexWhere((s) => s.id == stopId);
    if (idx != -1) {
      list[idx] = list[idx].copyWith(orderRank: newOrderRank);
      _emitStops(tripId);
    }
  }

  @override
  Future<void> deleteStop(String tripId, String stopId) async {
    final list = _stopsByTrip[tripId];
    if (list == null) return;
    list.removeWhere((s) => s.id == stopId);
    final idx = _trips.indexWhere((t) => t.id == tripId);
    if (idx != -1) {
      _trips[idx] = _trips[idx].copyWith(
        stopCount: list.length,
        updatedAt: DateTime.now(),
      );
      _emitTrips();
    }
    _emitStops(tripId);
  }
}
