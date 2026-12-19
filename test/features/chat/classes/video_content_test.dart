import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';

void main() {
  test('VideoContent copyWith retains Video Note identity and metadata', () {
    final original = VideoContent(
      mediaUrl: 'https://example.invalid/video.mp4',
      fileName: 'note.mp4',
      filePath: '/cache/note.mp4',
      duration: 8,
      isVideoNote: true,
      thumbnailUrl: 'https://example.invalid/poster.jpg',
      downloadUrl: 'https://example.invalid/media_download.php?path=x',
      caption: 'hello',
    );
    final updated = original.copyWith(filePath: '/cache/note-updated.mp4');
    expect(updated.isVideoNote, isTrue);
    expect(updated.thumbnailUrl, original.thumbnailUrl);
    expect(updated.downloadUrl, original.downloadUrl);
    expect(updated.caption, 'hello');
    expect(updated.duration, 8);
    expect(updated.filePath, '/cache/note-updated.mp4');
  });

  test('VideoContent preserves transient upload progress across copyWith', () {
    final pending = VideoContent(
      fileName: 'note.mp4',
      filePath: '/cache/note.mp4',
      isVideoNote: true,
      uploadProgress: .42,
      isUploading: true,
    );
    final failed = pending.copyWith(
      isUploading: false,
      uploadFailed: true,
      uploadError: 'NETWORK_TIMEOUT',
    );
    expect(failed.isVideoNote, isTrue);
    expect(failed.uploadProgress, .42);
    expect(failed.isUploading, isFalse);
    expect(failed.uploadFailed, isTrue);
    expect(failed.uploadError, 'NETWORK_TIMEOUT');
    final retry = failed.copyWith(
      uploadProgress: 0,
      uploadFailed: false,
      clearUploadError: true,
    );
    expect(retry.uploadFailed, isFalse);
    expect(retry.uploadError, isNull);
  });

  test('ordinary VideoContent remains an ordinary rectangular video', () {
    final ordinary = VideoContent(mediaUrl: 'https://example.invalid/movie.mp4');
    expect(ordinary.isVideoNote, isFalse);
    expect(ordinary.thumbnailUrl, isNull);
    expect(ordinary.downloadUrl, isNull);
  });
}
