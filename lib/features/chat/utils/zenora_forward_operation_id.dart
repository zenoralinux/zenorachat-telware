/// Builds the persistent storage key for one logical forwarding action.
///
/// The key remains stable across retries, but the operation ID stored under
/// this key is random and is cleared after the complete action succeeds. This
/// lets a user intentionally forward the same messages again later.
String buildZenoraForwardOperationStorageKey({
  required int sourceRoomId,
  required int targetRoomId,
  required List<int> messageIds,
}) {
  if (sourceRoomId <= 0 ||
      targetRoomId <= 0 ||
      messageIds.isEmpty ||
      messageIds.any((id) => id <= 0)) {
    throw ArgumentError('A source, destination, and valid message IDs are required.');
  }

  final normalizedIds = messageIds.toSet().toList()..sort();
  if (normalizedIds.length != messageIds.length) {
    throw ArgumentError('Forwarding operation IDs must be unique.');
  }

  return 'zenorachat-forward-pending-v1:$sourceRoomId:$targetRoomId:${normalizedIds.join(",")}';
}
