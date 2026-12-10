import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../plan_hub/data/demo_fixtures.dart';
import '../domain/expense_models.dart';

abstract class ExpenseRepository {
  Stream<List<ExpenseItem>> watchExpenses(
    String tripId,
    String uid, {
    Set<String> sharedPersonalUids = const {},
  });
  Future<ExpenseItem> addExpense(String tripId, ExpenseItem expense);
  Future<void> updateExpense(
    String tripId,
    ExpenseItem previous,
    ExpenseItem updated,
  );
  Future<void> deleteExpense(String tripId, ExpenseItem expense);
}

/// Real-time Cloud Firestore Expense repository (`trips/{tripId}/expenses/{expenseId}`).
/// Merges two rules-safe queries:
/// 1. `visibility == 'group'` (readable by all trip members)
/// 2. `visibility == 'private' && createdBy == uid` (strictly private to owner)
class FirestoreExpenseRepository implements ExpenseRepository {
  FirestoreExpenseRepository(this._firestore);

  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> _tripDoc(String tripId) =>
      _firestore.collection('trips').doc(tripId);

  CollectionReference<Map<String, dynamic>> _expensesCol(String tripId) =>
      _tripDoc(tripId).collection('expenses');

  @override
  Stream<List<ExpenseItem>> watchExpenses(
    String tripId,
    String uid, {
    Set<String> sharedPersonalUids = const {},
  }) {
    final controller = StreamController<List<ExpenseItem>>();
    List<ExpenseItem> groupItems = const [];
    final privateByUid = <String, List<ExpenseItem>>{};
    var groupLoaded = false;
    var selfPrivateLoaded = uid.isEmpty;
    var cancelled = false;

    void emitMerged() {
      if (cancelled || controller.isClosed) return;
      // Wait until both group and own-private queries return their first
      // snapshot so switching trips never flashes an empty state prematurely.
      if (!groupLoaded || !selfPrivateLoaded) return;
      final merged = <String, ExpenseItem>{};
      for (final item in groupItems) {
        merged[item.id] = item;
      }
      for (final list in privateByUid.values) {
        for (final item in list) {
          merged[item.id] = item;
        }
      }
      final sorted = merged.values.toList()
        ..sort((a, b) => b.spentAt.compareTo(a.spentAt));
      controller.add(sorted);
    }

    final subs = <StreamSubscription<dynamic>>[];

    subs.add(
      _expensesCol(tripId)
          .where('visibility', isEqualTo: 'group')
          .snapshots()
          .listen(
            (snap) {
              if (cancelled || controller.isClosed) return;
              groupLoaded = true;
              groupItems = snap.docs
                  .map((d) => ExpenseItem.fromMap(d.id, d.data()))
                  .toList();
              emitMerged();
            },
            onError: (Object err) {
              if (!cancelled && !controller.isClosed) controller.addError(err);
            },
          ),
    );

    // Always watch the current user's own private expenses plus any companion
    // who explicitly enabled "Share Personal Spending with Members".
    final watchedPrivateUids = <String>{uid, ...sharedPersonalUids};
    for (final targetUid in watchedPrivateUids) {
      if (targetUid.isEmpty) continue;
      subs.add(
        _expensesCol(tripId)
            .where('visibility', isEqualTo: 'private')
            .where('createdBy', isEqualTo: targetUid)
            .snapshots()
            .listen(
              (snap) {
                if (cancelled || controller.isClosed) return;
                if (targetUid == uid) selfPrivateLoaded = true;
                privateByUid[targetUid] = snap.docs
                    .map((d) => ExpenseItem.fromMap(d.id, d.data()))
                    .toList();
                emitMerged();
              },
              onError: (Object err) {
                if (targetUid == uid && !cancelled && !controller.isClosed) {
                  controller.addError(err);
                }
              },
            ),
      );
    }

    controller.onCancel = () async {
      cancelled = true;
      for (final sub in subs) {
        await sub.cancel();
      }
      if (!controller.isClosed) {
        await controller.close();
      }
    };

    return controller.stream;
  }

