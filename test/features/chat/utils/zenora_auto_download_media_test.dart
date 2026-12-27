import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_auto_download_media.dart';

MessageModel _message({
  required MessageContentType type,
  required MessageContent content,
}) =>
    MessageModel(
      senderId: 'peer-1',
      messageType: MessageType.normal,
      messageContentType: type,
      content: content,
      timestamp: DateTime(2026, 12, 27),
      id: '42',
      userStates: <String, MessageState>{},
    );

String _resolve({
  dynamic downloadUrl,
  dynamic publicUrl,
  dynamic storedName,
}) {
  final explicit = (downloadUrl ?? '').toString().trim();
  if (explicit.isNotEmpty) return 'protected:' + explicit;
  final public = (publicUrl ?? '').toString().trim();
  if (public.isNotEmpty) return 'protected:' + public;
  final stored = (storedName ?? '').toString().trim();
  return stored.isEmpty ? '' : 'protected-name:' + stored;
}

void main() {
  group('central automatic media descriptors', () {
    test('documents resolve a public upload URL into the protected route', () {
      final message = _message(
        type: MessageContentType.file,
        content: DocumentContent(
          fileName: 'report.pdf',
          mediaUrl: 'https://zenora.test/telegram/uploads/report.pdf',
          storedName: 'report.pdf',
          sizeBytes: 1200,
        ),
      );

      final items = buildZenoraAutoDownloadDescriptors(
        message: message,
        roomId: 'room-7',
        chatType: 'private',
        resolveUrl: _resolve,
      );

      expect(items, hasLength(1));
      expect(items.single.url,
          'protected:https://zenora.test/telegram/uploads/report.pdf');
      expect(items.single.cacheKey, 'document_room-7:42');
      expect(items.single.mediaType, 'files');
      expect(items.single.sizeBytes, 1200);
    });

    test('mixed albums enqueue each attachment with its own media policy', () {
      final message = _message(
        type: MessageContentType.image,
        content: ImageContent(
          mediaItems: <Map<String, dynamic>>[
            <String, dynamic>{
              'media_kind': 'photo',
              'uploadId': 11,
              'fileUrl': 'https://zenora.test/telegram/uploads/one.jpg',
              'fileName': 'one.jpg',
              'sizeBytes': 100,
            },
            <String, dynamic>{
              'media_kind': 'video',
              'upload_id': 12,
              'file_url': 'https://zenora.test/telegram/uploads/two.mp4',
              'file_name': 'two.mp4',
              'size_bytes': 200,
            },
            <String, dynamic>{
              'media_kind': 'document',
              'uploadId': 13,
              'fileUrl': 'https://zenora.test/telegram/uploads/three.pdf',
              'fileName': 'three.pdf',
              'sizeBytes': 300,
            },
          ],
        ),
      );

      final items = buildZenoraAutoDownloadDescriptors(
        message: message,
        roomId: 'room-7',
        chatType: 'group',
        resolveUrl: _resolve,
      );

      expect(items, hasLength(3));
      expect(items.map((item) => item.mediaType).toList(),
          <String>['photos', 'videos', 'files']);
      expect(items.map((item) => item.uploadId).toList(), <int>[11, 12, 13]);
      expect(items.every((item) => item.updateMediaItemPath), isTrue);
      expect(items.map((item) => item.mediaItemIndex).toList(),
          <int?>[0, 1, 2]);
      expect(items.map((item) => item.cacheKey).toList(),
          <String>['photo_42_11', 'video_42_12', 'file_42_13']);
    });

    test('voice and music use different policy categories and cache keys', () {
      final voice = _message(
        type: MessageContentType.audio,
        content: AudioContent(
          mediaUrl: 'https://zenora.test/telegram/uploads/voice.m4a',
          fileName: 'voice.m4a',
          isMusic: false,
          duration: 8,
        ),
      );
      final music = _message(
        type: MessageContentType.audio,
        content: AudioContent(
          mediaUrl: 'https://zenora.test/telegram/uploads/music.mp3',
          fileName: 'music.mp3',
          isMusic: true,
          duration: 180,
        ),
      );

      final voiceItem = buildZenoraAutoDownloadDescriptors(
        message: voice,
        roomId: 'room-7',
        chatType: 'private',
        resolveUrl: _resolve,
      ).single;
      final musicItem = buildZenoraAutoDownloadDescriptors(
        message: music,
        roomId: 'room-7',
        chatType: 'private',
        resolveUrl: _resolve,
      ).single;

      expect(voiceItem.mediaType, 'voice');
      expect(voiceItem.cacheKey, 'voice-room-7-42');
      expect(musicItem.mediaType, 'audio');
      expect(musicItem.cacheKey, 'music-room-7-42');
    });

    test('Video Notes keep their dedicated cache namespace and policy', () {
      final message = _message(
        type: MessageContentType.video,
        content: VideoContent(
          mediaUrl: 'https://zenora.test/telegram/uploads/note.mp4',
          fileName: 'note.mp4',
          uploadId: 55,
          isVideoNote: true,
          sizeBytes: 4096,
        ),
      );

      final item = buildZenoraAutoDownloadDescriptors(
        message: message,
        roomId: 'room-7',
        chatType: 'private',
        resolveUrl: _resolve,
      ).single;

      expect(item.cacheKey, 'video-note_room-7:42_55');
      expect(item.mediaType, 'videoNotes');
      expect(item.sizeBytes, 4096);
    });
  });
}
