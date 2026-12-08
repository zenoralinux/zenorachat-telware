import 'package:telware_cross_platform/core/models/message_model.dart';

String messageIdentityKey(MessageModel message) {
  if (message.localId.isNotEmpty) return 'local:${message.localId}';
  final serverId = (message.id ?? '').trim();
  return serverId.isEmpty ? '' : 'server:$serverId';
}

bool sameMessageIdentity(MessageModel left, MessageModel right) {
  if (left.localId.isNotEmpty && right.localId.isNotEmpty) {
    return left.localId == right.localId;
  }
  if (left.id != null && right.id != null) return left.id == right.id;
  return identical(left, right);
}
