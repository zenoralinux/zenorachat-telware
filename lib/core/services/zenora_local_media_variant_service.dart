import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

/// Local image variants for ZenoraChat.
///
/// Protected originals are streamed through the existing authenticated media
/// endpoint; all resizing, cropping and encoding happens on the device.
class ZenoraLocalMediaVariantService {
  ZenoraLocalMediaVariantService._();

  static final ZenoraLocalMediaVariantService instance =
      ZenoraLocalMediaVariantService._();

  static const int _cacheVersion = 1;
  static const int _maxDiskCacheBytes = 160 * 1024 * 1024;
  static const int _maxSourceBytes = 72 * 1024 * 1024;
  static const int _maxSourcePixels = 64 * 1000 * 1000;

  final ZenoraApiClient _api = ZenoraApiClient.instance;
  final Map<String, Future<File?>> _variantRequests = <String, Future<File?>>{};
  final Map<String, Future<Uint8List?>> _avatarRequests =
      <String, Future<Uint8List?>>{};

  /// Builds a bounded variant from a file already present on this device.
  ///
  /// The cover mode center-crops to the target ratio (avatars and album tiles);
  /// contain mode preserves the full image and its aspect ratio.
  Future<File?> createVariantFromFile({
    required String sourcePath,
    required String cacheKey,
    required int maxWidth,
    int? maxHeight,
    String fit = 'contain',
    int quality = 82,
  }) async {
    final path = sourcePath.trim();
    if (path.isEmpty || maxWidth <= 0) return null;

    final source = File(path);
    if (!await source.exists()) return null;

    final stat = await source.stat();
    if (stat.type != FileSystemEntityType.file ||
        stat.size <= 0 ||
        stat.size > _maxSourceBytes) {
      return null;
    }

    final height = (maxHeight ?? maxWidth).clamp(1, 4096).toInt();
    final normalizedFit = fit == 'cover' ? 'cover' : 'contain';
    final fingerprint = [
      cacheKey,
      source.absolute.path,
      stat.size,
      stat.modified.millisecondsSinceEpoch,
      maxWidth,
      height,
      normalizedFit,
      quality,
      _cacheVersion,
    ].join('|');
    final key = _stableHashText(fingerprint);

    final existing = _variantRequests[key];
    if (existing != null) return existing;

    final pending = () async {
      try {
        final bytes = await source.readAsBytes();
        return _writeVariant(
          key: key,
          bytes: bytes,
          maxWidth: maxWidth,
          maxHeight: height,
          fit: normalizedFit,
          quality: quality,
        );
      } catch (error) {
        debugPrint('[Zenora local media] file variant failed: $error');
        return null;
      }
    }();

    _variantRequests[key] = pending;
    _trimInFlightMaps();
    final result = await pending;
    if (result == null) _variantRequests.remove(key);
    return result;
  }

  /// Builds a local variant from bytes already in memory.
  ///
  /// This is also the processing entry point used by the avatar flow and tests.
  Future<File?> createVariantFromBytes({
    required Uint8List bytes,
    required String cacheKey,
    required int maxWidth,
    int? maxHeight,
    String fit = 'contain',
    int quality = 82,
  }) async {
    if (bytes.isEmpty ||
        bytes.length > _maxSourceBytes ||
        maxWidth <= 0) {
      return null;
    }

    final height = (maxHeight ?? maxWidth).clamp(1, 4096).toInt();
    final normalizedFit = fit == 'cover' ? 'cover' : 'contain';
    final key = _stableHashText([
      cacheKey,
      _stableHashBytes(bytes),
      maxWidth,
      height,
      normalizedFit,
      quality,
      _cacheVersion,
    ].join('|'));

    final existing = _variantRequests[key];
    if (existing != null) return existing;

    final pending = _writeVariant(
      key: key,
      bytes: bytes,
      maxWidth: maxWidth,
      maxHeight: height,
      fit: normalizedFit,
      quality: quality,
    );
    _variantRequests[key] = pending;
    _trimInFlightMaps();

    final result = await pending;
    if (result == null) _variantRequests.remove(key);
    return result;
  }

