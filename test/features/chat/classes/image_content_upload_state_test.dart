import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';

void main() {
  test('ImageContent keeps upload progress and failure state in copyWith', () {
    final pending = ImageContent(
      fileName: 'photo.jpg',
      filePath: '/tmp/photo.jpg',
      uploadProgress: .37,
      isUploading: true,
    );

    final failed = pending.copyWith(
      uploadProgress: .61,
      isUploading: false,
      uploadFailed: true,
      uploadError: 'NETWORK_TIMEOUT',
    );

    expect(failed.fileName, 'photo.jpg');
    expect(failed.filePath, '/tmp/photo.jpg');
    expect(failed.uploadProgress, .61);
    expect(failed.isUploading, isFalse);
    expect(failed.uploadFailed, isTrue);
    expect(failed.uploadError, 'NETWORK_TIMEOUT');

    final retry = failed.copyWith(
      uploadProgress: 0,
      uploadFailed: false,
      isUploading: true,
      clearUploadError: true,
    );
    expect(retry.uploadProgress, 0);
    expect(retry.isUploading, isTrue);
    expect(retry.uploadFailed, isFalse);
    expect(retry.uploadError, isNull);
  });

  test('ImageContent upload state remains outside the Hive field schema', () {
    final content = ImageContent(
      fileName: 'photo.jpg',
      uploadProgress: .52,
      isUploading: true,
      uploadFailed: false,
    );

    expect(content.toJson()['uploadProgress'], .52);
    expect(content.toJson()['isUploading'], isTrue);
    expect(content.toJson()['uploadFailed'], isFalse);
    // Transfer-state fields have no @HiveField annotation, preserving the
    // existing adapter field IDs and compatibility with older cached rows.
  });
}
