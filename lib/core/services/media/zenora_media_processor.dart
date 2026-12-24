import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import 'package:video_player/video_player.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_aspect_ratio.dart';

import 'zenora_media_upload_bundle.dart';

/// On-device media preparation for Zenora's client-derivatives v1 contract.
///
/// Decode/resize/encode work is performed in a background isolate. The input
/// file is never mutated. Results are cached in application support storage so
/// retrying a failed upload does not decode the same large image/video again.
class ZenoraMediaProcessor {
  ZenoraMediaProcessor({Directory? cacheDirectory})
      : _cacheDirectoryOverride = cacheDirectory;

  static final ZenoraMediaProcessor instance = ZenoraMediaProcessor();

  final Directory? _cacheDirectoryOverride;
  Future<void> _processingTail = Future<void>.value();
  DateTime? _lastCachePruneAt;

  static const int _photoMaxEdge = 2560;
  static const int _photoPreviewMaxEdge = 200;
  static const int _videoPosterMaxEdge = 200;
  static const int _chatListEdge = 30;

  Future<ZenoraMediaUploadBundle?> preparePhoto(String filePath) {
    return _withProcessingPermit(() => _prepareImage(
          filePath,
          mediaKind: 'photo',
          optimizeUpload: true,
        ));
  }

  /// GIF bytes are always preserved as an animated GIF. Only a static first
  /// frame is extracted for message and room-list preview surfaces.
  Future<ZenoraMediaUploadBundle?> prepareGif(String filePath) {
    return _withProcessingPermit(() => _prepareImage(
          filePath,
          mediaKind: 'gif',
          optimizeUpload: false,
        ));
  }

  Future<ZenoraMediaUploadBundle?> prepareVideo(String filePath) {
    return _withProcessingPermit(
      () => _prepareVideo(filePath, mediaKind: 'video'),
    );
  }

  Future<ZenoraMediaUploadBundle?> prepareVideoNote(String filePath) {
    return _withProcessingPermit(
      () => _prepareVideo(filePath, mediaKind: 'video_note'),
    );
  }

  /// Bound CPU and peak decode memory to one media item per Telware process.
  /// Upload scheduling still runs independently after derivatives are ready.
  Future<T> _withProcessingPermit<T>(Future<T> Function() task) {
    final previous = _processingTail;
    final release = Completer<void>();
    _processingTail = release.future;
    return () async {
      try {
        await previous;
        return await task();
      } finally {
        if (!release.isCompleted) release.complete();
      }
    }();
  }

  Future<ZenoraMediaUploadBundle?> _prepareImage(
    String filePath, {
    required String mediaKind,
    required bool optimizeUpload,
  }) async {
    final source = File(filePath);
    if (!await source.exists() || await source.length() <= 0) return null;

    try {
      final cacheDir = await _cacheDirectory();
      await _pruneCacheIfDue(cacheDir);
      final fingerprint = await _fingerprint(source);
      final stem = '${mediaKind}_${fingerprint}';
      final cached = await _readCachedBundle(
        source: source,
        mediaKind: mediaKind,
        stem: stem,
        optimizeUpload: optimizeUpload,
      );
      if (cached != null) return cached;

      final result = await compute<Map<String, Object>, Map<String, Object?>>(
        _buildImageDerivatives,
        <String, Object>{
          'sourcePath': source.path,
          'outputDirectory': cacheDir.path,
          'stem': stem,
          'optimizeUpload': optimizeUpload,
          'uploadMaxEdge': _photoMaxEdge,
          'previewMaxEdge': _photoPreviewMaxEdge,
          'chatListEdge': _chatListEdge,
          'rotationCorrection': sourceDimensions?.rotationCorrection ?? 0,
        },
        debugLabel: 'Zenora image derivatives',
      );
      var bundle = _bundleFromWorker(
        result,
        source: source,
        mediaKind: mediaKind,
        optimizeUpload: optimizeUpload,
      );
      if (bundle != null && optimizeUpload) {
        final originalBytes = await source.length();
        final optimizedBytes = await bundle.uploadFile.length();
        // Re-encoding very small/already-compressed photos can make them
        // larger. Never increase upload size just to change the encoding.
        if (optimizedBytes >= originalBytes) {
          bundle = ZenoraMediaUploadBundle(
            uploadFile: source,
            originalFileName: bundle.originalFileName,
            mediaKind: bundle.mediaKind,
            sourceWidth: bundle.sourceWidth,
            sourceHeight: bundle.sourceHeight,
            derivativeFiles: bundle.derivativeFiles,
            manifest: bundle.manifest,
          );
        }
      }
      if (bundle != null) {
        await _writeCachedBundle(cacheDir, stem, bundle);
      }
      return bundle;
    } catch (error, stackTrace) {
      debugPrint('Zenora local $mediaKind processing skipped: $error');
      debugPrintStack(stackTrace: stackTrace);
      return null;
    }
  }

