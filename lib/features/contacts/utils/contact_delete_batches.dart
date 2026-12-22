List<List<int>> splitContactDeleteBatches(
  Iterable<int> userIds, {
  int batchSize = 100,
}) {
  if (batchSize <= 0 || batchSize > 100) {
    throw ArgumentError.value(batchSize, 'batchSize', 'Must be between 1 and 100.');
  }

  final uniqueIds = <int>[];
  final seen = <int>{};
  for (final id in userIds) {
    if (id > 0 && seen.add(id)) uniqueIds.add(id);
  }

  final result = <List<int>>[];
  for (var offset = 0; offset < uniqueIds.length; offset += batchSize) {
    final end = (offset + batchSize < uniqueIds.length)
        ? offset + batchSize
        : uniqueIds.length;
    result.add(List<int>.unmodifiable(uniqueIds.sublist(offset, end)));
  }
  return List<List<int>>.unmodifiable(result);
}
