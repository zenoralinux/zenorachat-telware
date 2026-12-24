import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:telware_cross_platform/core/services/media/zenora_media_processor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory sourceDirectory;
  late Directory cacheDirectory;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('zenora-media-test-');
    sourceDirectory = Directory('${root.path}/source');
    cacheDirectory = Directory('${root.path}/cache');
    await sourceDirectory.create(recursive: true);
    await cacheDirectory.create(recursive: true);
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('photo preparation makes a bounded upload, 200px preview and exact 30px chat thumbnail', () async {
    final source = File('${sourceDirectory.path}/sample.png');
    final original = img.Image(width: 320, height: 180);
    await source.writeAsBytes(img.encodePng(original), flush: true);

    final processor = ZenoraMediaProcessor(cacheDirectory: cacheDirectory);
    final bundle = await processor.preparePhoto(source.path);

    expect(bundle, isNotNull);
    expect(bundle!.mediaKind, 'photo');
    expect(await bundle.uploadFile.length(), lessThanOrEqualTo(await source.length()));
    expect(bundle.manifest['client_derivatives_version'], 1);
    expect(bundle.manifest['media_kind'], 'photo');

    final derivatives = bundle.manifest['derivatives'] as Map;
    expect((derivatives['chat_list'] as Map)['width'], 30);
    expect((derivatives['chat_list'] as Map)['height'], 30);

    final preview = derivatives['preview'] as Map;
    expect((preview['width'] as int), lessThanOrEqualTo(200));
    expect((preview['height'] as int), lessThanOrEqualTo(200));

    final uploadedImage = img.decodeImage(await bundle.uploadFile.readAsBytes());
    final chatImage = img.decodeImage(
      await bundle.derivativeFiles['chat_list']!.readAsBytes(),
    );
    expect(uploadedImage, isNotNull);
    expect(chatImage?.width, 30);
    expect(chatImage?.height, 30);
    final previewImage = img.decodeImage(
      await bundle.derivativeFiles['preview']!.readAsBytes(),
    );
    expect(previewImage, isNotNull);
    expect(math.max(previewImage!.width, previewImage.height), lessThanOrEqualTo(200));

    final cachedAgain = await processor.preparePhoto(source.path);
    expect(cachedAgain, isNotNull);
    expect(cachedAgain!.uploadFile.path, bundle.uploadFile.path);
  });

  test('GIF preparation keeps the animated source bytes as the upload', () async {
    final source = File('${sourceDirectory.path}/sample.gif');
    final animatedSource = img.Image(width: 96, height: 64);
    final originalBytes = img.encodeGif(animatedSource);
    await source.writeAsBytes(originalBytes, flush: true);

    final processor = ZenoraMediaProcessor(cacheDirectory: cacheDirectory);
    final bundle = await processor.prepareGif(source.path);

    expect(bundle, isNotNull);
    expect(bundle!.mediaKind, 'gif');
    expect(bundle.uploadFile.path, source.path);
    expect(await bundle.uploadFile.readAsBytes(), originalBytes);
    expect(bundle.manifest['media_kind'], 'gif');
    expect(bundle.derivativeFiles.containsKey('preview'), isTrue);
    expect(bundle.derivativeFiles.containsKey('chat_list'), isTrue);
    final previewImage = img.decodeImage(
      await bundle.derivativeFiles['preview']!.readAsBytes(),
    );
    expect(previewImage, isNotNull);
    expect(math.max(previewImage!.width, previewImage.height), lessThanOrEqualTo(200));
  });
}
