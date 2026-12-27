import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_auto_download_scanner.dart';

const _protected = 'https://miladalizadw.ir/telegram/api/media_download.php?path=uploads/test-media.bin';

MessageModel _message({
  required String id,
  required String senderId,
  required MessageContent content,
  required MessageContentType contentType,
  bool isChannelGroupMirror = false,
}) {
  return MessageModel(
    id: id,
    senderId: senderId,
    messageType: MessageType.normal,
    messageContentType: contentType,
    content: content,
    timestamp: DateTime(2026, 12, 27),
    userStates: <String, MessageState>{},
    isChannelGroupMirror: isChannelGroupMirror,
  );
}

List<ZenoraAutoDownloadCandidate> _plan(
  List<MessageModel> messages, {
  ChatType roomType = ChatType.private,
  String currentUserId = '1',
  bool isSavedMessages = false,
}) {
  return ZenoraAutoDownloadScanner.buildPlan(
    roomId: '5',
    roomType: roomType,
    currentUserId: currentUserId,
    messages: messages,
    isSavedMessages: isSavedMessages,
  );
}

void main() {
  group('ZenoraAutoDownloadScanner', () {
    test('scans all supported incoming media types with widget-compatible keys', () {
      final messages = <MessageModel>[
        _message(
          id: '10',
          senderId: '2',
          content: ImageContent(
            downloadUrl: _protected,
            fileName: 'photo.jpg',
            uploadId: 7,
            sizeBytes: 1200,
          ),
          contentType: MessageContentType.image,
        ),
        _message(
          id: '11',
          senderId: '2',
          content: VideoContent(
            downloadUrl: _protected,
            fileName: 'clip.mp4',
            uploadId: 8,
            sizeBytes: 5000,
          ),
          contentType: MessageContentType.video,
        ),
        _message(
          id: '12',
          senderId: '2',
          content: VideoContent(
            downloadUrl: _protected,
            fileName: 'note.mp4',
            isVideoNote: true,
            sizeBytes: 6000,
          ),
          contentType: MessageContentType.video,
        ),
        _message(
          id: '13',
          senderId: '2',
          content: AudioContent(
            downloadUrl: _protected,
            fileName: 'voice.m4a',
            isMusic: false,
            sizeBytes: 1000,
          ),
          contentType: MessageContentType.audio,
        ),
        _message(
          id: '14',
          senderId: '2',
          content: AudioContent(
            downloadUrl: _protected,
            fileName: 'track.mp3',
            isMusic: true,
            sizeBytes: 10000,
          ),
          contentType: MessageContentType.audio,
        ),
        _message(
          id: '15',
          senderId: '2',
          content: DocumentContent(
            downloadUrl: _protected,
            fileName: 'document.pdf',
            sizeBytes: 20000,
          ),
          contentType: MessageContentType.file,
        ),
        _message(
          id: '16',
          senderId: '2',
          content: GIFContent(
            downloadUrl: _protected,
            fileName: 'loop.mp4',
            uploadId: 91,
            sizeBytes: 30000,
          ),
          contentType: MessageContentType.GIF,
        ),
      ];

      final plan = _plan(messages);
      expect(plan.map((item) => item.mediaType).toList(), <String>[
        'photo',
        'video',
        'videoNote',
        'voice',
        'music',
        'file',
        'gif',
      ]);
      expect(plan.map((item) => item.cacheKey).toList(), <String>[
        'photo_10_7',
        'video_11_8',
        'video-note:5:12',
        'voice-5-13',
        'music-5-14',
        'document_5:15',
        'gif-91',
      ]);
      expect(plan.every((item) => item.downloadUrl == _protected), isTrue);
    });

    test('includes outgoing private messages for other signed-in devices', () {
      final incoming = _message(
        id: '20',
        senderId: '2',
        content: ImageContent(downloadUrl: _protected),
        contentType: MessageContentType.image,
      );
      final outgoing = _message(
        id: '21',
        senderId: '1',
        content: ImageContent(downloadUrl: _protected),
        contentType: MessageContentType.image,
      );

      expect(_plan(<MessageModel>[incoming, outgoing]).map((x) => x.messageId),
          <String>['20', '21']);
    });

    test('channel posts are incoming for auto-download even when authored by current user', () {
      final ownChannelPost = _message(
        id: '30',
        senderId: '1',
        content: ImageContent(downloadUrl: _protected),
        contentType: MessageContentType.image,
      );

      final plan = _plan(
        <MessageModel>[ownChannelPost],
        roomType: ChatType.channel,
        currentUserId: '',
      );

      expect(plan, hasLength(1));
      expect(plan.single.messageId, '30');
    });


    test('Saved Messages includes media authored by the current account', () {
      final ownSavedMessage = _message(
        id: '31',
        senderId: '1',
        content: ImageContent(downloadUrl: _protected),
        contentType: MessageContentType.image,
      );

      final plan = _plan(
        <MessageModel>[ownSavedMessage],
        isSavedMessages: true,
      );

      expect(plan, hasLength(1));
      expect(plan.single.messageId, '31');
    });

    test('group includes incoming and outgoing messages', () {
      final incoming = _message(
        id: '32',
        senderId: '2',
        content: ImageContent(downloadUrl: _protected),
        contentType: MessageContentType.image,
      );
      final outgoing = _message(
        id: '33',
        senderId: '1',
        content: ImageContent(downloadUrl: _protected),
        contentType: MessageContentType.image,
      );

      final plan = _plan(
        <MessageModel>[incoming, outgoing],
        roomType: ChatType.group,
      );

      expect(plan.map((item) => item.messageId), <String>['32', '33']);
    });

    test('recognizes a complete local media file so it is not downloaded twice', () async {
      final directory = await Directory.systemTemp.createTemp('zenora-local-media-');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/sent-photo.jpg');
      await file.writeAsBytes(<int>[1, 2, 3], flush: true);
      expect(ZenoraAutoDownloadScanner.hasValidLocalFile(file.path), isTrue);
      expect(ZenoraAutoDownloadScanner.hasValidLocalFile('${directory.path}/missing.jpg'), isFalse);
      expect(ZenoraAutoDownloadScanner.hasValidLocalFile(''), isFalse);
    });

    test('ordinary rooms do not plan until the authenticated user is known', () {
      final message = _message(
        id: '34',
        senderId: '1',
        content: ImageContent(downloadUrl: _protected),
        contentType: MessageContentType.image,
      );

      expect(_plan(<MessageModel>[message], currentUserId: ''), isEmpty);
    });

    test('mixed album plans each photo and video attachment independently', () {
      final album = _message(
        id: '40',
        senderId: '2',
        content: ImageContent(
          mediaItems: <Map<String, dynamic>>[
            <String, dynamic>{
              'uploadId': 101,
              'mediaKind': 'photo',
              'fileName': 'a.jpg',
              'downloadUrl': _protected,
              'sizeBytes': 100,
            },
            <String, dynamic>{
              'uploadId': 102,
              'mediaKind': 'video',
              'fileName': 'b.mp4',
              'downloadUrl': _protected,
              'sizeBytes': 200,
            },
          ],
        ),
        contentType: MessageContentType.image,
      );

      final plan = _plan(<MessageModel>[album]);
      expect(plan.map((item) => item.cacheKey).toList(),
          <String>['photo_40_101', 'video_40_102']);
      expect(plan.map((item) => item.mediaType).toList(),
          <String>['photo', 'video']);
      expect(plan.every((item) => item.updateMediaItemPath), isTrue);
    });

    test('pending and failed messages are not scheduled', () {
      final messages = <MessageModel>[
        _message(
          id: '50',
          senderId: '2',
          content: ImageContent(
            downloadUrl: _protected,
            isUploading: true,
          ),
          contentType: MessageContentType.image,
        ),
        _message(
          id: '51',
          senderId: '2',
          content: VideoContent(
            downloadUrl: _protected,
            uploadFailed: true,
          ),
          contentType: MessageContentType.video,
        ),
      ];

      expect(_plan(messages), isEmpty);
    });

    test('local-id is used for not-yet-server-identified received messages', () {
      final message = MessageModel(
        id: null,
        localId: 'local-voice-1',
        senderId: '2',
        messageType: MessageType.normal,
        messageContentType: MessageContentType.audio,
        content: AudioContent(downloadUrl: _protected, isMusic: false),
        timestamp: DateTime(2026, 12, 27),
        userStates: <String, MessageState>{},
      );

      final plan = _plan(<MessageModel>[message]);
      expect(plan.single.messageId, 'local-voice-1');
      expect(plan.single.cacheKey, 'voice-5-local-voice-1');
    });
  });
}
