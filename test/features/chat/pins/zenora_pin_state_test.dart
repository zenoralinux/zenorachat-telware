import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';

void main() {
  group('Zenora message pin state', () {
    late ProviderContainer container;

    setUp(() {
      container = ProviderContainer();
      addTearDown(container.dispose);
    });

    test('server state updates are idempotent rather than toggles', () {
      final message = MessageModel(
        id: '501',
        senderId: '10',
        messageType: MessageType.normal,
        messageContentType: MessageContentType.text,
        content: TextContent('Pinned from another device'),
        timestamp: DateTime.utc(2026, 12, 7),
        userStates: <String, MessageState>{},
      );
      final chat = ChatModel(
        id: '90',
        title: 'Pin state test',
        userIds: <String>['10'],
        type: ChatType.group,
        messages: <MessageModel>[message],
      );
      final notifier = container.read(chatsViewModelProvider.notifier);
      notifier.setChats(<ChatModel>[chat]);

      expect(notifier.setMessagePinnedState('501', '90', true), isTrue);
      expect(notifier.setMessagePinnedState('501', '90', true), isTrue);
      expect(
        container.read(chatsViewModelProvider).single.messages.single.isPinned,
        isTrue,
      );

      expect(notifier.setMessagePinnedState('501', '90', false), isTrue);
      expect(notifier.setMessagePinnedState('501', '90', false), isTrue);
      expect(
        container.read(chatsViewModelProvider).single.messages.single.isPinned,
        isFalse,
      );
    });

    test('unknown room or message does not mutate pin state', () {
      final notifier = container.read(chatsViewModelProvider.notifier);
      notifier.setChats(<ChatModel>[
        ChatModel(
          id: '90',
          title: 'Pin state test',
          userIds: <String>['10'],
          type: ChatType.group,
          messages: <MessageModel>[],
        ),
      ]);

      expect(notifier.setMessagePinnedState('501', '90', true), isFalse);
      expect(notifier.setMessagePinnedState('501', '404', true), isFalse);
    });
  });
}
