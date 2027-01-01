import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:video_thumbnail/video_thumbnail.dart';

/// Builds picker posters on the Android device from the original/local media.
///
/// The API only provides the catalog and source file URL. No preview endpoint,
/// server-side derivative or API-generated poster is used by this service.
class LocalPickerMedia {
  const LocalPickerMedia({
    required this.sourceFile,
    required this.posterFile,
    required this.isVideo,
    required this.isAnimatedImage,
  });

  final File sourceFile;
  final File posterFile;
  final bool isVideo;
  final bool isAnimatedImage;
}

class MediaPreviewCache {
  MediaPreviewCache._();

  static const int _maxSourceBytes = 24 * 1024 * 1024;

  static final MediaPreviewCache instance = MediaPreviewCache._();

  final Map<String, Future<LocalPickerMedia?>> _pending =
      <String, Future<LocalPickerMedia?>>{};
  final Map<String, Future<File?>> _sourcePending = <String, Future<File?>>{};
  DateTime? _lastPruneAt;

  Future<File> accountFile(String fileName) async {
    final directory = await _accountDirectory();
    return File(p.join(directory.path, fileName));
  }

  Future<LocalPickerMedia?> resolve({
    required String url,
    required String mime,
    String fileName = '',
    String localFilePath = '',
    int maxEdge = 192,
  }) {
    final normalizedUrl = url.trim();
    if (normalizedUrl.isEmpty && localFilePath.trim().isEmpty) {
      return Future<LocalPickerMedia?>.value(null);
    }
    final key = _stableHash(
      '${normalizedUrl}|${mime.toLowerCase()}|${fileName}|${localFilePath}',
    );
    final existing = _pending[key];
    if (existing != null) return existing;
    final future = _resolve(
      key: key,
      url: normalizedUrl,
      mime: mime,
      fileName: fileName,
      localFilePath: localFilePath,
      maxEdge: maxEdge,
    );
    _pending[key] = future;
    return future.whenComplete(() => _pending.remove(key));
  }

  Future<LocalPickerMedia?> _resolve({
    required String key,
    required String url,
    required String mime,
    required String fileName,
    required String localFilePath,
    required int maxEdge,
  }) async {
    try {
      final directory = await _accountDirectory();
      await _pruneIfDue(directory);
      final source = await _sourceFile(
        key: key,
        url: url,
        fileName: fileName,
        mime: mime,
        localFilePath: localFilePath,
        directory: directory,
      );
      if (source == null || !await source.exists()) return null;
      final sourceLength = await source.length();
      if (sourceLength <= 0 || sourceLength > _maxSourceBytes) {
        return null;
      }

      final extension = p.extension(source.path).toLowerCase();
      final normalizedMime = mime.toLowerCase();
      const videoExtensions = <String>{'.mp4', '.webm', '.mov', '.m4v'};
      final hasVideoExtension = videoExtensions.contains(extension);
      final isGifFile = extension == '.gif';
      final isWebpFile = extension == '.webp' || normalizedMime == 'image/webp';
      // The local source file extension wins over imported upload MIME. GIF
      // and WebP sources use the same shared animation budget as video tiles.
      final isVideo = hasVideoExtension ||
          (!isGifFile && !isWebpFile && normalizedMime.startsWith('video/'));
      // Do not reserve an animation slot for ordinary single-frame WebP
      // images. The header is inspected in an isolate without decoding pixels.
      final isAnimatedWebp = isWebpFile
          ? await compute<String, bool>(
              _isAnimatedWebpInWorker,
              source.path,
              debugLabel: 'Zenora WebP animation metadata',
            )
          : false;
      final isAnimatedImage = isGifFile ||
          normalizedMime == 'image/gif' ||
          isAnimatedWebp;

      final poster = File(
        p.join(directory.path, '${key}.poster.${isVideo ? 'jpg' : 'png'}'),
      );
      if (!await poster.exists() || await poster.length() <= 0) {
        final generated = isVideo
            ? await _createVideoPoster(source, poster, maxEdge)
            : await _createImagePoster(source, poster, maxEdge);
        if (!generated) return null;
      }
      if (!await poster.exists() || await poster.length() <= 0) return null;
      // Touch only cache-owned output. Never modify a caller's source file timestamp.
      await poster.setLastModified(DateTime.now());

      return LocalPickerMedia(
        sourceFile: source,
        posterFile: poster,
        isVideo: isVideo,
        isAnimatedImage: isAnimatedImage,
      );
    } catch (error) {
      debugPrint('Local picker preview generation failed: $error');
      return null;
    }
  }

