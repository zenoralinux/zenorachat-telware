import 'package:flutter_test/flutter_test.dart';
import 'dart:io';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';

class _TestPathProviderPlatform extends PathProviderPlatform {
  _TestPathProviderPlatform(this.supportPath);

  final String supportPath;

  @override
  Future<String?> getApplicationSupportPath() async => supportPath;
}

int _legacyStickerHash(String value) {
  var hash = 0x811c9dc5;
  for (final unit in value.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash;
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

  test('uses a wider cache key to reduce collisions', () {
    final key = stickerCacheFileNameFor(
      'https://example.test/uploads/stickers/animals/cat.webp',
      'animals/cat.webp',
    );
    expect(key, matches(RegExp(r'^sticker_[0-9a-f]{16}$')));
  });

  test('restores legacy cache filenames after the cache-key upgrade', () async {
    const url = 'https://example.test/uploads/stickers/animals/cat.webp';
    const identity = 'animals/cat.webp';
    final cacheDirectory = Directory('${supportDirectory.path}/zenora-stickers');
    await cacheDirectory.create(recursive: true);
    final legacyKey = _legacyStickerHash('$url|$identity').toRadixString(16);
    final legacyFile = File('${cacheDirectory.path}/sticker_$legacyKey.webp');
    await legacyFile.writeAsBytes(<int>[
      ...'RIFF'.codeUnits,
      0x00, 0x00, 0x00, 0x00,
      ...'WEBP'.codeUnits,
    ], flush: true);

    final restored = await findCachedStickerFile(url, identity);
    expect(restored, legacyFile.path);
  });

  test('invalidates a corrupt sticker cache entry', () async {
    const url = 'https://example.test/uploads/stickers/animals/cat.webp';
    const identity = 'animals/cat.webp';
    final cacheDirectory = Directory('${supportDirectory.path}/zenora-stickers');
    await cacheDirectory.create(recursive: true);
    final cachedFile = File(
      '${cacheDirectory.path}/${stickerCacheFileNameFor(url, identity)}.webp',
    );
    await cachedFile.writeAsBytes(<int>[1, 2, 3, 4], flush: true);

    expect(await findCachedStickerFile(url, identity), isNull);
    await cachedFile.writeAsBytes(<int>[
      ...'RIFF'.codeUnits,
      0x00, 0x00, 0x00, 0x00,
      ...'WEBP'.codeUnits,
    ], flush: true);
    await invalidateCachedStickerFile(url, identity);
    expect(await cachedFile.exists(), isFalse);
  });
}