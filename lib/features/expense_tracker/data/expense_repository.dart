import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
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

    // Strictly watch ONLY the current user's own private expenses.
    // Personal expenses are private to their creator — never shared with other
    // members or the Trip Owner.
    if (uid.isNotEmpty) {
      subs.add(
        _expensesCol(tripId)
            .where('visibility', isEqualTo: 'private')
            .where('createdBy', isEqualTo: uid)
            .snapshots()
            .listen(
              (snap) {
                if (cancelled || controller.isClosed) return;
                selfPrivateLoaded = true;
                privateByUid[uid] = snap.docs
                    .map((d) => ExpenseItem.fromMap(d.id, d.data()))
                    .toList();
                emitMerged();
              },
              onError: (Object err) {
                if (!cancelled && !controller.isClosed) {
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
    final created = expense.copyWith(id: docRef.id);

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
    // Replace document cleanly so legacy removed fields (e.g., isPreTrip) are scrubbed on save.
    batch.set(_expensesCol(tripId).doc(updated.id), updated.toMap());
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
