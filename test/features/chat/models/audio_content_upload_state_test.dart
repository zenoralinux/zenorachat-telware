import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';

void main() {
  test('voice upload error survives state updates and clears on retry', () {
    final failed = AudioContent(
      filePath: '/tmp/voice.m4a',
      uploadFailed: true,
      uploadError: 'Voice upload failed during chunk 1 (HTTP 413): TOO_LARGE',
    );

    final retrying = failed.copyWith(
      uploadProgress: 0,
      isUploading: true,
      uploadFailed: false,
      clearUploadError: true,
    );

    expect(retrying.filePath, '/tmp/voice.m4a');
    expect(retrying.uploadError, isNull);
    expect(retrying.uploadFailed, isFalse);
    expect(retrying.isUploading, isTrue);

    final failedAgain = retrying.copyWith(
      isUploading: false,
      uploadFailed: true,
      uploadError: 'Voice upload failed during finalization: MIME_NOT_ALLOWED',
    );
    expect(failedAgain.uploadError, contains('MIME_NOT_ALLOWED'));
  });
}
