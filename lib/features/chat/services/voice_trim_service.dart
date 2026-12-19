import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class VoiceTrimResult {
  const VoiceTrimResult({
    required this.filePath,
    required this.durationMilliseconds,
  });

  final String filePath;
  final int durationMilliseconds;

  int get durationSeconds =>
      (durationMilliseconds / 1000).round().clamp(1, 86400).toInt();
}

/// Performs a lossless AAC trim on Android without re-encoding the voice note.
/// The original recording is never modified; the result is written separately.
class VoiceTrimService {
  VoiceTrimService._();

  static const MethodChannel _channel = MethodChannel('zenora_voice/trim');
  static const int minimumTrimMilliseconds = 120;

  static Future<VoiceTrimResult> trim({
    required String inputPath,
    required int startMilliseconds,
    required int endMilliseconds,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('Native voice trimming is currently supported on Android.');
    }

    final source = inputPath.trim();
    if (source.isEmpty || startMilliseconds < 0 ||
        endMilliseconds - startMilliseconds < minimumTrimMilliseconds) {
      throw ArgumentError('The selected voice range is invalid.');
    }

    final input = File(source);
    if (!await input.exists() || await input.length() <= 0) {
      throw StateError('The original voice recording is missing or empty.');
    }

    final directory = await getApplicationDocumentsDirectory();
    final outputDirectory = Directory('${directory.path}/zenora-voice-trim');
    await outputDirectory.create(recursive: true);
    final outputPath =
        '${outputDirectory.path}/voice-trim-${DateTime.now().microsecondsSinceEpoch}.m4a';

    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'trimAudio',
        <String, dynamic>{
          'inputPath': input.path,
          'outputPath': outputPath,
          'startMilliseconds': startMilliseconds,
          'endMilliseconds': endMilliseconds,
        },
      );

      final savedPath = (result?['path'] ?? '').toString();
      final duration = result?['durationMilliseconds'];
      final durationMilliseconds = duration is num
          ? duration.round()
          : int.tryParse((duration ?? '').toString()) ?? 0;
      final output = File(savedPath);

      if (savedPath.isEmpty ||
          durationMilliseconds < minimumTrimMilliseconds ||
          !await output.exists() ||
          await output.length() <= 0) {
        throw StateError('The trimmed voice file could not be created.');
      }

      return VoiceTrimResult(
        filePath: savedPath,
        durationMilliseconds: durationMilliseconds,
      );
    } catch (_) {
      final partial = File(outputPath);
      if (await partial.exists()) {
        try {
          await partial.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }
}