  /// Loads a profile/avatar image from its protected ORIGINAL upload and
  /// returns locally generated, correctly sized bytes for the target widget.
  ///
  /// The URL may be an avatar_thumbnail.php URL, an uploads URL, or a
  /// media_download.php URL. Only same-origin Zenora URLs are accepted.
  Future<Uint8List?> loadAvatarBytes(
    dynamic rawAvatarPath, {
    int edge = 128,
  }) {
    final storedName = _avatarStoredName(rawAvatarPath);
    if (storedName.isEmpty) return Future<Uint8List?>.value(null);

    final size = edge.clamp(48, 512).toInt();
    final sessionScope = _stableHashText(_api.sessionToken);
    final requestKey = storedName + '|' + size.toString() + '|' +
        sessionScope + '|' + _cacheVersion.toString();
    final cached = _avatarRequests[requestKey];
    if (cached != null) return cached;

    final pending = () async {
      try {
        final variantKey = _stableHashText(
          'avatar:' + storedName + '|' + size.toString() + '|' +
              sessionScope + '|' + _cacheVersion.toString(),
        );
        final cachedFile = await _existingVariantFile(variantKey);
        if (cachedFile != null) {
          final cachedBytes = await cachedFile.readAsBytes();
          if (cachedBytes.isNotEmpty) return cachedBytes;
        }

        final url = _api.mediaDownloadUrl(storedName);
        final bytes = await _api.downloadProtectedBytes(url);
        if (bytes == null || bytes.isEmpty) return null;

        final file = await _writeVariant(
          key: variantKey,
          bytes: bytes,
          maxWidth: size,
          maxHeight: size,
          fit: 'cover',
          quality: 84,
        );
        if (file == null || !await file.exists()) return null;
        final localBytes = await file.readAsBytes();
        if (localBytes.isEmpty) return null;
        return localBytes;
      } catch (error) {
        debugPrint('[Zenora local media] protected avatar load failed: $error');
        return null;
      }
    }();

    _avatarRequests[requestKey] = pending;
    _trimInFlightMaps();
    return pending.then((bytes) {
      if (bytes == null) _avatarRequests.remove(requestKey);
      return bytes;
    });
  }

  /// Clears locally generated derivatives. Source media and chat downloads are
  /// not touched; they remain owned by the existing media transfer manager.
  Future<void> clearVariantCache() async {
    _variantRequests.clear();
    _avatarRequests.clear();
    try {
      final directory = await _cacheDirectory();
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    } catch (error) {
      debugPrint('[Zenora local media] cache cleanup failed: $error');
    }
  }

