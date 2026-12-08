import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';

MessageModel _message({
  Map<String, MessageState> states = const <String, MessageState>{},
  int readByCount = 0,
  bool isReadBySomeone = false,
}) {
  return MessageModel(
    senderId: '10',
    id: '100',
    messageType: MessageType.normal,
    messageContentType: MessageContentType.text,
    content: TextContent('receipt test'),
    timestamp: DateTime.utc(2026, 1, 1),
    userStates: Map<String, MessageState>.from(states),
    readByCount: readByCount,
    isReadBySomeone: isReadBySomeone,
  );
}

void main() {
  test('an empty user-state map is not a read receipt', () {
    final message = _message();
    expect(message.isReadByAll(), isFalse);
    expect(message.hasReadReceipt, isFalse);
    expect(getMessageStateIcon(message), Icons.check);
  });

  test('one explicit reader is enough for the double-check state', () {
    final message = _message(readByCount: 1, isReadBySomeone: true);
    expect(message.hasReadReceipt, isTrue);
    expect(getMessageStateIcon(message), Icons.done_all);
  });

  test('private read state from a peer also produces double checks', () {
    final message = _message(
      states: <String, MessageState>{'20': MessageState.read},
    );
    expect(message.hasReadReceipt, isTrue);
    expect(getMessageStateIcon(message), Icons.done_all);
  });
}
