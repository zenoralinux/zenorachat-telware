import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_message_delete_policy.dart';

void main() {
  group('Zenora message delete permission policy', () {
    test('authors can delete their own group and channel messages', () {
      expect(
        canDeleteZenoraMessage(
          isOwnMessage: true,
          chatType: ChatType.group,
        ),
        isTrue,
      );
      expect(
        canDeleteZenoraMessage(
          isOwnMessage: true,
          chatType: ChatType.channel,
        ),
        isTrue,
      );
    });

    test('either participant can delete a private-chat message', () {
      expect(
        canDeleteZenoraMessage(
          isOwnMessage: false,
          chatType: ChatType.private,
        ),
        isTrue,
      );
    });

    test('ordinary members cannot delete another member message in a group', () {
      expect(
        canDeleteZenoraMessage(
          isOwnMessage: false,
          chatType: ChatType.group,
        ),
        isFalse,
      );
    });

    test('channel owners and site admins can delete another author post', () {
      expect(
        canDeleteZenoraMessage(
          isOwnMessage: false,
          chatType: ChatType.channel,
          isRoomOwner: true,
        ),
        isTrue,
      );
      expect(
        canDeleteZenoraMessage(
          isOwnMessage: false,
          chatType: ChatType.channel,
          isSiteAdmin: true,
        ),
        isTrue,
      );
    });

    test('moderator delete permission applies to both groups and channels', () {
      for (final type in <ChatType>[ChatType.group, ChatType.channel]) {
        expect(
          canDeleteZenoraMessage(
            isOwnMessage: false,
            chatType: type,
            canDeleteMessages: true,
          ),
          isTrue,
        );
      }
    });

    test('Saved Messages remains limited to the account owner', () {
      expect(
        canDeleteZenoraMessage(
          isOwnMessage: false,
          chatType: ChatType.private,
          isSavedMessages: true,
          isSiteAdmin: true,
        ),
        isFalse,
      );
      expect(
        canDeleteZenoraMessage(
          isOwnMessage: true,
          chatType: ChatType.private,
          isSavedMessages: true,
        ),
        isTrue,
      );
    });

    test('unknown room context fails closed for messages by other users', () {
      expect(
        canDeleteZenoraMessage(
          isOwnMessage: false,
          chatType: null,
          isSiteAdmin: true,
        ),
        isFalse,
      );
    });
  });
}
