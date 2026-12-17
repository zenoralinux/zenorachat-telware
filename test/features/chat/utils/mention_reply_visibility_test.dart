import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/utils/mention_reply_visibility.dart';

void main() {
  group('Mention & Reply jump shortcut visibility', () {
    test('is enabled for group chats', () {
      expect(shouldShowMentionReplyJump(ChatType.group), isTrue);
    });

    test('is disabled for private chats', () {
      expect(shouldShowMentionReplyJump(ChatType.private), isFalse);
    });

    test('is disabled for channels', () {
      expect(shouldShowMentionReplyJump(ChatType.channel), isFalse);
    });
  });
}
