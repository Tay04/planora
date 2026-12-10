import 'package:flutter_test/flutter_test.dart';
import 'package:planora/core/utils/order_rank_utils.dart';

void main() {
  group('OrderRankUtils fractional ordering', () {
    test('computeAppendRank returns 1000 for empty list and max+1000 otherwise', () {
      expect(OrderRankUtils.computeAppendRank(const []), 1000.0);
      expect(OrderRankUtils.computeAppendRank(const [1000, 2500, 2000]), 3500.0);
    });

    test('computeReorderedRank computes midpoint when dragging upward into middle', () {
      // Moving index 3 (4000) to index 1 (between 1000 and 2000)
      final rank = OrderRankUtils.computeReorderedRank(
        sortedRanks: const [1000, 2000, 3000, 4000],
        oldIndex: 3,
        targetIndex: 1,
      );
      expect(rank, 1500.0);
    });

    test('computeReorderedRank moves item to top below first rank', () {
      final rank = OrderRankUtils.computeReorderedRank(
        sortedRanks: const [1000, 2000, 3000],
        oldIndex: 2,
        targetIndex: 0,
      );
      expect(rank, 0.0);
    });

    test('computeReorderedRank handles downward move with adjusted targetIndex', () {
      // onReorderItem passes adjusted targetIndex = 2 when moving index 0 to the end
      final rank = OrderRankUtils.computeReorderedRank(
        sortedRanks: const [1000, 2000, 3000],
        oldIndex: 0,
        targetIndex: 2,
      );
      expect(rank, 4000.0);
    });
  });
}
