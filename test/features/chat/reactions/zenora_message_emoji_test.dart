import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_message_emoji.dart';

void main() {
  group('single-emoji text message detection', () {
    test('accepts one emoji grapheme including joined and variation sequences', () {
      expect(isSingleEmojiMessageText('❤️'), isTrue);
      expect(isSingleEmojiMessageText('👨‍👩‍👧‍👦'), isTrue);
      expect(isSingleEmojiMessageText('🇩🇪'), isTrue);
      expect(isSingleEmojiMessageText('1️⃣'), isTrue);
    });

    test('rejects ordinary text and multiple or mixed emoji content', () {
      expect(isSingleEmojiMessageText('hello'), isFalse);
      expect(isSingleEmojiMessageText('🔥🔥'), isFalse);
      expect(isSingleEmojiMessageText('🔥 hello'), isFalse);
      expect(isSingleEmojiMessageText('1'), isFalse);
      expect(isSingleEmojiMessageText('   '), isFalse);
    });
  });
}