  @override
  Future<ExpenseItem> addExpense(String tripId, ExpenseItem expense) async {
    final docRef = _expensesCol(tripId).doc();
    final created = ExpenseItem(
      id: docRef.id,
      title: expense.title,
      category: expense.category,
      amountMinor: expense.amountMinor,
      currency: expense.currency,
      baseAmountMinor: expense.baseAmountMinor,
      fxRateUsed: expense.fxRateUsed,
      paidBy: expense.paidBy,
      splitMode: expense.splitMode,
      participants: expense.participants,
      shares: expense.shares,
      visibility: expense.visibility,
      spentAt: expense.spentAt,
      receiptUrl: expense.receiptUrl,
      createdBy: expense.createdBy,
    );

    final batch = _firestore.batch();
    batch.set(docRef, created.toMap());
    if (!created.isPrivate) {
      batch.update(_tripDoc(tripId), {
        'totalSpentMinor': FieldValue.increment(created.baseAmountMinor),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
    return created;
  }

  @override
  Future<void> updateExpense(
    String tripId,
    ExpenseItem previous,
    ExpenseItem updated,
  ) async {
    final oldDelta = previous.isPrivate ? 0 : previous.baseAmountMinor;
    final newDelta = updated.isPrivate ? 0 : updated.baseAmountMinor;
    final netDelta = newDelta - oldDelta;

    final batch = _firestore.batch();
    batch.update(_expensesCol(tripId).doc(updated.id), updated.toMap());
    if (netDelta != 0) {
      batch.update(_tripDoc(tripId), {
        'totalSpentMinor': FieldValue.increment(netDelta),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }

  @override
  Future<void> deleteExpense(String tripId, ExpenseItem expense) async {
    final batch = _firestore.batch();
    batch.delete(_expensesCol(tripId).doc(expense.id));
    if (!expense.isPrivate) {
      batch.update(_tripDoc(tripId), {
        'totalSpentMinor': FieldValue.increment(-expense.baseAmountMinor),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }
}

/// Interactive in-memory Expense repository for Offline Demo Mode (full live CRUD & charts).
class OfflineDemoExpenseRepository implements ExpenseRepository {
  OfflineDemoExpenseRepository()
      : _byTrip = {
          'trip-sg-2026': [
            ExpenseItem(
              id: 'demo-exp-1',
              title: 'Maxwell Hainanese Chicken Rice & Kopi',
              category: 'Food',
              amountMinor: 2850,
              currency: 'SGD',
              baseAmountMinor: 2850,
              fxRateUsed: 1.0,
              paidBy: DemoFixtures.demoUid,
              splitMode: ExpenseSplitMode.equal,
              participants: const [DemoFixtures.demoUid, 'demo-user-leo'],
              shares: const {DemoFixtures.demoUid: 1425, 'demo-user-leo': 1425},
              visibility: ExpenseVisibility.group,
              spentAt: DateTime(2026, 9, 22, 10, 15),
              createdBy: DemoFixtures.demoUid,
            ),
            ExpenseItem(
              id: 'demo-exp-2',
              title: 'Peranakan Lunch at Haji Lane',
              category: 'Food',
              amountMinor: 6400,
              currency: 'SGD',
              baseAmountMinor: 6400,
              fxRateUsed: 1.0,
              paidBy: 'demo-user-leo',
              splitMode: ExpenseSplitMode.equal,
              participants: const [DemoFixtures.demoUid, 'demo-user-leo'],
              shares: const {DemoFixtures.demoUid: 3200, 'demo-user-leo': 3200},
              visibility: ExpenseVisibility.group,
              spentAt: DateTime(2026, 9, 22, 13, 20),
              createdBy: 'demo-user-leo',
            ),
            ExpenseItem(
              id: 'demo-exp-3',
              title: 'Gardens by the Bay Double Conservatory',
              category: 'Activities',
              amountMinor: 11200,
              currency: 'SGD',
              baseAmountMinor: 11200,
              fxRateUsed: 1.0,
              paidBy: DemoFixtures.demoUid,
              splitMode: ExpenseSplitMode.equal,
              participants: const [DemoFixtures.demoUid, 'demo-user-leo'],
              shares: const {DemoFixtures.demoUid: 5600, 'demo-user-leo': 5600},
              visibility: ExpenseVisibility.group,
              spentAt: DateTime(2026, 9, 23, 9, 45),
              createdBy: DemoFixtures.demoUid,
            ),
            ExpenseItem(
              id: 'demo-exp-4',
              title: 'MRT EZ-Link Top-Up & Airport Express',
              category: 'Transport',
              amountMinor: 4200,
              currency: 'SGD',
              baseAmountMinor: 4200,
              fxRateUsed: 1.0,
              paidBy: DemoFixtures.demoUid,
              splitMode: ExpenseSplitMode.equal,
              participants: const [DemoFixtures.demoUid, 'demo-user-leo'],
              shares: const {DemoFixtures.demoUid: 2100, 'demo-user-leo': 2100},
              visibility: ExpenseVisibility.group,
              spentAt: DateTime(2026, 9, 23, 15, 0),
              createdBy: DemoFixtures.demoUid,
            ),
            ExpenseItem(
              id: 'demo-exp-5',
              title: 'Boutique Hotel Deposit (Kampong Glam)',
              category: 'Stay',
              amountMinor: 10200,
              currency: 'SGD',
              baseAmountMinor: 10200,
              fxRateUsed: 1.0,
              paidBy: DemoFixtures.demoUid,
              splitMode: ExpenseSplitMode.equal,
              participants: const [DemoFixtures.demoUid, 'demo-user-leo'],
              shares: const {DemoFixtures.demoUid: 5100, 'demo-user-leo': 5100},
              visibility: ExpenseVisibility.group,
              spentAt: DateTime(2026, 9, 24, 11, 0),
              createdBy: DemoFixtures.demoUid,
            ),
            ExpenseItem(
              id: 'demo-exp-6',
              title: 'Private Souvenir Tea Tin (Personal)',
              category: 'Shopping',
              amountMinor: 3500,
              currency: 'SGD',
              baseAmountMinor: 3500,
              fxRateUsed: 1.0,
              paidBy: DemoFixtures.demoUid,
              splitMode: ExpenseSplitMode.personal,
              participants: const [DemoFixtures.demoUid],
              shares: const {DemoFixtures.demoUid: 3500},
              visibility: ExpenseVisibility.private,
              spentAt: DateTime(2026, 9, 24, 14, 30),
              createdBy: DemoFixtures.demoUid,
            ),
          ],
          'trip-klg-2026': [
            ExpenseItem(
              id: 'demo-klg-exp-1',
              title: 'Teluk Pulai Herbal Bak Kut Teh Breakfast',
              category: 'Food',
              amountMinor: 7400,
              currency: 'MYR',
              baseAmountMinor: 7400,
              fxRateUsed: 1.0,
              paidBy: DemoFixtures.demoUid,
              splitMode: ExpenseSplitMode.equal,
              participants: const [DemoFixtures.demoUid],
              shares: const {DemoFixtures.demoUid: 7400},
              visibility: ExpenseVisibility.group,
              spentAt: DateTime(2026, 9, 1, 9, 30),
              createdBy: DemoFixtures.demoUid,
            ),
            ExpenseItem(
              id: 'demo-klg-exp-2',
              title: 'Chong Kok Kopitiam & Klang Commuter Transit',
              category: 'Transport',
              amountMinor: 6800,
              currency: 'MYR',
              baseAmountMinor: 6800,
              fxRateUsed: 1.0,
              paidBy: DemoFixtures.demoUid,
              splitMode: ExpenseSplitMode.equal,
              participants: const [DemoFixtures.demoUid],
              shares: const {DemoFixtures.demoUid: 6800},
              visibility: ExpenseVisibility.group,
              spentAt: DateTime(2026, 9, 1, 13, 15),
              createdBy: DemoFixtures.demoUid,
            ),
          ],
        };

  final Map<String, List<ExpenseItem>> _byTrip;
  final _controller = StreamController<String>.broadcast();
  int _seq = 100;

  List<ExpenseItem> _visibleFor(
    String tripId,
    String uid,
    Set<String> sharedPersonalUids,
  ) {
    final list = (_byTrip[tripId] ?? const <ExpenseItem>[])
        .where(
          (e) =>
              !e.isPrivate ||
              e.createdBy == uid ||
              sharedPersonalUids.contains(e.createdBy),
        )
        .toList()
      ..sort((a, b) => b.spentAt.compareTo(a.spentAt));
    return list;
  }

  @override
  Stream<List<ExpenseItem>> watchExpenses(
    String tripId,
    String uid, {
    Set<String> sharedPersonalUids = const {},
  }) {
    late final StreamController<List<ExpenseItem>> controller;
    StreamSubscription<String>? sub;

    controller = StreamController<List<ExpenseItem>>(
      onListen: () {
        if (!controller.isClosed) {
          controller.add(_visibleFor(tripId, uid, sharedPersonalUids));
        }
        sub = _controller.stream.listen((changedTripId) {
          if (changedTripId == tripId && !controller.isClosed) {
            controller.add(_visibleFor(tripId, uid, sharedPersonalUids));
          }
        });
      },
      onCancel: () async {
        await sub?.cancel();
        if (!controller.isClosed) {
          await controller.close();
        }
      },
    );

    return controller.stream;
  }

  @override
  Future<ExpenseItem> addExpense(String tripId, ExpenseItem expense) async {
    _seq += 1;
    final created = ExpenseItem(
      id: 'demo-exp-$_seq',
      title: expense.title,
      category: expense.category,
      amountMinor: expense.amountMinor,
      currency: expense.currency,
      baseAmountMinor: expense.baseAmountMinor,
      fxRateUsed: expense.fxRateUsed,
      paidBy: expense.paidBy,
      splitMode: expense.splitMode,
      participants: expense.participants,
      shares: expense.shares,
      visibility: expense.visibility,
      spentAt: expense.spentAt,
      receiptUrl: expense.receiptUrl,
      createdBy: expense.createdBy,
    );
    _byTrip.putIfAbsent(tripId, () => []).insert(0, created);
    _controller.add(tripId);
    return created;
  }

  @override
  Future<void> updateExpense(
    String tripId,
    ExpenseItem previous,
    ExpenseItem updated,
  ) async {
    final list = _byTrip[tripId];
    if (list == null) return;
    final idx = list.indexWhere((e) => e.id == updated.id);
    if (idx != -1) {
      list[idx] = updated;
      _controller.add(tripId);
    }
  }

  @override
  Future<void> deleteExpense(String tripId, ExpenseItem expense) async {
    _byTrip[tripId]?.removeWhere((e) => e.id == expense.id);
    _controller.add(tripId);
  }
}
