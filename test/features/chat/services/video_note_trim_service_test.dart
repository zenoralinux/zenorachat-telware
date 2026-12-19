import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/services/video_note_trim_service.dart';

void main() {
  test('rejects empty or too-short video trim ranges before native dispatch', () async {
    await expectLater(
      VideoNoteTrimService.trim(
        inputPath: '',
        startMilliseconds: 0,
        endMilliseconds: 900,
      ),
      throwsArgumentError,
    );
    await expectLater(
      VideoNoteTrimService.trim(
        inputPath: '/does/not/matter.mp4',
        startMilliseconds: 100,
        endMilliseconds: 900,
      ),
      throwsArgumentError,
    );
  });

  test('rejects attempts to merge fewer than two camera segments', () async {
    await expectLater(
      VideoNoteTrimService.mergeSegments(
        inputPaths: const <String>[],
        outputPath: '/tmp/video-note-merged.mp4',
      ),
      throwsArgumentError,
    );
  });

  test('Video Note trim duration is normalized to a valid send duration', () {
    const result = VideoNoteTrimResult(
      filePath: '/cache/trimmed.mp4',
      durationMilliseconds: 6200,
    );
    expect(result.durationSeconds, 6);
  });
}
