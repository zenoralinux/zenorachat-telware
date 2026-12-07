import 'package:uuid/uuid.dart';

/// Produces a stable key for retrying the exact same forwarding batch.
///
/// Sorting is intentional: message selection order may vary in the UI, while
/// the server persists forwarded messages chronologically by their source IDs.
String buildZenoraForwardOperationId({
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

  final operationPayload =
      'zenorachat-forward-v1:$sourceRoomId:$targetRoomId:${normalizedIds.join(",")}';
  return const Uuid().v5(Namespace.url.value, operationPayload);
}
