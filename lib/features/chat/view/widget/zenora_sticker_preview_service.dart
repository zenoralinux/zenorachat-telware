import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Creates and stores alpha-preserving sticker previews on the device.
///
/// Raster formats are decoded locally in a worker isolate. WEBM and TGS frames
/// are captured from their real Flutter renderers by StickerLocalMediaRenderer,
/// then persisted through saveRenderedPreview.
class ZenoraStickerPreviewService {
  ZenoraStickerPreviewService._();

  static const int maxPreviewEdge = 200;
  static const int _cacheVersion = 2;
  static const int maxPreviewBytes = 1024 * 1024;
  static const int _cacheSoftLimitBytes = 48 * 1024 * 1024;
  static const int _cacheTargetBytes = 40 * 1024 * 1024;

  static final Map<String, Future<String?>> _pending = <String, Future<String?>>{};

  /// Returns a valid cached PNG path, or null when no local preview exists.
  static Future<String?> cachedPreviewPath(String sourcePath) async {
    final source = File(sourcePath);
    if (!await source.exists()) return null;

    try {
      final key = await _sourceKey(source);
      final destination = await _previewFile(key);
      if (!await destination.exists()) return null;

      final bytes = await destination.readAsBytes();
      if (!_hasPngSignature(bytes) || bytes.length < 24) {
        await destination.delete();
        return null;
      }
      final decoded = img.decodePng(bytes);
      final width = _readPngDimension(bytes, 16);
      final height = _readPngDimension(bytes, 20);
      if (decoded == null || !_hasVisiblePixels(decoded) ||
          width <= 0 || height <= 0 ||
          math.max(width, height) > maxPreviewEdge) {
        await destination.delete();
        return null;
      }
      return destination.path;
    } catch (error) {
      debugPrint('Sticker preview cache lookup failed: $error');
      return null;
    }
  }

  /// Builds a local preview for raster stickers. Animated GIF/WebP files use
  /// frame zero. WEBM and TGS are captured from their actual renderers.
  static Future<String?> ensureRasterPreview(String sourcePath) async {
    final normalizedPath = sourcePath.trim();
    if (normalizedPath.isEmpty) return null;

    final existing = _pending[normalizedPath];
    if (existing != null) return existing;

    final task = _ensureRasterPreview(normalizedPath);
    _pending[normalizedPath] = task;
    try {
      return await task;
    } finally {
      if (identical(_pending[normalizedPath], task)) {
        _pending.remove(normalizedPath);
      }
    }
  }

  static Future<String?> _ensureRasterPreview(String sourcePath) async {
    final source = File(sourcePath);
    if (!await source.exists() || await source.length() <= 0) return null;

    final cached = await cachedPreviewPath(sourcePath);
    if (cached != null) return cached;

    final extension = p.extension(sourcePath).toLowerCase();
    const rasterExtensions = <String>{
      '.webp', '.png', '.gif', '.jpg', '.jpeg', '.bmp',
    };
    if (!rasterExtensions.contains(extension)) return null;

    try {
      final sourceBytes = await source.readAsBytes();
      final previewBytes = await compute<Uint8List, Uint8List?>(
        _encodeRasterStickerPreview,
        sourceBytes,
      );
      if (previewBytes == null || previewBytes.isEmpty) return null;
      return saveRenderedPreview(
        sourcePath: sourcePath,
        pngBytes: previewBytes,
      );
    } catch (error) {
      debugPrint('Local raster sticker preview generation failed: $error');
      return null;
    }
  }

  /// Pure decoder entry point, also used by unit tests.
  ///
  /// The local image decoder keeps the source alpha channel and selects the
  /// first frame of animated raster files. No background is composited.
  static Uint8List? createRasterPreviewBytes(Uint8List sourceBytes) {
    return _encodeRasterStickerPreview(sourceBytes);
  }

  /// Converts an RGBA frame returned by FVP into an alpha-preserving PNG.
  static Future<String?> saveRgbaPreview({
    required String sourcePath,
    required int width,
    required int height,
    required Uint8List rgbaBytes,
  }) async {
    if (width <= 0 || height <= 0 ||
        rgbaBytes.lengthInBytes != width * height * 4) {
      return null;
    }
    try {
      final frame = img.Image.fromBytes(
        width: width,
        height: height,
        bytes: rgbaBytes.buffer,
        bytesOffset: rgbaBytes.offsetInBytes,
        numChannels: 4,
        order: img.ChannelOrder.rgba,
      );
      final pngBytes = Uint8List.fromList(img.encodePng(frame, level: 8));
      return saveRenderedPreview(sourcePath: sourcePath, pngBytes: pngBytes);
    } catch (error) {
      debugPrint('FVP WEBM snapshot conversion failed: $error');
      return null;
    }
  }