  Future<ZenoraMediaUploadBundle?> _prepareVideo(
    String filePath, {
    required String mediaKind,
  }) async {
    final source = File(filePath);
    if (!await source.exists() || await source.length() <= 0) return null;

    if (!Platform.isAndroid && !Platform.isIOS) return null;
    try {
      final cacheDir = await _cacheDirectory();
      await _pruneCacheIfDue(cacheDir);
      final fingerprint = await _fingerprint(source);
      final stem = '${mediaKind}_${fingerprint}';
      final cached = await _readCachedBundle(
        source: source,
        mediaKind: mediaKind,
        stem: stem,
        optimizeUpload: false,
      );
      if (cached != null) return cached;

      // Extract display-oriented source dimensions separately from the tiny
      // poster. The poster remains the fallback if a platform decoder cannot
      // initialize the source file or expose rotation metadata.
      final sourceDimensions = await _probeVideoDisplayDimensions(source);
      final posterPath = p.join(cacheDir.path, '${stem}_poster.jpg');
      final generated = await VideoThumbnail.thumbnailFile(
        video: source.path,
        thumbnailPath: posterPath,
        imageFormat: ImageFormat.JPEG,
        maxWidth: _videoPosterMaxEdge,
        quality: 82,
        timeMs: 500,
      );
      final poster = generated == null ? null : File(generated);
      if (poster == null || !await poster.exists() || await poster.length() <= 0) {
        return null;
      }

      final result = await compute<Map<String, Object>, Map<String, Object?>>(
        _buildImageDerivatives,
        <String, Object>{
          'sourcePath': poster.path,
          'outputDirectory': cacheDir.path,
          'stem': stem,
          'optimizeUpload': false,
          'uploadMaxEdge': _videoPosterMaxEdge,
          'previewMaxEdge': _videoPosterMaxEdge,
          'chatListEdge': _chatListEdge,
        },
        debugLabel: 'Zenora video poster derivatives',
      );
      var bundle = _bundleFromWorker(
        result,
        source: source,
        mediaKind: mediaKind,
        optimizeUpload: false,
      );
      if (bundle == null) return null;
      if (sourceDimensions != null) {
        final manifest = Map<String, dynamic>.from(bundle.manifest);
        manifest['metadata'] = <String, dynamic>{
          'width': sourceDimensions.width,
          'height': sourceDimensions.height,
        };
        bundle = ZenoraMediaUploadBundle(
          uploadFile: bundle.uploadFile,
          originalFileName: bundle.originalFileName,
          mediaKind: bundle.mediaKind,
          sourceWidth: sourceDimensions.width,
          sourceHeight: sourceDimensions.height,
          derivativeFiles: bundle.derivativeFiles,
          manifest: manifest,
        );
      }
      await _writeCachedBundle(cacheDir, stem, bundle);
      return bundle;
    } catch (error, stackTrace) {
      debugPrint('Zenora local $mediaKind poster generation skipped: $error');
      debugPrintStack(stackTrace: stackTrace);
      return null;
    }
  }

  Future<({int width, int height, int rotationCorrection})?> _probeVideoDisplayDimensions(
    File source,
  ) async {
    VideoPlayerController? controller;
    try {
      controller = VideoPlayerController.file(source);
      await controller.initialize().timeout(const Duration(seconds: 10));
      final value = controller.value;
      final dimensions = ZenoraMediaAspectRatio.orientedDimensions(
        width: value.size.width,
        height: value.size.height,
        rotationCorrection: value.rotationCorrection,
      );
      if (!ZenoraMediaAspectRatio.hasValidDimensions(
        width: dimensions.width,
        height: dimensions.height,
      )) {
        return null;
      }
      final rotationCorrection =
          ((value.rotationCorrection % 360) + 360) % 360;
      return (
        width: dimensions.width,
        height: dimensions.height,
        rotationCorrection: rotationCorrection,
      );
    } catch (error) {
      // Media3 / AVFoundation metadata is a best-effort enhancement. The
      // already-generated orientation-aware poster remains the safe fallback.
      debugPrint('Zenora video source dimensions unavailable: $error');
      return null;
    } finally {
      if (controller != null) {
        try {
          await controller.dispose();
        } catch (_) {}
      }
    }
  }

