import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';

MessageModel _message(String id) => MessageModel(
      id: id,
      localId: 'local-$id',
      senderId: '7',
      messageType: MessageType.normal,
      messageContentType: MessageContentType.text,
      timestamp: DateTime.utc(2026, 12, 23, 12, int.parse(id)),
      userStates: <String, MessageState>{},
    );

void main() {
  test('deleting a server message publishes a fresh immutable chat snapshot', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(chatsViewModelProvider.notifier);
    notifier.addChat(
      ChatModel(
        id: '42',
        title: 'Deletion test',
        userIds: <String>['7', '8'],
        type: ChatType.private,
        messages: <MessageModel>[_message('1'), _message('2')],
      ),
    );

    final previousChat = container.read(chatsViewModelProvider).single;
    final previousMessages = previousChat.messages;

    notifier.deleteMessage('2', '42');

    final currentChat = container.read(chatsViewModelProvider).single;
    expect(currentChat, isNot(same(previousChat)));
    expect(currentChat.messages, isNot(same(previousMessages)));
    expect(currentChat.messages.map((message) => message.id), <String>['1']);
    // The old snapshot remains intact; deletion must not mutate it in place.
    expect(previousMessages.map((message) => message.id), <String>['1', '2']);
  });

  test('deletion also accepts a pending local message ID', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(chatsViewModelProvider.notifier);
    notifier.addChat(
      ChatModel(
        id: '43',
        title: 'Local deletion test',
        userIds: <String>['7'],
        type: ChatType.private,
        messages: <MessageModel>[_message('3')],
      ),
    );

    notifier.deleteMessage('local-3', '43');
    expect(container.read(chatsViewModelProvider).single.messages, isEmpty);
  });
}
