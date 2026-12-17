import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_message_selection.dart';

MessageModel message({
  String? id,
  String localId = '',
  String text = 'Message',
}) {
  return MessageModel(
    id: id,
    localId: localId,
    senderId: 'user-1',
    messageType: MessageType.normal,
    messageContentType: MessageContentType.text,
    content: TextContent(text),
    timestamp: DateTime.utc(2026, 12, 17),
    userStates: {},
  );
}

void main() {
  group('ChatMessageSelection', () {
    test('supports multiple selections and toggles each message independently', () {
      final first = message(id: '101');
      final second = message(id: '102');
      final third = message(id: '103');

      var selected = <MessageModel>[];
      selected = ChatMessageSelection.toggle(selected, first);
      selected = ChatMessageSelection.toggle(selected, second);
      selected = ChatMessageSelection.toggle(selected, third);

      expect(selected, <MessageModel>[first, second, third]);
      expect(ChatMessageSelection.contains(selected, second), isTrue);

      selected = ChatMessageSelection.toggle(selected, second);
      expect(selected, <MessageModel>[first, third]);
      expect(ChatMessageSelection.contains(selected, second), isFalse);
    });

    test('server identity deduplicates refreshed objects with different local aliases', () {
      final original = message(id: '205', localId: 'optimistic-a');
      final refreshed = message(id: '205', localId: 'server-copy-b');

      final selected = ChatMessageSelection.toggle(<MessageModel>[], original);
      final toggled = ChatMessageSelection.toggle(selected, refreshed);

      expect(toggled, isEmpty);
    });

    test('reconciles selection to the newest message instances', () {
      final first = message(id: '301', localId: 'local-301');
      final second = message(id: '302', localId: 'local-302');
      final updatedFirst = message(
        id: '301',
        localId: 'changed-local-alias',
        text: 'Updated message',
      );

      final reconciled = ChatMessageSelection.reconcile(
        <MessageModel>[first, second],
        <MessageModel>[updatedFirst, second],
      );

      expect(reconciled, hasLength(2));
      expect(identical(reconciled.first, updatedFirst), isTrue);
      expect(reconciled.first.content?.getContent(), 'Updated message');
    });

    test('retains optimistic selection through matching local ID', () {
      final optimistic = message(localId: 'pending-1');
      final refreshed = message(id: '401', localId: 'pending-1');

      final reconciled = ChatMessageSelection.reconcile(
        <MessageModel>[optimistic],
        <MessageModel>[refreshed],
      );

      expect(reconciled, <MessageModel>[refreshed]);
    });

    test('drops selections whose messages disappeared and ignores identity-less rows', () {
      final removed = message(id: '501');
      final identityLess = message();

      final selected = ChatMessageSelection.toggle(<MessageModel>[], removed);
      expect(
        ChatMessageSelection.toggle(selected, identityLess),
        <MessageModel>[removed],
      );
      expect(
        ChatMessageSelection.reconcile(selected, <MessageModel>[]),
        isEmpty,
      );
    });
  });
}