  Future<File?> _sourceFile({
    required String key,
    required String url,
    required String fileName,
    required String mime,
    required String localFilePath,
    required Directory directory,
  }) {
    final local = localFilePath.trim();
    if (local.isNotEmpty) {
      final file = File(local);
      if (file.existsSync()) return Future<File?>.value(file);
    }

    final extension = _fileExtension(url, fileName, mime);
    final destination = File(p.join(directory.path, '${key}.source${extension}'));
    if (destination.existsSync() && destination.lengthSync() > 0) {
      return Future<File?>.value(destination);
    }
    final existing = _sourcePending[key];
    if (existing != null) return existing;

    final future = _downloadSource(url, destination);
    _sourcePending[key] = future;
    return future.whenComplete(() => _sourcePending.remove(key));
  }

  Future<File?> _downloadSource(String url, File destination) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || uri.scheme != 'https') {
      return null;
    }

    final temporary = File('${destination.path}.part');
    final cancelToken = CancelToken();
    try {
      if (await temporary.exists()) await temporary.delete();
      await ZenoraApiClient.instance.dio.download(
        uri.toString(),
        temporary.path,
        cancelToken: cancelToken,
        deleteOnError: true,
        onReceiveProgress: (received, total) {
          if (received > _maxSourceBytes || total > _maxSourceBytes) {
            cancelToken.cancel('PICKER_SOURCE_TOO_LARGE');
          }
        },
        options: Options(
          receiveTimeout: const Duration(seconds: 60),
          followRedirects: true,
        ),
      );
      if (!await temporary.exists()) return null;
      final length = await temporary.length();
      if (length <= 0 || length > _maxSourceBytes) {
        await temporary.delete();
        return null;
      }
      if (await destination.exists()) await destination.delete();
      return await temporary.rename(destination.path);
    } on DioException catch (error) {
      debugPrint('Picker media source download failed: ${error.message}');
      try {
        if (await temporary.exists()) await temporary.delete();
      } catch (_) {}
      return null;
    } catch (error) {
      debugPrint('Picker media source cache failed: $error');
      try {
        if (await temporary.exists()) await temporary.delete();
      } catch (_) {}
      return null;
    }
  }

  Future<bool> _createVideoPoster(
    File source,
    File destination,
    int maxEdge,
  ) async {
    try {
      if (await destination.exists()) await destination.delete();
      final generated = await VideoThumbnail.thumbnailFile(
        video: source.path,
        thumbnailPath: destination.path,
        imageFormat: ImageFormat.JPEG,
        maxWidth: maxEdge,
        quality: 78,
        timeMs: 250,
      );
      return generated != null &&
          await File(generated).exists() &&
          await File(generated).length() > 0;
    } catch (error) {
      debugPrint('Local video poster extraction failed: $error');
      return false;
    }
  }

  Future<bool> _createImagePoster(
    File source,
    File destination,
    int maxEdge,
  ) async {
    try {
      final generated = await compute<Map<String, Object>, bool>(
        _createImagePosterInWorker,
        <String, Object>{
          'sourcePath': source.path,
          'destinationPath': destination.path,
          'maxEdge': maxEdge,
        },
        debugLabel: 'Zenora local picker poster',
      );
      return generated &&
          await destination.exists() &&
          await destination.length() > 0;
    } catch (error) {
      debugPrint('Local image poster extraction failed: $error');
      return false;
    }
  }

  String _fileExtension(String url, String fileName, String mime) {
    final uri = Uri.tryParse(url);
    var extension = p.extension(uri?.path ?? '').toLowerCase();
    if (extension.isEmpty) extension = p.extension(fileName).toLowerCase();
    if (extension.isNotEmpty && extension.length <= 8) return extension;
    final normalizedMime = mime.toLowerCase();
    if (normalizedMime.contains('webm')) return '.webm';
    if (normalizedMime.contains('mp4')) return '.mp4';
    if (normalizedMime.contains('gif')) return '.gif';
    if (normalizedMime.contains('webp')) return '.webp';
    if (normalizedMime.contains('png')) return '.png';
    return '.media';
  }

  Future<Directory> _accountDirectory() async {
    final root = await getApplicationSupportDirectory();
    final session = ZenoraApiClient.instance.sessionToken;
    final account = session.isEmpty ? 'anonymous' : _stableHash(session);
    final directory = Directory(
      p.join(root.path, 'zenora_picker_media_v1', account),
    );
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  Future<void> _pruneIfDue(Directory directory) async {
    final now = DateTime.now();
    if (_lastPruneAt != null &&
        now.difference(_lastPruneAt!) < const Duration(hours: 6)) {
      return;
    }
    _lastPruneAt = now;
    try {
      final files = <({File file, int size, DateTime modified})>[];
      var totalBytes = 0;
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File) continue;
        final stat = await entity.stat();
        if (stat.type != FileSystemEntityType.file) continue;
        files.add((file: entity, size: stat.size, modified: stat.modified));
        totalBytes += stat.size;
      }
      final expiry = now.subtract(const Duration(days: 30));
      for (final entry in files.where((item) => item.modified.isBefore(expiry))) {
        try {
          await entry.file.delete();
          totalBytes -= entry.size;
        } catch (_) {}
      }
      if (totalBytes > 160 * 1024 * 1024) {
        final ordered = files
            .where((item) => item.modified.isAfter(expiry))
            .toList()
          ..sort((a, b) => a.modified.compareTo(b.modified));
        for (final entry in ordered) {
          if (totalBytes <= 128 * 1024 * 1024) break;
          try {
            if (await entry.file.exists()) {
              await entry.file.delete();
              totalBytes -= entry.size;
            }
          } catch (_) {}
        }
      }
    } catch (error) {
      debugPrint('Picker preview cache cleanup skipped: $error');
    }
  }

  String _stableHash(String value) {
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(value)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }
}

