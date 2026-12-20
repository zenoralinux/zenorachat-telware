import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Editing parameters kept with one selected gallery video until Send is tapped.
/// The original media is never modified.
class AttachmentVideoEditDraft {
  const AttachmentVideoEditDraft({
    required this.startMilliseconds,
    required this.endMilliseconds,
    required this.sourceDurationMilliseconds,
  });

  final int startMilliseconds;
  final int endMilliseconds;
  final int sourceDurationMilliseconds;

  int get selectedDurationMilliseconds =>
      (endMilliseconds - startMilliseconds)
          .clamp(0, sourceDurationMilliseconds)
          .toInt();

  int get durationSeconds =>
      (selectedDurationMilliseconds / 1000).round().clamp(1, 3600).toInt();

  bool get requiresExport =>
      startMilliseconds > 20 ||
      endMilliseconds < sourceDurationMilliseconds - 20;

  bool get isValid =>
      sourceDurationMilliseconds > 0 &&
      startMilliseconds >= 0 &&
      endMilliseconds <= sourceDurationMilliseconds &&
      selectedDurationMilliseconds >= 1000;
}

/// Separate gallery-video adapter. It shares the already shipped native
/// Media3 channel with Video Notes, but keeps its own files and edit lifecycle.
class AttachmentVideoEditorService {
  AttachmentVideoEditorService._();

  static const MethodChannel _channel = MethodChannel('zenora_video/trim');

  static Future<List<String>> extractFilmstripFrames({
    required String inputPath,
    required int durationMilliseconds,
    int count = 18,
  }) async {
    final source = File(inputPath);
    if (!await source.exists() || await source.length() <= 0) {
      throw StateError('The selected video is missing or empty.');
    }
    if (durationMilliseconds <= 0) {
      throw ArgumentError('The video duration must be greater than zero.');
    }

    final temp = await getTemporaryDirectory();
    final directory = Directory(
      '${temp.path}/zenora-attachment-editor/frames-${DateTime.now().microsecondsSinceEpoch}',
    );
    await directory.create(recursive: true);

    try {
      final result = await _channel.invokeListMethod<dynamic>(
        'extractFrames',
        <String, dynamic>{
          'inputPath': source.path,
          'outputDirectory': directory.path,
          'durationMilliseconds': durationMilliseconds,
          'count': count.clamp(8, 18),
        },
      );
      final paths = (result ?? const <dynamic>[])
          .map((item) => item.toString())
          .where((path) => path.isNotEmpty)
          .toList(growable: false);
      if (paths.isEmpty) {
        throw StateError('No video frames could be prepared.');
      }
      return paths;
    } catch (_) {
      await deleteFiles(directory.listSync().whereType<File>().map((f) => f.path));
      try {
        if (await directory.exists()) await directory.delete(recursive: true);
      } catch (_) {}
      rethrow;
    }
  }

  static Future<File> exportTrim({
    required String inputPath,
    required AttachmentVideoEditDraft draft,
  }) async {
    final source = File(inputPath);
    if (!draft.isValid) {
      throw ArgumentError('The selected video trim range is invalid.');
    }
    if (!await source.exists() || await source.length() <= 0) {
      throw StateError('The selected video is missing or empty.');
    }
    if (!draft.requiresExport) return source;

    final temp = await getTemporaryDirectory();
    final directory = Directory('${temp.path}/zenora-attachment-editor/exports');
    await directory.create(recursive: true);
    final outputPath =
        '${directory.path}/attachment-${DateTime.now().microsecondsSinceEpoch}.mp4';

    try {
      final response = await _channel.invokeMapMethod<String, dynamic>(
        'trimAttachmentVideo',
        <String, dynamic>{
          'inputPath': source.path,
          'outputPath': outputPath,
          'startMilliseconds': draft.startMilliseconds,
          'endMilliseconds': draft.endMilliseconds,
        },
      );
      final output = File((response?['path'] ?? outputPath).toString());
      final reportedDuration = response?['durationMilliseconds'];
      final duration = reportedDuration is num
          ? reportedDuration.round()
          : int.tryParse((reportedDuration ?? '').toString()) ?? 0;
      if (!await output.exists() ||
          await output.length() <= 0 ||
          duration < 1000) {
        throw StateError('The trimmed video export is incomplete.');
      }
      return output;
    } catch (_) {
      final partial = File(outputPath);
      try {
        if (await partial.exists()) await partial.delete();
      } catch (_) {}
      rethrow;
    }
  }

  static Future<void> deleteFiles(Iterable<String> paths) async {
    for (final path in paths) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }
}