  /// Persists a PNG captured from a Flutter renderer (Lottie/TGS) or FVP.
  /// The image is validated and bounded before it reaches the disk cache.
  static Future<String?> saveRenderedPreview({
    required String sourcePath,
    required Uint8List pngBytes,
  }) async {
    if (sourcePath.trim().isEmpty ||
        pngBytes.isEmpty ||
        pngBytes.length > maxPreviewBytes * 2 ||
        !_hasPngSignature(pngBytes)) {
      return null;
    }

    try {
      final decoded = img.decodePng(pngBytes);
      if (decoded == null || decoded.width <= 0 || decoded.height <= 0 ||
          !_hasVisiblePixels(decoded)) {
        return null;
      }

      final bounded = _resizeToMaxEdge(decoded, maxPreviewEdge);
      final normalizedBytes = Uint8List.fromList(
        img.encodePng(bounded, level: 8),
      );
      if (normalizedBytes.isEmpty || normalizedBytes.length > maxPreviewBytes) {
        return null;
      }

      final source = File(sourcePath);
      if (!await source.exists()) return null;
      final key = await _sourceKey(source);
      final destination = await _previewFile(key);
      final temporary = File(
        destination.path + '.' +
            DateTime.now().microsecondsSinceEpoch.toString() + '.part',
      );

      await temporary.writeAsBytes(normalizedBytes, flush: true);
      if (await destination.exists()) {
        await destination.delete();
      }
      final saved = await temporary.rename(destination.path);
      await _prunePreviewCache(destination.parent, saved.path);
      return saved.path;
    } catch (error) {
      debugPrint('Saving local sticker preview failed: $error');
      return null;
    }
  }

  static Future<File> _previewFile(String key) async {
    final support = await getApplicationSupportDirectory();
    final directory = Directory(
      p.join(support.path, 'zenora-stickers', 'previews'),
    );
    await directory.create(recursive: true);
    return File(p.join(directory.path, 'sticker_' + key + '.png'));
  }

  /// Metadata-keyed cache identity. Original sticker files are immutable cache
  /// entries; size and modification time invalidate previews when replaced.
  static Future<String> _sourceKey(File source) async {
    final stat = await source.stat();
    final identity = 'preview-v$_cacheVersion|' +
        source.absolute.path + '|' +
        stat.size.toString() + '|' +
        stat.modified.microsecondsSinceEpoch.toString();
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(identity)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  static Future<void> _prunePreviewCache(
    Directory directory,
    String protectedPath,
  ) async {
    try {
      final entries = <({File file, int size, DateTime modified})>[];
      var totalBytes = 0;
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File) continue;
        final stat = await entity.stat();
        if (stat.type != FileSystemEntityType.file) continue;
        entries.add((
          file: entity,
          size: stat.size,
          modified: stat.modified,
        ));
        totalBytes += stat.size;
      }
      if (totalBytes <= _cacheSoftLimitBytes) return;

      entries.sort((a, b) => a.modified.compareTo(b.modified));
      for (final entry in entries) {
        if (totalBytes <= _cacheTargetBytes) break;
        if (entry.file.path == protectedPath) continue;
        try {
          if (await entry.file.exists()) {
            await entry.file.delete();
            totalBytes -= entry.size;
          }
        } catch (_) {}
      }
    } catch (error) {
      debugPrint('Sticker preview cache cleanup skipped: $error');
    }
  }

  static bool _hasVisiblePixels(img.Image image) {
    for (final pixel in image) {
      if (pixel.a > 0) return true;
    }
    return false;
  }

  static bool _hasPngSignature(List<int> bytes) {
    return bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4e &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0d &&
        bytes[5] == 0x0a &&
        bytes[6] == 0x1a &&
        bytes[7] == 0x0a;
  }

  static int _readPngDimension(List<int> bytes, int offset) {
    if (bytes.length < offset + 4) return 0;
    return (bytes[offset] << 24) |
        (bytes[offset + 1] << 16) |
        (bytes[offset + 2] << 8) |
        bytes[offset + 3];
  }

  static img.Image _resizeToMaxEdge(img.Image source, int maxEdge) {
    final longest = math.max(source.width, source.height);
    if (longest <= maxEdge) return source;
    final scale = maxEdge / longest;
    return img.copyResize(
      source,
      width: math.max(1, (source.width * scale).round()),
      height: math.max(1, (source.height * scale).round()),
      interpolation: img.Interpolation.average,
    );
  }
}

Uint8List? _encodeRasterStickerPreview(Uint8List sourceBytes) {
  try {
    final decoded = img.decodeImage(sourceBytes);
    if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
      return null;
    }
    final oriented = img.bakeOrientation(decoded);
    final longest = math.max(oriented.width, oriented.height);
    final bounded = longest <= ZenoraStickerPreviewService.maxPreviewEdge
        ? oriented
        : img.copyResize(
            oriented,
            width: math.max(
              1,
              (oriented.width *
                      ZenoraStickerPreviewService.maxPreviewEdge /
                      longest)
                  .round(),
            ),
            height: math.max(
              1,
              (oriented.height *
                      ZenoraStickerPreviewService.maxPreviewEdge /
                      longest)
                  .round(),
            ),
            interpolation: img.Interpolation.average,
          );
    return Uint8List.fromList(img.encodePng(bounded, level: 8));
  } catch (error) {
    debugPrint('Sticker raster decoder rejected the source: $error');
    return null;
  }
}
