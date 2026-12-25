import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/models/sticker_models.dart';

void main() {
  group('bundled greeting sticker asset allowlist', () {
    test('accepts a TGS asset under assets/tgs', () {
      expect(
        isSendableZenoraGreetingStickerAsset('assets/tgs/hello_cat.tgs'),
        isTrue,
      );
    });

    test('normalizes Windows separators', () {
      expect(
        isSendableZenoraGreetingStickerAsset(r'assets\tgs\hello_cat.tgs'),
        isTrue,
      );
    });

    test('rejects paths outside the bundled TGS directory', () {
      expect(
        isSendableZenoraGreetingStickerAsset('uploads/stickers/hello_cat.tgs'),
        isFalse,
      );
      expect(
        isSendableZenoraGreetingStickerAsset('../assets/tgs/hello_cat.tgs'),
        isFalse,
      );
    });

    test('rejects non-TGS and unsafe file names', () {
      expect(
        isSendableZenoraGreetingStickerAsset('assets/tgs/hello_cat.webp'),
        isFalse,
      );
      expect(
        isSendableZenoraGreetingStickerAsset('assets/tgs/hello cat.tgs'),
        isFalse,
      );
    });
  });
}
