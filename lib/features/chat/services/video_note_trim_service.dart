import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class VideoNoteTrimResult {
  const VideoNoteTrimResult({required this.filePath, required this.durationMilliseconds});
  final String filePath;
  final int durationMilliseconds;
  int get durationSeconds => (durationMilliseconds / 1000).round().clamp(1, 60).toInt();
}

/// Media3-backed MP4 clipping and native filmstrip extraction. The source is never edited in place.
class VideoNoteTrimService {
  VideoNoteTrimService._();
  static const MethodChannel _channel = MethodChannel('zenora_video/trim');
  static const int minimumTrimMilliseconds = 1000;

  static Future<VideoNoteTrimResult> trim({
    required String inputPath,
    required int startMilliseconds,
    required int endMilliseconds,
  }) async {
    final source = inputPath.trim();
    if (source.isEmpty || startMilliseconds < 0 ||
        endMilliseconds - startMilliseconds < minimumTrimMilliseconds) {
      throw ArgumentError('The selected video range is too short.');
    }
    final input = File(source);
    if (!await input.exists() || await input.length() <= 0) {
      throw StateError('The original video note is missing or empty.');
    }
    final support = await getApplicationSupportDirectory();
    final directory = Directory('\${support.path}/zenora-video-note-trim');
    await directory.create(recursive: true);
    final outputPath = '\${directory.path}/video-note-\${DateTime.now().microsecondsSinceEpoch}.mp4';
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'trimVideo',
        <String, dynamic>{
          'inputPath': input.path,
          'outputPath': outputPath,
          'startMilliseconds': startMilliseconds,
          'endMilliseconds': endMilliseconds,
        },
      );
      final savedPath = (result?['path'] ?? '').toString();
      final raw = result?['durationMilliseconds'];
      final duration = raw is num ? raw.round() : int.tryParse((raw ?? '').toString()) ?? 0;
      final output = File(savedPath);
      if (savedPath.isEmpty || duration < minimumTrimMilliseconds ||
          !await output.exists() || await output.length() <= 0) {
        throw StateError('The trimmed video could not be exported.');
      }
      return VideoNoteTrimResult(filePath: savedPath, durationMilliseconds: duration);
    } catch (_) {
      final partial = File(outputPath);
      if (await partial.exists()) { try { await partial.delete(); } catch (_) {} }
      rethrow;
    }
  }

  static Future<List<String>> extractFrames({
    required String filePath,
    required int durationMilliseconds,
    int count = 12,
  }) async {
    if (filePath.trim().isEmpty || durationMilliseconds <= 0) return const <String>[];
    final support = await getApplicationSupportDirectory();
    final directory = Directory('\${support.path}/zenora-video-note-frames');
    await directory.create(recursive: true);
    final result = await _channel.invokeListMethod<dynamic>(
      'extractFrames',
      <String, dynamic>{
        'inputPath': filePath,
        'outputDirectory': directory.path,
        'durationMilliseconds': durationMilliseconds,
        'count': count.clamp(4, 18),
      },
    );
    return (result ?? const <dynamic>[])
        .map((value) => value.toString())
        .where((value) => value.isNotEmpty && File(value).existsSync())
        .toList(growable: false);
  }
}