  String _avatarStoredName(dynamic rawValue) {
    final raw = (rawValue ?? '').toString().trim();
    if (raw.isEmpty) return '';

    final resolved = _api.resolvePublicUrl(raw);
    final uri = Uri.tryParse(resolved);
    final webUri = Uri.tryParse(_api.webBaseUrl);
    if (uri == null ||
        webUri == null ||
        !uri.hasScheme ||
        uri.origin != webUri.origin) {
      return '';
    }

    String candidate = '';
    if (uri.path.endsWith('/avatar_thumbnail.php')) {
      candidate = uri.queryParameters['file'] ?? '';
    } else if (uri.path.endsWith('/media_download.php')) {
      candidate = uri.queryParameters['path'] ?? '';
    } else {
      final segments = uri.pathSegments;
      final uploadsIndex = segments.lastIndexOf('uploads');
      if (uploadsIndex >= 0 && uploadsIndex + 1 < segments.length) {
        candidate = segments.skip(uploadsIndex + 1).join('/');
      } else if (segments.isNotEmpty) {
        candidate = segments.last;
      }
    }

    candidate = candidate.trim().replaceAll(r'\', '/');
    if (candidate.isEmpty || candidate.startsWith('/') || candidate.contains('..')) {
      return '';
    }
    final segments = candidate.split('/');
    if (segments.any((part) => part.isEmpty || part == '.' || part == '..')) {
      return '';
    }
    // Some legacy profile rows store /uploads/name.jpg while newer rows store
    // only the upload basename. Accept that one known safe prefix.
    if (segments.length == 2 && segments.first == 'uploads') {
      candidate = segments.last;
    } else if (segments.length != 1) {
      return '';
    }
    final filenameMatch =
        RegExp(r'^[A-Za-z0-9_-][A-Za-z0-9._-]{0,179}')
            .matchAsPrefix(candidate);
    if (filenameMatch == null || filenameMatch.group(0) != candidate) {
      return '';
    }

    final extension = candidate.contains('.')
        ? candidate.substring(candidate.lastIndexOf('.') + 1).toLowerCase()
        : '';
    const allowed = <String>{
      'jpg',
      'jpeg',
      'png',
      'gif',
      'webp',
      'avif',
      'heic',
      'heif',
      'bmp',
      'tif',
      'tiff',
    };
    if (extension.isNotEmpty && !allowed.contains(extension)) return '';
    return candidate;
  }

  Future<File?> _existingVariantFile(String key) async {
    final directory = await _cacheDirectory();
    final candidates = <File>[
      File(directory.path + '/' + key + '.jpg'),
      File(directory.path + '/' + key + '.png'),
    ];
    for (final file in candidates) {
      if (await file.exists() && await file.length() > 0) {
        await _touch(file);
        return file;
      }
    }
    return null;
  }

  Future<File?> _writeVariant({
    required String key,
    required Uint8List bytes,
    required int maxWidth,
    required int maxHeight,
    required String fit,
    required int quality,
  }) async {
    if (bytes.isEmpty || bytes.length > _maxSourceBytes) return null;

    final directory = await _cacheDirectory();
    final targetJpg = File(directory.path + '/' + key + '.jpg');
    final targetPng = File(directory.path + '/' + key + '.png');

    for (final candidate in <File>[targetJpg, targetPng]) {
      if (await candidate.exists() && await candidate.length() > 0) {
        await _touch(candidate);
        return candidate;
      }
    }

    final output = await compute<Map<String, Object?>, Uint8List?>(
      _resizeLocalImage,
      <String, Object?>{
        'bytes': bytes,
        'maxWidth': maxWidth,
        'maxHeight': maxHeight,
        'fit': fit,
        'quality': quality.clamp(40, 95).toInt(),
        'maxPixels': _maxSourcePixels,
      },
      debugLabel: 'Zenora local image resize',
    );
    if (output == null || output.isEmpty) return null;

    final isPng = output.length > 8 &&
        output[0] == 0x89 &&
        output[1] == 0x50 &&
        output[2] == 0x4e &&
        output[3] == 0x47;
    final target = isPng ? targetPng : targetJpg;
    final temporary = File(target.path + '.part');

    try {
      await temporary.writeAsBytes(output, flush: true);
      if (await target.exists()) await target.delete();
      await temporary.rename(target.path);
      await _trimDiskCache(directory);
      return target;
    } catch (error) {
      try {
        if (await temporary.exists()) await temporary.delete();
      } catch (_) {}
      debugPrint('[Zenora local media] variant write failed: $error');
      return null;
    }
  }

  Future<Directory> _cacheDirectory() async {
    final temporary = await getTemporaryDirectory();
    final directory = Directory(
      temporary.path + Platform.pathSeparator + 'zenora-local-media-v' +
          _cacheVersion.toString(),
    );
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  Future<void> _touch(File file) async {
    try {
      await file.setLastModified(DateTime.now());
    } catch (_) {}
  }

  Future<void> _trimDiskCache(Directory directory) async {
    try {
      final files = await directory
          .list(followLinks: false)
          .where((entity) => entity is File)
          .cast<File>()
          .toList();
      final entries = <_CacheFileInfo>[];
      var totalBytes = 0;

      for (final file in files) {
        final stat = await file.stat();
        totalBytes += stat.size;
        entries.add(_CacheFileInfo(file, stat.size, stat.modified));
      }
      if (totalBytes <= _maxDiskCacheBytes) return;

      entries.sort((a, b) => a.modified.compareTo(b.modified));
      for (final entry in entries) {
        if (totalBytes <= _maxDiskCacheBytes) break;
        try {
          await entry.file.delete();
          totalBytes -= entry.size;
        } catch (_) {}
      }
    } catch (error) {
      debugPrint('[Zenora local media] cache trim failed: $error');
    }
  }

  void _trimInFlightMaps() {
    while (_variantRequests.length > 128) {
      _variantRequests.remove(_variantRequests.keys.first);
    }
    while (_avatarRequests.length > 128) {
      _avatarRequests.remove(_avatarRequests.keys.first);
    }
  }

  String _stableHashText(String value) {
    var hash = 0x811c9dc5;
    for (final unit in utf8.encode(value)) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  String _stableHashBytes(Uint8List bytes) {
    var hash = 0x811c9dc5;
    for (final unit in bytes) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }
}

class _CacheFileInfo {
  const _CacheFileInfo(this.file, this.size, this.modified);

  final File file;
  final int size;
  final DateTime modified;
}

Uint8List? _resizeLocalImage(Map<String, Object?> arguments) {
  try {
    final rawBytes = arguments['bytes'];
    if (rawBytes is! Uint8List || rawBytes.isEmpty) return null;

    final decoded = img.decodeImage(rawBytes);
    if (decoded == null ||
        decoded.width <= 0 ||
        decoded.height <= 0 ||
        decoded.width * decoded.height >
            (arguments['maxPixels'] as int? ?? 64000000)) {
      return null;
    }

    var source = img.bakeOrientation(decoded);
    final maxWidth =
        (arguments['maxWidth'] as int? ?? 0).clamp(1, 4096).toInt();
    final maxHeight =
        (arguments['maxHeight'] as int? ?? 0).clamp(1, 4096).toInt();
    final fit = (arguments['fit'] ?? 'contain').toString();
    final quality =
        (arguments['quality'] as int? ?? 82).clamp(40, 95).toInt();
    final preserveAlpha = source.hasAlpha;

    if (fit == 'cover') {
      final targetRatio = maxWidth / maxHeight;
      final sourceRatio = source.width / source.height;
      if (sourceRatio > targetRatio) {
        final cropWidth =
            math.max(1, (source.height * targetRatio).round()).toInt();
        final x = ((source.width - cropWidth) / 2).round();
        source = img.copyCrop(
          source,
          x: x,
          y: 0,
          width: cropWidth,
          height: source.height,
        );
      } else if (sourceRatio < targetRatio) {
        final cropHeight =
            math.max(1, (source.width / targetRatio).round()).toInt();
        final y = ((source.height - cropHeight) / 2).round();
        source = img.copyCrop(
          source,
          x: 0,
          y: y,
          width: source.width,
          height: cropHeight,
        );
      }
    }

    final scale = math.min(
      1.0,
      math.min(maxWidth / source.width, maxHeight / source.height),
    );
    final targetWidth = math.max(1, (source.width * scale).round()).toInt();
    final targetHeight = math.max(1, (source.height * scale).round()).toInt();
    final resized = img.copyResize(
      source,
      width: targetWidth,
      height: targetHeight,
      interpolation: img.Interpolation.average,
    );

    if (preserveAlpha) {
      return Uint8List.fromList(img.encodePng(resized, level: 7));
    }
    return Uint8List.fromList(img.encodeJpg(resized, quality: quality));
  } catch (_) {
    return null;
  }
}

    final extension = candidate.contains('.')
        ? candidate.substring(candidate.lastIndexOf('.') + 1).toLowerCase()
        : '';
    const allowed = <String>{
      'jpg',
      'jpeg',
      'png',
      'gif',
      'webp',
      'avif',
      'heic',
      'heif',
      'bmp',
      'tif',
      'tiff',
    };
    if (extension.isNotEmpty && !allowed.contains(extension)) return '';
    return candidate;
  }

  Future<File?> _existingVariantFile(String key) async {
    final directory = await _cacheDirectory();
    final candidates = <File>[
      File(directory.path + '/' + key + '.jpg'),
      File(directory.path + '/' + key + '.png'),
    ];
    for (final file in candidates) {
      if (await file.exists() && await file.length() > 0) {
        await _touch(file);
        return file;
      }
    }
    return null;
  }

  Future<File?> _writeVariant({
    required String key,
    required Uint8List bytes,
    required int maxWidth,
    required int maxHeight,
    required String fit,
    required int quality,
  }) async {
    if (bytes.isEmpty || bytes.length > _maxSourceBytes) return null;

    final directory = await _cacheDirectory();
    final targetJpg = File(directory.path + '/' + key + '.jpg');
    final targetPng = File(directory.path + '/' + key + '.png');

    for (final candidate in <File>[targetJpg, targetPng]) {
      if (await candidate.exists() && await candidate.length() > 0) {
        await _touch(candidate);
        return candidate;
      }
    }

    final output = await compute<Map<String, Object?>, Uint8List?>(
      _resizeLocalImage,
      <String, Object?>{
        'bytes': bytes,
        'maxWidth': maxWidth,
        'maxHeight': maxHeight,
        'fit': fit,
        'quality': quality.clamp(40, 95).toInt(),
        'maxPixels': _maxSourcePixels,
      },
      debugLabel: 'Zenora local image resize',
    );
    if (output == null || output.isEmpty) return null;

    final isPng = output.length > 8 &&
        output[0] == 0x89 &&
        output[1] == 0x50 &&
        output[2] == 0x4e &&
        output[3] == 0x47;
    final target = isPng ? targetPng : targetJpg;
    final temporary = File(target.path + '.part');

    try {
      await temporary.writeAsBytes(output, flush: true);
      if (await target.exists()) await target.delete();
      await temporary.rename(target.path);
      await _trimDiskCache(directory);
      return target;
    } catch (error) {
      try {
        if (await temporary.exists()) await temporary.delete();
      } catch (_) {}
      debugPrint('[Zenora local media] variant write failed: $error');
      return null;
    }
  }

  Future<Directory> _cacheDirectory() async {
    final temporary = await getTemporaryDirectory();
    final directory = Directory(
      temporary.path + Platform.pathSeparator + 'zenora-local-media-v' +
          _cacheVersion.toString(),
    );
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  Future<void> _touch(File file) async {
    try {
      await file.setLastModified(DateTime.now());
    } catch (_) {}
  }

  Future<void> _trimDiskCache(Directory directory) async {
    try {
      final files = await directory
          .list(followLinks: false)
          .where((entity) => entity is File)
          .cast<File>()
          .toList();
      final entries = <_CacheFileInfo>[];
      var totalBytes = 0;

      for (final file in files) {
        final stat = await file.stat();
        totalBytes += stat.size;
        entries.add(_CacheFileInfo(file, stat.size, stat.modified));
      }
      if (totalBytes <= _maxDiskCacheBytes) return;

      entries.sort((a, b) => a.modified.compareTo(b.modified));
      for (final entry in entries) {
        if (totalBytes <= _maxDiskCacheBytes) break;
        try {
          await entry.file.delete();
          totalBytes -= entry.size;
        } catch (_) {}
      }
    } catch (error) {
      debugPrint('[Zenora local media] cache trim failed: $error');
    }
  }

  void _trimInFlightMaps() {
    while (_variantRequests.length > 128) {
      _variantRequests.remove(_variantRequests.keys.first);
    }
    while (_avatarRequests.length > 128) {
      _avatarRequests.remove(_avatarRequests.keys.first);
    }
  }

  String _stableHashText(String value) {
    var hash = 0x811c9dc5;
    for (final unit in utf8.encode(value)) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  String _stableHashBytes(Uint8List bytes) {
    var hash = 0x811c9dc5;
    for (final unit in bytes) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }
}

class _CacheFileInfo {
  const _CacheFileInfo(this.file, this.size, this.modified);

  final File file;
  final int size;
  final DateTime modified;
}

Uint8List? _resizeLocalImage(Map<String, Object?> arguments) {
  try {
    final rawBytes = arguments['bytes'];
    if (rawBytes is! Uint8List || rawBytes.isEmpty) return null;

    final decoded = img.decodeImage(rawBytes);
    if (decoded == null ||
        decoded.width <= 0 ||
        decoded.height <= 0 ||
        decoded.width * decoded.height >
            (arguments['maxPixels'] as int? ?? 64000000)) {
      return null;
    }

    var source = img.bakeOrientation(decoded);
    final maxWidth =
        (arguments['maxWidth'] as int? ?? 0).clamp(1, 4096).toInt();
    final maxHeight =
        (arguments['maxHeight'] as int? ?? 0).clamp(1, 4096).toInt();
    final fit = (arguments['fit'] ?? 'contain').toString();
    final quality =
        (arguments['quality'] as int? ?? 82).clamp(40, 95).toInt();
    final preserveAlpha = source.hasAlpha;

    if (fit == 'cover') {
      final targetRatio = maxWidth / maxHeight;
      final sourceRatio = source.width / source.height;
      if (sourceRatio > targetRatio) {
        final cropWidth =
            math.max(1, (source.height * targetRatio).round()).toInt();
        final x = ((source.width - cropWidth) / 2).round();
        source = img.copyCrop(
          source,
          x: x,
          y: 0,
          width: cropWidth,
          height: source.height,
        );
      } else if (sourceRatio < targetRatio) {
        final cropHeight =
            math.max(1, (source.width / targetRatio).round()).toInt();
        final y = ((source.height - cropHeight) / 2).round();
        source = img.copyCrop(
          source,
          x: 0,
          y: y,
          width: source.width,
          height: cropHeight,
        );
      }
    }

    final scale = math.min(
      1.0,
      math.min(maxWidth / source.width, maxHeight / source.height),
    );
    final targetWidth = math.max(1, (source.width * scale).round()).toInt();
    final targetHeight = math.max(1, (source.height * scale).round()).toInt();
    final resized = img.copyResize(
      source,
      width: targetWidth,
      height: targetHeight,
      interpolation: img.Interpolation.average,
    );

    if (preserveAlpha) {
      return Uint8List.fromList(img.encodePng(resized, level: 7));
    }
    return Uint8List.fromList(img.encodeJpg(resized, quality: quality));
  } catch (_) {
    return null;
  }
}
