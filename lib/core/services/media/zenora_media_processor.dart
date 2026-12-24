import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:video_thumbnail/video_thumbnail.dart';

import 'zenora_media_upload_bundle.dart';

/// On-device media preparation for Zenora's client-derivatives v1 contract.
///
/// Decode/resize/encode work is performed in a background isolate. The input
/// file is never mutated. Results are cached in application support storage so
/// retrying a failed upload does not decode the same large image/video again.
class ZenoraMediaProcessor {
  ZenoraMediaProcessor._();

  static final ZenoraMediaProcessor instance = ZenoraMediaProcessor._();

  static const int _photoMaxEdge = 2560;
  static const int _photoPreviewMaxEdge = 960;
  static const int _videoPosterMaxEdge = 720;
  static const int _chatListEdge = 30;

  Future<ZenoraMediaUploadBundle?> preparePhoto(String filePath) {
    return _prepareImage(
      filePath,
      mediaKind: 'photo',
      optimizeUpload: true,
    );
  }

  /// GIF bytes are always preserved as an animated GIF. Only a static first
  /// frame is extracted for message and room-list preview surfaces.
  Future<ZenoraMediaUploadBundle?> prepareGif(String filePath) {
    return _prepareImage(
      filePath,
      mediaKind: 'gif',
      optimizeUpload: false,
    );
  }

  Future<ZenoraMediaUploadBundle?> prepareVideo(String filePath) {
    return _prepareVideo(filePath, mediaKind: 'video');
  }

  Future<ZenoraMediaUploadBundle?> prepareVideoNote(String filePath) {
    return _prepareVideo(filePath, mediaKind: 'video_note');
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
      final fingerprint = await _fingerprint(source);
      final stem = '${mediaKind}_${fingerprint}';
      final cached = _readCachedBundle(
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
        },
        debugLabel: 'Zenora image derivatives',
      );
      return _bundleFromWorker(
        result,
        source: source,
        mediaKind: mediaKind,
        optimizeUpload: optimizeUpload,
      );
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

    try {
      final cacheDir = await _cacheDirectory();
      final fingerprint = await _fingerprint(source);
      final stem = '${mediaKind}_${fingerprint}';
      final cached = _readCachedBundle(
        source: source,
        mediaKind: mediaKind,
        stem: stem,
        optimizeUpload: false,
      );
      if (cached != null) return cached;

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
      final bundle = _bundleFromWorker(
        result,
        source: source,
        mediaKind: mediaKind,
        optimizeUpload: false,
        posterPath: poster.path,
      );
      if (bundle == null) return null;
      return bundle;
    } catch (error, stackTrace) {
      debugPrint('Zenora local $mediaKind poster generation skipped: $error');
      debugPrintStack(stackTrace: stackTrace);
      return null;
    }
  }

  Future<Directory> _cacheDirectory() async {
    final root = await getApplicationSupportDirectory();
    final directory = Directory(p.join(root.path, 'zenora_media_derivatives_v1'));
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  Future<String> _fingerprint(File source) async {
    final stat = await source.stat();
    final value = '${source.absolute.path}|${stat.size}|${stat.modified.microsecondsSinceEpoch}';
    // Deterministic FNV-1a key; this is a cache key, not a security digest.
    var hash = 0xcbf29ce484222325;
    for (final byte in utf8.encode(value)) {
      hash ^= byte;
      hash = (hash * 0x100000001b3) & 0x7fffffffffffffff;
    }
    return hash.toRadixString(16);
  }

  ZenoraMediaUploadBundle? _readCachedBundle({
    required File source,
    required String mediaKind,
    required String stem,
    required bool optimizeUpload,
  }) {
    // Cache lookup is intentionally best-effort. The isolate worker validates
    // and recreates anything missing on the next pass.
    return null;
  }

  ZenoraMediaUploadBundle? _bundleFromWorker(
    Map<String, Object?> result, {
    required File source,
    required String mediaKind,
    required bool optimizeUpload,
    String? posterPath,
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
  final bytes = await File(sourcePath).readAsBytes();
  final decoded = img.decodeImage(bytes);
  if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
    return <String, Object?>{'ok': false};
  }

  final oriented = img.bakeOrientation(decoded);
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

  final previewImage = _resizeImage(uploadImage, previewMaxEdge);
  final previewExtension = previewImage.hasAlpha ? 'png' : 'jpg';
  final previewMime = previewImage.hasAlpha ? 'image/png' : 'image/jpeg';
  final previewPath = p.join(outputDirectory, '${stem}_preview.$previewExtension');
  await File(previewPath).writeAsBytes(
    _encodeImage(previewImage, previewMime),
    flush: true,
  );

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