/// First-frame decoding, resizing and PNG encoding run in a background isolate
/// so large GIF/WebP files cannot stall the picker scroll thread.
bool _createImagePosterInWorker(Map<String, Object> input) {
  try {
    final source = File(input['sourcePath']! as String);
    final destination = File(input['destinationPath']! as String);
    final maxEdge = input['maxEdge']! as int;
    final bytes = source.readAsBytesSync();
    // Decode only the first frame for the static cached poster. Full source
    // animation playback is controlled separately by MediaAnimationCoordinator.
    final decoded = img.decodeImage(bytes, frame: 0);
    if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
      return false;
    }
    final oriented = img.bakeOrientation(decoded);
    final longestEdge = math.max(oriented.width, oriented.height);
    final resized = longestEdge > maxEdge
        ? img.copyResize(
            oriented,
            width: oriented.width >= oriented.height
                ? maxEdge
                : null,
            height: oriented.height > oriented.width
                ? maxEdge
                : null,
            interpolation: img.Interpolation.average,
          )
        : oriented;
    final png = img.encodePng(resized, level: 6);
    destination.parent.createSync(recursive: true);
    destination.writeAsBytesSync(png, flush: true);
    return true;
  } catch (_) {
    return false;
  }
}

/// WebP's header provides an animation flag without allocating frame pixels.
bool _isAnimatedWebpInWorker(String sourcePath) {
  try {
    final bytes = File(sourcePath).readAsBytesSync();
    final decoder = img.WebPDecoder();
    final info = decoder.startDecode(bytes);
    return info?.hasAnimation == true;
  } catch (_) {
    return false;
  }
}
