import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';

class _TestPathProviderPlatform extends PathProviderPlatform {
  _TestPathProviderPlatform(this.supportPath);

  final String supportPath;

  @override
  Future<String?> getApplicationSupportPath() async => supportPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory supportDirectory;
  late PathProviderPlatform previousPlatform;

  setUp(() async {
    previousPlatform = PathProviderPlatform.instance;
    supportDirectory = await Directory.systemTemp.createTemp('zenora-sticker-cache-');
    PathProviderPlatform.instance = _TestPathProviderPlatform(supportDirectory.path);
  });

  tearDown(() async {
    PathProviderPlatform.instance = previousPlatform;
    if (await supportDirectory.exists()) {
      await supportDirectory.delete(recursive: true);
    }
  });

  test('restores a validated sticker from durable cache without network access', () async {
    const url = 'https://example.test/uploads/stickers/animals/cat.webp';
    const identity = 'animals/cat.webp';
    final cacheDirectory = Directory('${supportDirectory.path}/zenora-stickers');
    await cacheDirectory.create(recursive: true);
    final cacheBaseName = stickerCacheFileNameFor(url, identity);
    final cachedFile = File('${cacheDirectory.path}/$cacheBaseName.webp');
    await cachedFile.writeAsBytes(<int>[
      ...'RIFF'.codeUnits,
      0x00, 0x00, 0x00, 0x00,
      ...'WEBP'.codeUnits,
      ...List<int>.filled(8, 0),
    ], flush: true);

    final restored = await findCachedStickerFile(url, identity);
    expect(restored, cachedFile.path);
    expect(await File(restored!).exists(), isTrue);
  });

  test('keeps cache entries isolated by sticker identity', () async {
    const url = 'https://example.test/uploads/stickers/animals/cat.webp';
    final cacheDirectory = Directory('${supportDirectory.path}/zenora-stickers');
    await cacheDirectory.create(recursive: true);
    final cacheBaseName = stickerCacheFileNameFor(url, 'animals/cat.webp');
    final cachedFile = File('${cacheDirectory.path}/$cacheBaseName.webp');
    await cachedFile.writeAsBytes(<int>[
      ...'RIFF'.codeUnits,
      0x00, 0x00, 0x00, 0x00,
      ...'WEBP'.codeUnits,
    ], flush: true);

    expect(await findCachedStickerFile(url, 'animals/cat.webp'), cachedFile.path);
    expect(await findCachedStickerFile(url, 'animals/dog.webp'), isNull);
  });
}
