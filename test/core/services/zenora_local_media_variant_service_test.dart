import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:telware_cross_platform/core/services/zenora_local_media_variant_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory cacheRoot;

  setUpAll(() async {
    cacheRoot = await Directory.systemTemp.createTemp('zenora-local-media-test-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      pathProviderChannel,
      (call) async => cacheRoot.path,
    );
  });

  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    if (await cacheRoot.exists()) {
      await cacheRoot.delete(recursive: true);
    }
  });

  tearDown(() async {
    await ZenoraLocalMediaVariantService.instance.clearVariantCache();
  });

  Uint8List fixtureBytes() {
    final source = img.Image(width: 640, height: 320, numChannels: 3);
    for (var y = 0; y < source.height; y++) {
      for (var x = 0; x < source.width; x++) {
        source.setPixelRgb(x, y, x % 255, y % 255, 128);
      }
    }
    return Uint8List.fromList(img.encodeJpg(source, quality: 90));
  }

  test('contain variant keeps aspect ratio and is persisted locally', () async {
    final service = ZenoraLocalMediaVariantService.instance;
    final variant = await service.createVariantFromBytes(
      bytes: fixtureBytes(),
      cacheKey: 'contain-fixture',
      maxWidth: 160,
      maxHeight: 160,
      fit: 'contain',
    );

    expect(variant, isNotNull);
    expect(await variant!.exists(), isTrue);
    final decoded = img.decodeImage(await variant.readAsBytes());
    expect(decoded, isNotNull);
    expect(decoded!.width, 160);
    expect(decoded.height, 80);
  });

  test('cover variant crops to exact target bounds and reuses the same cache file',
      () async {
    final service = ZenoraLocalMediaVariantService.instance;
    final bytes = fixtureBytes();
    final first = await service.createVariantFromBytes(
      bytes: bytes,
      cacheKey: 'cover-fixture',
      maxWidth: 96,
      maxHeight: 96,
      fit: 'cover',
    );
    final second = await service.createVariantFromBytes(
      bytes: bytes,
      cacheKey: 'cover-fixture',
      maxWidth: 96,
      maxHeight: 96,
      fit: 'cover',
    );

    expect(first, isNotNull);
    expect(second, isNotNull);
    expect(first!.path, second!.path);
    final decoded = img.decodeImage(await first.readAsBytes());
    expect(decoded, isNotNull);
    expect(decoded!.width, 96);
    expect(decoded.height, 96);
  });

  test('file-based variant invalidates when the local source changes', () async {
    final service = ZenoraLocalMediaVariantService.instance;
    final source = File(cacheRoot.path + '/source.jpg');
    await source.writeAsBytes(fixtureBytes(), flush: true);

    final first = await service.createVariantFromFile(
      sourcePath: source.path,
      cacheKey: 'local-source-fixture',
      maxWidth: 120,
      maxHeight: 120,
      fit: 'contain',
    );
    expect(first, isNotNull);

    await Future<void>.delayed(const Duration(milliseconds: 20));
    final changed = img.Image(width: 320, height: 320, numChannels: 3);
    changed.clear(img.ColorRgb8(20, 80, 140));
    await source.writeAsBytes(img.encodeJpg(changed, quality: 90), flush: true);

    final second = await service.createVariantFromFile(
      sourcePath: source.path,
      cacheKey: 'local-source-fixture',
      maxWidth: 120,
      maxHeight: 120,
      fit: 'contain',
    );
    expect(second, isNotNull);
    expect(second!.path, isNot(first!.path));
  });
}
