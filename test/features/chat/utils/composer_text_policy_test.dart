import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/utils/composer_text_policy.dart';

void main() {
  group('hasSendableComposerText', () {
    test('rejects empty and whitespace-only drafts', () {
      expect(hasSendableComposerText(''), isFalse);
      expect(hasSendableComposerText('   \n\t  '), isFalse);
    });

    test('accepts ordinary and multiline text without changing its content', () {
      const draft = '  first line  \nsecond line  ';
      expect(hasSendableComposerText(draft), isTrue);
      expect(draft, '  first line  \nsecond line  ');
    });
  });
}
