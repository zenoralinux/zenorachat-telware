import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/utils/message_identity.dart';

MessageModel message({String? id, String localId = ''}) => MessageModel(
      senderId: '42',
      messageType: MessageType.normal,
      messageContentType: MessageContentType.text,
      content: TextContent('hello'),
      timestamp: DateTime.utc(2026, 12, 8),
      id: id,
      localId: localId,
      userStates: <String, MessageState>{},
    );

void main() {
  test('keeps selection identity when an optimistic message receives a server ID', () {
    final optimistic = message(localId: 'client-operation-1');
    final acknowledged = optimistic.copyWith(id: '98765');
    expect(messageIdentityKey(optimistic), messageIdentityKey(acknowledged));
    expect(sameMessageIdentity(optimistic, acknowledged), isTrue);
  });

  test('does not conflate distinct server messages without local IDs', () {
    expect(sameMessageIdentity(message(id: '100'), message(id: '101')), isFalse);
  });

  test('uses the server ID when no client operation ID exists', () {
    expect(messageIdentityKey(message(id: '123')), 'server:123');
  });
}
