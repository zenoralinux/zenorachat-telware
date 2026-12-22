import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/contacts/utils/contact_delete_batches.dart';

void main() {
  group('splitContactDeleteBatches', () {
    test('deduplicates ids and splits at the API limit of 100', () {
      final ids = <int>[
        ...List<int>.generate(105, (index) => index + 1),
        1,
        2,
        0,
        -5,
      ];

      final batches = splitContactDeleteBatches(ids);

      expect(batches, hasLength(2));
      expect(batches.first, hasLength(100));
      expect(batches.last, <int>[101, 102, 103, 104, 105]);
      expect(batches.expand((batch) => batch).toSet(), hasLength(105));
    });

    test('returns an empty result when no valid id is selected', () {
      expect(splitContactDeleteBatches(<int>[0, -1, 0]), isEmpty);
    });

    test('rejects a configured batch size above the endpoint limit', () {
      expect(
        () => splitContactDeleteBatches(<int>[1], batchSize: 101),
        throwsArgumentError,
      );
    });
  });
}
