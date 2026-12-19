import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class VideoNoteMediaPreview {
  const VideoNoteMediaPreview({
    required this.durationMilliseconds,
    required this.width,
    required this.height,
    required this.frames,
  });

  final int durationMilliseconds;
  final int width;
  final int height;
  final List<Uint8List> frames;
}

class VideoNoteTrimResult {
  const VideoNoteTrimResult({
    required this.filePath,
    required this.durationMilliseconds,
  });

  final String filePath;
  final int durationMilliseconds;
}

/// Android media operations for Telegram-style circular Video Notes.
/// Preview frames are decoded from the real MP4; trimming is performed by
/// Media3 Transformer so both audio and video remain synchronized.
class VideoNoteTrimService {
  VideoNoteTrimService._();

  static const MethodChannel _channel =
      MethodChannel('zenora_video_note/media');
  static const int minimumTrimMilliseconds = 350;

  static bool isValidRange({
    required int startMilliseconds,
    required int endMilliseconds,
    required int durationMilliseconds,
  }) {
    return durationMilliseconds > 0 &&
        startMilliseconds >= 0 &&
        endMilliseconds <= durationMilliseconds &&
        endMilliseconds - startMilliseconds >= minimumTrimMilliseconds;
  }

  static int thumbnailIndexForRange({
    required int startMilliseconds,
    required int endMilliseconds,
    required int durationMilliseconds,
    required int frameCount,
  }) {
    if (frameCount <= 1 || durationMilliseconds <= 0) return 0;
    final midpoint = (startMilliseconds + endMilliseconds) / 2;
    final fraction = (midpoint / durationMilliseconds).clamp(0.0, 1.0);
    return (fraction * (frameCount - 1)).round().clamp(0, frameCount - 1).toInt();
  }

  static Future<VideoNoteMediaPreview> inspect({
    required String filePath,
    int frameCount = 12,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError(
        'Video Note preview extraction is currently supported on Android.',
      );
    }
    final normalizedPath = filePath.trim();
    final source = File(normalizedPath);
    if (normalizedPath.isEmpty ||
        !await source.exists() ||
        await source.length() <= 0) {
      throw StateError('The recorded Video Note file is missing or empty.');
    }

    final payload = await _channel.invokeMapMethod<String, dynamic>(
      'extractPreview',
      <String, dynamic>{
        'filePath': source.path,
        'frameCount': frameCount.clamp(2, 20),
      },
    );
    final duration = (payload?['durationMilliseconds'] as num?)?.round() ?? 0;
    final width = (payload?['width'] as num?)?.round() ?? 0;
    final height = (payload?['height'] as num?)?.round() ?? 0;
    final rawFrames = payload?['frames'];
    final frames = <Uint8List>[];
    if (rawFrames is List) {
      for (final frame in rawFrames) {
        if (frame is Uint8List && frame.isNotEmpty) {
          frames.add(frame);
        } else if (frame is List<int> && frame.isNotEmpty) {
          frames.add(Uint8List.fromList(frame));
        }
      }
    }
    if (duration < minimumTrimMilliseconds) {
      throw StateError('The recorded Video Note is too short to trim.');
    }
    if (frames.isEmpty) {
      throw StateError('Video preview frames could not be extracted.');
    }
    return VideoNoteMediaPreview(
      durationMilliseconds: duration,
      width: width,
      height: height,
      frames: List<Uint8List>.unmodifiable(frames),
    );
  }

  static Future<VideoNoteTrimResult> trim({
    required String inputPath,
    required int startMilliseconds,
    required int endMilliseconds,
    required int durationMilliseconds,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError(
        'Video Note trimming is currently supported on Android.',
      );
    }
    if (!isValidRange(
      startMilliseconds: startMilliseconds,
      endMilliseconds: endMilliseconds,
      durationMilliseconds: durationMilliseconds,
    )) {
      throw ArgumentError('The selected Video Note range is invalid.');
    }
    final source = File(inputPath.trim());
    if (!await source.exists() || await source.length() <= 0) {
      throw StateError('The original Video Note is missing or empty.');
    }

    final directory = await getApplicationSupportDirectory();
    final outputDirectory =
        Directory('${directory.path}/zenora-video-note-trim');
    await outputDirectory.create(recursive: true);
    final outputPath =
        '${outputDirectory.path}/video-note-trim-${DateTime.now().microsecondsSinceEpoch}.mp4';
    final output = File(outputPath);

    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'trimVideo',
        <String, dynamic>{
          'inputPath': source.path,
          'outputPath': outputPath,
          'startMilliseconds': startMilliseconds,
          'endMilliseconds': endMilliseconds,
        },
      );
      final savedPath = (result?['path'] ?? '').toString().trim();
      final trimmedDuration =
          (result?['durationMilliseconds'] as num?)?.round() ?? 0;
      final savedFile = File(savedPath);
      if (savedPath.isEmpty ||
          trimmedDuration < minimumTrimMilliseconds ||
          !await savedFile.exists() ||
          await savedFile.length() <= 0) {
        throw StateError('The trimmed Video Note file could not be created.');
      }
      return VideoNoteTrimResult(
        filePath: savedPath,
        durationMilliseconds: trimmedDuration,
      );
    } catch (_) {
      if (await output.exists()) {
        try {
          await output.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  static Future<String> saveThumbnail(Uint8List bytes) async {
    if (bytes.isEmpty) {
      throw ArgumentError('A real Video Note preview frame is required.');
    }
    final directory = await getApplicationSupportDirectory();
    final thumbnailDirectory =
        Directory('${directory.path}/zenora-video-note-thumbnails');
    await thumbnailDirectory.create(recursive: true);
    final path =
        '${thumbnailDirectory.path}/video-note-${DateTime.now().microsecondsSinceEpoch}.jpg';
    await File(path).writeAsBytes(bytes, flush: true);
    return path;
  }

  static Future<void> deleteFile(String? filePath) async {
    final path = (filePath ?? '').trim();
    if (path.isEmpty) return;
    final file = File(path);
    if (await file.exists()) {
      try {
        await file.delete();
      } catch (_) {}
    }
  }
}