  Future<Directory> _cacheDirectory() async {
    final override = _cacheDirectoryOverride;
    if (override != null) {
      if (!await override.exists()) await override.create(recursive: true);
      return override;
    }
    final root = await getApplicationSupportDirectory();
    final directory = Directory(p.join(root.path, 'zenora_media_derivatives_v3'));
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  Future<void> _pruneCacheIfDue(Directory directory) async {
    final now = DateTime.now();
    final last = _lastCachePruneAt;
    if (last != null && now.difference(last) < const Duration(hours: 6)) {
      return;
    }
    _lastCachePruneAt = now;
    try {
      final entries = <({File file, int size, DateTime modified})>[];
      var totalBytes = 0;
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File) continue;
        final stat = await entity.stat();
        if (stat.type != FileSystemEntityType.file) continue;
        final size = stat.size;
        totalBytes += size;
        entries.add((file: entity, size: size, modified: stat.modified));
      }
      final expiry = now.subtract(const Duration(days: 30));
      for (final entry in entries.where((item) => item.modified.isBefore(expiry))) {
        try {
          if (await entry.file.exists()) {
            await entry.file.delete();
            totalBytes -= entry.size;
          }
        } catch (_) {}
      }
      // A 240 MiB working cap prevents long-term cache growth. Remove oldest
      // derivatives first; a broken sidecar is detected and rebuilt on demand.
      if (totalBytes > 240 * 1024 * 1024) {
        final remaining = entries
            .where((item) => item.modified.isAfter(expiry))
            .toList()
          ..sort((a, b) => a.modified.compareTo(b.modified));
        for (final entry in remaining) {
          if (totalBytes <= 200 * 1024 * 1024) break;
          try {
            if (await entry.file.exists()) {
              await entry.file.delete();
              totalBytes -= entry.size;
            }
          } catch (_) {}
        }
      }
    } catch (error) {
      debugPrint('Zenora media derivative cache cleanup skipped: $error');
    }
  }

  Future<String> _fingerprint(File source) async {
    final stat = await source.stat();
    final value = '${source.absolute.path}|${stat.size}|${stat.modified.microsecondsSinceEpoch}';
    // Deterministic FNV-1a key; this is a cache key, not a security digest.
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(value)) {
      hash ^= byte;
      hash = ((hash * 0x01000193) & 0xffffffff);
    }
    return hash.toRadixString(16);
  }

  Future<ZenoraMediaUploadBundle?> _readCachedBundle({
    required File source,
    required String mediaKind,
    required String stem,
    required bool optimizeUpload,
  }) async {
    try {
      final cacheDir = await _cacheDirectory();
      final metadataFile = File(p.join(cacheDir.path, '${stem}_manifest.json'));
      if (!await metadataFile.exists()) return null;
      final decoded = jsonDecode(await metadataFile.readAsString());
      if (decoded is! Map) return null;
      final metadata = Map<String, dynamic>.from(
        decoded.map((key, value) => MapEntry(key.toString(), value)),
      );
      final uploadPath = (metadata['uploadPath'] ?? '').toString();
      final previewPath = (metadata['previewPath'] ?? '').toString();
      final chatListPath = (metadata['chatListPath'] ?? '').toString();
      if (previewPath.isEmpty ||
          chatListPath.isEmpty ||
          !await File(previewPath).exists() ||
          !await File(chatListPath).exists() ||
          (optimizeUpload &&
              (uploadPath.isEmpty || !await File(uploadPath).exists()))) {
        return null;
      }
      final previewFile = File(previewPath);
      final chatListFile = File(chatListPath);
      final previewMime = (metadata['previewMime'] ?? '').toString();
      final chatMime = (metadata['chatListMime'] ?? '').toString();
      final previewKey = mediaKind == 'video' || mediaKind == 'video_note'
          ? 'poster'
          : 'preview';
      return ZenoraMediaUploadBundle(
        uploadFile: optimizeUpload ? File(uploadPath) : source,
        originalFileName: source.uri.pathSegments.isNotEmpty
            ? source.uri.pathSegments.last
            : source.path,
        mediaKind: mediaKind,
        sourceWidth: _asInt(metadata['sourceWidth']),
        sourceHeight: _asInt(metadata['sourceHeight']),
        derivativeFiles: <String, File>{
          previewKey: previewFile,
          'chat_list': chatListFile,
        },
        manifest: <String, dynamic>{
          'client_derivatives_version': 1,
          'media_kind': mediaKind,
          'metadata': <String, dynamic>{
            'width': _asInt(metadata['sourceWidth']),
            'height': _asInt(metadata['sourceHeight']),
          },
          'derivatives': <String, dynamic>{
            previewKey: <String, dynamic>{
              'mime': previewMime,
              'width': _asInt(metadata['previewWidth']),
              'height': _asInt(metadata['previewHeight']),
            },
            'chat_list': <String, dynamic>{
              'mime': chatMime,
              'width': _chatListEdge,
              'height': _chatListEdge,
            },
          },
        },
      );
    } catch (error) {
      debugPrint('Zenora media derivative cache lookup skipped: $error');
      return null;
    }
  }

  Future<void> _writeCachedBundle(
    Directory cacheDirectory,
    String stem,
    ZenoraMediaUploadBundle bundle,
  ) async {
    final preview = bundle.derivativeFiles['preview'] ??
        bundle.derivativeFiles['poster'];
    final chatList = bundle.derivativeFiles['chat_list'];
    if (preview == null || chatList == null) return;
    final manifestEntries = bundle.manifest['derivatives'];
    if (manifestEntries is! Map) return;
    final previewKey = bundle.derivativeFiles.containsKey('poster')
        ? 'poster'
        : 'preview';
    final previewMeta = manifestEntries[previewKey];
    final chatMeta = manifestEntries['chat_list'];
    if (previewMeta is! Map || chatMeta is! Map) return;
    final metadataFile = File(
      p.join(cacheDirectory.path, '${stem}_manifest.json'),
    );
    await metadataFile.writeAsString(
      jsonEncode(<String, dynamic>{
        'uploadPath': bundle.uploadFile.path,
        'previewPath': preview.path,
        'chatListPath': chatList.path,
        'previewMime': previewMeta['mime'],
        'chatListMime': chatMeta['mime'],
        'previewWidth': previewMeta['width'],
        'previewHeight': previewMeta['height'],
        'sourceWidth': bundle.sourceWidth,
        'sourceHeight': bundle.sourceHeight,
      }),
      flush: true,
    );
  }

  ZenoraMediaUploadBundle? _bundleFromWorker(
    Map<String, Object?> result, {
    required File source,
    required String mediaKind,
    required bool optimizeUpload,
  }) {
    if (result['ok'] != true) return null;
    final previewPath = (result['previewPath'] ?? '').toString();
    final chatListPath = (result['chatListPath'] ?? '').toString();
    final uploadPath = (result['uploadPath'] ?? '').toString();
    final previewMime = (result['previewMime'] ?? '').toString();
    final chatMime = (result['chatListMime'] ?? '').toString();
    final previewWidth = _asInt(result['previewWidth']);
    final previewHeight = _asInt(result['previewHeight']);
    final sourceWidth = _asInt(result['sourceWidth']);
    final sourceHeight = _asInt(result['sourceHeight']);
    if (previewPath.isEmpty ||
        chatListPath.isEmpty ||
        previewWidth <= 0 ||
        previewHeight <= 0 ||
        sourceWidth <= 0 ||
        sourceHeight <= 0) {
      return null;
    }
    final preview = File(previewPath);
    final chatList = File(chatListPath);
    if (!preview.existsSync() || !chatList.existsSync()) return null;

    final derivatives = <String, File>{
      if (mediaKind == 'video' || mediaKind == 'video_note') 'poster': preview,
      if (mediaKind == 'photo' || mediaKind == 'gif') 'preview': preview,
      'chat_list': chatList,
    };
    final previewKey = derivatives.containsKey('poster') ? 'poster' : 'preview';
    final previewEntry = <String, dynamic>{
      'mime': previewMime,
      'width': previewWidth,
      'height': previewHeight,
    };
    final manifest = <String, dynamic>{
      'client_derivatives_version': 1,
      'media_kind': mediaKind,
      'metadata': <String, dynamic>{
        'width': sourceWidth,
        'height': sourceHeight,
      },
      'derivatives': <String, dynamic>{
        previewKey: previewEntry,
        'chat_list': <String, dynamic>{
          'mime': chatMime,
          'width': _chatListEdge,
          'height': _chatListEdge,
        },
      },
    };

    return ZenoraMediaUploadBundle(
      uploadFile: optimizeUpload && uploadPath.isNotEmpty
          ? File(uploadPath)
          : source,
      originalFileName: source.uri.pathSegments.isNotEmpty
          ? source.uri.pathSegments.last
          : source.path,
      mediaKind: mediaKind,
      sourceWidth: sourceWidth,
      sourceHeight: sourceHeight,
      derivativeFiles: derivatives,
      manifest: manifest,
    );
  }

  int _asInt(Object? value) => int.tryParse((value ?? '').toString()) ?? 0;
}

