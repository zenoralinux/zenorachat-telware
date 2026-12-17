import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

MessageModel message({
  String text = 'stable',
  bool pinned = false,
  Map<String, MessageState>? states,
}) =>
    MessageModel(
      id: '42',
      senderId: '7',
      messageType: MessageType.normal,
      messageContentType: MessageContentType.text,
      content: TextContent(text),
      timestamp: DateTime.utc(2026, 12, 17, 10),
      userStates: states ?? <String, MessageState>{'9': MessageState.read},
      threadMessages: <String>['51', '52'],
      isPinned: pinned,
    );

ChatModel chat({String title = 'Room', List<MessageModel>? messages}) =>
    ChatModel(
      title: title,
      userIds: <String>['7', '9'],
      admins: <String>['7'],
      creators: <String>['7'],
      type: ChatType.private,
      id: '100',
      messages: messages ?? <MessageModel>[message()],
    );

UserModel user({String firstName = 'Ali'}) => UserModel(
      username: 'ali',
      screenFirstName: firstName,
      screenLastName: 'Test',
      email: 'ali@example.test',
      photo: '/uploads/ali.jpg',
      status: '',
      bio: '',
      maxFileSize: 1024,
      automaticDownloadEnable: true,
      lastSeenPrivacy: 'contacts',
      readReceiptsEnablePrivacy: true,
      storiesPrivacy: 'contacts',
      picturePrivacy: 'contacts',
      invitePermissionsPrivacy: 'contacts',
      phone: '',
      id: '9',
    );

void main() {
  group('chat snapshot equality', () {
    test('messages compare content and collection values, not identities', () {
      final first = message();
      final second = message(states: <String, MessageState>{
        '9': MessageState.read,
      });

      expect(first, second);
      expect(first.hashCode, second.hashCode);
    });

    test('message render-relevant changes are detected', () {
      expect(message(), isNot(message(pinned: true)));
      expect(message(), isNot(message(text: 'updated')));
    });

    test('chat compares nested message and room lists by value', () {
      final first = chat();
      final second = chat(
        messages: <MessageModel>[
          message(states: <String, MessageState>{'9': MessageState.read}),
        ],
      );

      expect(first, second);
      expect(first.hashCode, second.hashCode);
    });
  });

  group('chat provider refresh deduplication', () {
    test('unchanged room refresh preserves provider state identity', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(chatsViewModelProvider.notifier);

      expect(notifier.setChats(<ChatModel>[chat()]), isTrue);
      final firstState = container.read(chatsViewModelProvider);

      expect(notifier.setChats(<ChatModel>[chat()]), isFalse);
      expect(identical(container.read(chatsViewModelProvider), firstState),
          isTrue);
    });

    test('unchanged profile refresh does not invalidate cached user requests',
        () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(chatsViewModelProvider.notifier);

      expect(notifier.setOtherUsers(<String, UserModel>{'9': user()}), isTrue);
      final cachedUser = notifier.getOtherUsers()['9'];

      expect(
        notifier.setOtherUsers(<String, UserModel>{'9': user()}),
        isFalse,
      );
      expect(identical(notifier.getOtherUsers()['9'], cachedUser), isTrue);
    });

    test('changed profile metadata is still applied', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(chatsViewModelProvider.notifier);

      notifier.setOtherUsers(<String, UserModel>{'9': user()});
      expect(
        notifier.setOtherUsers(
          <String, UserModel>{'9': user(firstName: 'Ali Updated')},
        ),
        isTrue,
      );
      expect(notifier.getOtherUsers()['9']!.screenFirstName, 'Ali Updated');
    });
  });
}
