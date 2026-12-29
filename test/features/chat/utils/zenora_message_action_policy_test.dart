import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_message_delete_policy.dart';

void main() {
  group('Zenora message action permissions', () {
    group('Delete', () {
      test('keeps own-message deletion available', () {
        expect(
          canDeleteZenoraMessage(
            isOwnMessage: true,
            chatType: ChatType.group,
          ),
          isTrue,
        );
      });

      test('hides deletion of other members messages without permission', () {
        expect(
          canDeleteZenoraMessage(
            isOwnMessage: false,
            chatType: ChatType.channel,
          ),
          isFalse,
        );
      });

      test('shows deletion when the room permission is granted', () {
        expect(
          canDeleteZenoraMessage(
            isOwnMessage: false,
            chatType: ChatType.group,
            canDeleteMessages: true,
          ),
          isTrue,
        );
      });
    });

    group('Edit', () {
      test('keeps own-message editing available', () {
        expect(
          canEditZenoraMessage(
            isOwnMessage: true,
            chatType: ChatType.group,
          ),
          isTrue,
        );
      });

      test('hides editing of other members messages without permission', () {
        expect(
          canEditZenoraMessage(
            isOwnMessage: false,
            chatType: ChatType.group,
          ),
          isFalse,
        );
      });

      test('shows editing for a delegated editor', () {
        expect(
          canEditZenoraMessage(
            isOwnMessage: false,
            chatType: ChatType.channel,
            canEditMessages: true,
          ),
          isTrue,
        );
      });
    });

    group('Pin', () {
      test('hides Pin/Unpin in rooms without pin permission', () {
        expect(
          canPinZenoraMessage(chatType: ChatType.group),
          isFalse,
        );
        expect(
          canPinZenoraMessage(chatType: ChatType.channel),
          isFalse,
        );
      });

      test('shows Pin/Unpin for delegated pin admins', () {
        expect(
          canPinZenoraMessage(
            chatType: ChatType.group,
            canPinMessages: true,
          ),
          isTrue,
        );
      });

      test('preserves private-chat pin behavior', () {
        expect(
          canPinZenoraMessage(chatType: ChatType.private),
          isTrue,
        );
      });
    });
  });
}
