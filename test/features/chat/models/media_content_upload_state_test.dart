import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';

void main() {
  group('media content upload state', () {
    test('photo upload state preserves local media metadata and clears on retry', () {
      final pending = ImageContent(
        fileName: 'photo.jpg',
        filePath: '/tmp/photo.jpg',
        mime: 'image/jpeg',
        sizeBytes: 1200,
      );
      final failed = pending.copyWith(
        uploadProgress: 0.65,
        isUploading: false,
        uploadFailed: true,
        uploadError: 'network unavailable',
      );

      expect(failed.filePath, '/tmp/photo.jpg');
      expect(failed.mime, 'image/jpeg');
      expect(failed.sizeBytes, 1200);
      expect(failed.uploadProgress, 0.65);
      expect(failed.uploadFailed, isTrue);
      expect(failed.uploadError, 'network unavailable');

      final retrying = failed.copyWith(
        uploadProgress: 0,
        isUploading: true,
        uploadFailed: false,
        clearUploadError: true,
      );
      expect(retrying.filePath, '/tmp/photo.jpg');
      expect(retrying.isUploading, isTrue);
      expect(retrying.uploadFailed, isFalse);
      expect(retrying.uploadError, isNull);
    });

    test('video upload state preserves local path and retry metadata', () {
      final failed = VideoContent(
        fileName: 'clip.mp4',
        filePath: '/tmp/clip.mp4',
        duration: 12,
        isVideoNote: false,
        uploadProgress: 0.4,
        uploadFailed: true,
        uploadError: 'timeout',
      );

      final retrying = failed.copyWith(
        uploadProgress: 0,
        isUploading: true,
        uploadFailed: false,
        clearUploadError: true,
      );
      expect(retrying.filePath, '/tmp/clip.mp4');
      expect(retrying.duration, 12);
      expect(retrying.isVideoNote, isFalse);
      expect(retrying.isUploading, isTrue);
      expect(retrying.uploadError, isNull);
    });

    test('document upload state retains file metadata when cancelled and retried', () {
      final pending = DocumentContent(
        fileName: 'report.pdf',
        filePath: '/tmp/report.pdf',
        mime: 'application/pdf',
        sizeBytes: 4096,
      );
      final cancelled = pending.copyWith(
        uploadProgress: 0,
        isUploading: false,
        uploadFailed: true,
        uploadError: 'Upload cancelled. Retry to send this file.',
      );

      expect(cancelled.filePath, '/tmp/report.pdf');
      expect(cancelled.fileName, 'report.pdf');
      expect(cancelled.mime, 'application/pdf');
      expect(cancelled.sizeBytes, 4096);
      expect(cancelled.uploadFailed, isTrue);

      final retrying = cancelled.copyWith(
        uploadProgress: 0,
        isUploading: true,
        uploadFailed: false,
        clearUploadError: true,
      );
      expect(retrying.filePath, '/tmp/report.pdf');
      expect(retrying.isUploading, isTrue);
      expect(retrying.uploadFailed, isFalse);
      expect(retrying.uploadError, isNull);
    });
  });
}
