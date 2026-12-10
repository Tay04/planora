/// Fractional ordering utilities for O(1) conflict-free drag-to-reorder in Firestore.
///
/// Instead of rewriting integer indices across all stops in a day whenever a user
/// drags stop #4 above stop #2, we assign a midpoint rank between the new neighbors
/// so only ONE Firestore document needs to be updated.
abstract final class OrderRankUtils {
  static const double step = 1000.0;

  /// Rank for a brand-new stop appended at the end of a day.
  static double computeAppendRank(List<double> existingRanks) {
    if (existingRanks.isEmpty) return step;
    final maxRank = existingRanks.reduce((a, b) => a > b ? a : b);
    return maxRank + step;
  }

  /// Computes the new fractional rank when moving an item from [oldIndex] to
  /// [targetIndex] inside a list sorted ascending by [orderRank].
  ///
  /// Matches Flutter 3.41+ `ReorderableListView.onReorderItem`, where
  /// [targetIndex] is already adjusted for the removed item at [oldIndex].
  static double computeReorderedRank({
    required List<double> sortedRanks,
    required int oldIndex,
    required int targetIndex,
  }) {
    if (sortedRanks.isEmpty) return step;

    final remaining = List<double>.from(sortedRanks)..removeAt(oldIndex);
    if (remaining.isEmpty) return step;

    if (targetIndex <= 0) {
      return remaining.first - step;
    }
    if (targetIndex >= remaining.length) {
      return remaining.last + step;
    }

    final prev = remaining[targetIndex - 1];
    final next = remaining[targetIndex];
    return (prev + next) / 2.0;
  }
}