/// Top-level isolate entry point. Returns only sendable primitive values.
Future<Map<String, Object?>> _buildImageDerivatives(
  Map<String, Object> input,
) async {
  final sourcePath = input['sourcePath']! as String;
  final outputDirectory = input['outputDirectory']! as String;
  final stem = input['stem']! as String;
  final optimizeUpload = input['optimizeUpload']! as bool;
  final uploadMaxEdge = input['uploadMaxEdge']! as int;
  final previewMaxEdge = input['previewMaxEdge']! as int;
  final chatListEdge = input['chatListEdge']! as int;
  final rotationCorrection = input['rotationCorrection'] as int? ?? 0;
  final bytes = await File(sourcePath).readAsBytes();
  final decoded = img.decodeImage(bytes);
  if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
    return <String, Object?>{'ok': false};
  }

  final exifOriented = img.bakeOrientation(decoded);
  final normalizedRotation = ((rotationCorrection % 360) + 360) % 360;
  // Android's video_thumbnail plugin extracts a raw frame and does not apply
  // the track rotation, while video_player applies rotationCorrection during
  // playback. Rotate the poster pixels too, so the poster ratio and the
  // source dimensions describe the same display orientation. On iOS the
  // plugin already applies the preferred track transform and the correction
  // is normally zero.
  final oriented = normalizedRotation == 0
      ? exifOriented
      : img.copyRotate(exifOriented, angle: normalizedRotation);
  final sourceWidth = oriented.width;
  final sourceHeight = oriented.height;
  final uploadImage = optimizeUpload
      ? _resizeImage(oriented, uploadMaxEdge)
      : oriented;
  final extension = uploadImage.hasAlpha ? 'png' : 'jpg';
  final mime = uploadImage.hasAlpha ? 'image/png' : 'image/jpeg';

  String? uploadPath;
  if (optimizeUpload) {
    uploadPath = p.join(outputDirectory, '${stem}_upload.$extension');
    final uploadBytes = _encodeImage(uploadImage, mime);
    await File(uploadPath).writeAsBytes(uploadBytes, flush: true);
  }

  var previewImage = _resizeImage(uploadImage, previewMaxEdge);
  var previewMime = previewImage.hasAlpha ? 'image/png' : 'image/jpeg';
  var previewBytes = _encodeImage(previewImage, previewMime);
  var previewEdge = math.max(previewImage.width, previewImage.height);
  while (previewBytes.length > 1024 * 1024 && previewEdge > 180) {
    previewEdge = math.max(180, (previewEdge * 3 / 4).round());
    previewImage = _resizeImage(uploadImage, previewEdge);
    previewMime = previewImage.hasAlpha ? 'image/png' : 'image/jpeg';
    previewBytes = _encodeImage(previewImage, previewMime);
  }
  if (previewBytes.length > 1024 * 1024) {
    return <String, Object?>{'ok': false};
  }
  final previewExtension = previewMime == 'image/png' ? 'png' : 'jpg';
  final previewPath = p.join(outputDirectory, '${stem}_preview.$previewExtension');
  await File(previewPath).writeAsBytes(previewBytes, flush: true);

  final side = math.min(uploadImage.width, uploadImage.height);
  final crop = img.copyCrop(
    uploadImage,
    x: (uploadImage.width - side) ~/ 2,
    y: (uploadImage.height - side) ~/ 2,
    width: side,
    height: side,
  );
  final chatImage = img.copyResize(crop, width: chatListEdge, height: chatListEdge);
  final chatMime = chatImage.hasAlpha ? 'image/png' : 'image/jpeg';
  final chatExtension = chatImage.hasAlpha ? 'png' : 'jpg';
  final chatListPath = p.join(outputDirectory, '${stem}_chat_list.$chatExtension');
  await File(chatListPath).writeAsBytes(
    _encodeImage(chatImage, chatMime),
    flush: true,
  );

  return <String, Object?>{
    'ok': true,
    'uploadPath': uploadPath ?? '',
    'previewPath': previewPath,
    'chatListPath': chatListPath,
    'previewMime': previewMime,
    'chatListMime': chatMime,
    'previewWidth': previewImage.width,
    'previewHeight': previewImage.height,
    'sourceWidth': sourceWidth,
    'sourceHeight': sourceHeight,
  };
}

img.Image _resizeImage(img.Image source, int maxEdge) {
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

List<int> _encodeImage(img.Image image, String mime) {
  if (mime == 'image/png') {
    return img.encodePng(image, level: 8);
  }
  return img.encodeJpg(image, quality: 82);
}
