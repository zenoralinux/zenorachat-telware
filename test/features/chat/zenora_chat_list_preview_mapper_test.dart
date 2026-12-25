import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_chat_list_preview_mapper.dart';

void main() {
  String resolve(dynamic value) => 'https://zenora.test/' + value.toString();
  String protectedDownload(dynamic value) =>
      'https://zenora.test/api/media_download.php?path=' +
      Uri.encodeComponent(value.toString());

  MessageModel? map(Map<String, dynamic> row) =>
      ZenoraChatListPreviewMapper.mapLastMessage(
        row,
        currentUserId: '7',
        resolvePublicUrl: resolve,
        mediaDownloadUrlFromPublicUrl: protectedDownload,
      );

  group('Zenora chat-list preview mapping', () {
    test('keeps forward metadata and forwarded content', () {
      final message = map({
        'last_message_id': 44,
        'last_message_sender_user_id': 7,
        'last_message_body': 'forward source body',
        'last_message_time': '2026-12-16T10:00:00Z',
        'last_message_preview': {
          'kind': 'photo',
          'is_forwarded': true,
          'forwarded_from_message_id': 12,
          'forward_origin': {'type': 'user', 'name': 'Original sender'},
          'forward_content': 'Forwarded caption',
          'chat_list_thumbnail_url': '/uploads/photo-thumb.jpg',
        },
      });

      expect(message, isNotNull);
      expect(message!.messageType, MessageType.forward);
      expect(message.isForward, isTrue);
      expect(message.content, isA<ImageContent>());
      expect((message.content! as ImageContent).caption, 'Forwarded caption');
      expect((message.content! as ImageContent).mediaUrl,
          'https://zenora.test//uploads/photo-thumb.jpg');
    });

    test('maps nested music metadata and decimal duration', () {
      final message = map({
        'last_message_id': 45,
        'last_message_sender_user_id': 7,
        'last_message_body': '',
        'last_message_media_kind': 'music',
        'last_message_time': '2026-12-16T10:01:00Z',
        'last_message_preview': {
          'kind': 'music',
          'duration': 12.75,
          'audio': {
            'title': 'Night Drive',
            'artist': 'Zenora Artist',
            'album': 'Signals',
            'artwork_url': '/uploads/art.jpg',
          },
          'attachments': [
            {
              'upload_id': 91,
              'kind': 'music',
              'mime': 'audio/mpeg',
              'size_bytes': 12345,
              'duration': 12.75,
              'audio': {'title': 'Night Drive', 'artist': 'Zenora Artist'},
              'preview_url': '/uploads/audio-preview.jpg',
            },
          ],
        },
      });

      expect(message, isNotNull);
      final audio = message!.content! as AudioContent;
      expect(message.messageContentType, MessageContentType.audio);
      expect(audio.isMusic, isTrue);
      expect(audio.title, 'Night Drive');
      expect(audio.artist, 'Zenora Artist');
      expect(audio.album, 'Signals');
      expect(audio.duration, 12);
      expect(audio.uploadId, 91);
      expect(audio.downloadUrl, isNull);
      expect(audio.artworkUrl, 'https://zenora.test//uploads/art.jpg');
    });

    test('preserves bounded album attachment metadata', () {
      final message = map({
        'last_message_id': 46,
        'last_message_sender_user_id': 18,
        'last_message_body': 'Holiday',
        'last_message_time': '2026-12-16T10:02:00Z',
        'last_message_preview': {
          'kind': 'album',
          'caption': 'Holiday',
          'attachment_count': 5,
          'attachments': [
            {'upload_id': 1, 'kind': 'photo', 'mime': 'image/jpeg', 'chat_list_thumbnail_url': '/uploads/1.jpg'},
            {'upload_id': 2, 'kind': 'video', 'mime': 'video/mp4', 'chat_list_thumbnail_url': '/uploads/2.jpg'},
            {'upload_id': 3, 'kind': 'photo', 'mime': 'image/jpeg', 'chat_list_thumbnail_url': '/uploads/3.jpg'},
          ],
        },
      });

      expect(message, isNotNull);
      final image = message!.content! as ImageContent;
      expect(message.messageContentType, MessageContentType.image);
      expect(image.mediaItems, hasLength(3));
      expect(image.mediaItems![1]['kind'], 'video');
      expect(image.mediaItems![2]['upload_id'], 3);
    });

    test('maps optional edited, reply and announcement fields when present', () {
      final message = map({
        'last_message_id': 47,
        'last_message_sender_user_id': 18,
        'last_message_body': 'Announcement',
        'last_message_time': '2026-12-16T10:03:00Z',
        'reply_to_id': 8,
        'edited_at': '2026-12-16T10:02:00Z',
        'is_announcement': 1,
        'last_message_preview': {'kind': 'text'},
      });

      expect(message, isNotNull);
      expect(message!.parentMessage, '8');
      expect(message.isEdited, isTrue);
      expect(message.isAnnouncement, isTrue);
      expect(message.messageType, MessageType.announcement);
    });

    test('keeps DM read receipts scoped to its peer only', () {
      final dm = map({
        'last_message_id': 48,
        'last_message_sender_user_id': 7,
        'last_message_body': 'Sent',
        'type': 'private',
        'other_user_id': 9,
        'other_last_read_id': 48,
        'last_message_time': '2026-12-16T10:04:00Z',
      });
      final group = map({
        'last_message_id': 49,
        'last_message_sender_user_id': 7,
        'last_message_body': 'Group sent',
        'type': 'group',
        'other_user_id': 9,
        'other_last_read_id': 49,
        'last_message_time': '2026-12-16T10:05:00Z',
      });

      expect(dm!.userStates['9'], MessageState.read);
      expect(group!.userStates, isEmpty);
    });

    test('does not expose legacy GIF and sticker tokens in the row text', () {
      final gif = map({
        'last_message_id': 50,
        'last_message_body': ':gif:stickers/legacy.gif',
        'last_message_time': '2026-12-16T10:06:00Z',
        'last_message_preview': {
          'kind': 'gif',
          'forward_content': ':gif:stickers/legacy.gif',
        },
      });
      final sticker = map({
        'last_message_id': 51,
        'last_message_body': ':sticker:pack/legacy.webp',
        'last_message_time': '2026-12-16T10:07:00Z',
        'last_message_preview': {
          'kind': 'sticker',
          'forward_content': ':sticker:pack/legacy.webp',
        },
      });

      expect(gif!.content!.getContent(), 'GIF');
      expect(sticker!.content!.getContent(), 'Sticker');
    });

    test('retains the GIF upload identity for durable chat-list caching', () {
      final message = map({
        'last_message_id': 53,
        'last_message_sender_user_id': 9,
        'last_message_body': ':gif:assets/reaction.gif',
        'last_message_time': '2026-12-16T10:09:00Z',
        'last_message_preview': {
          'kind': 'gif',
          'chat_list_thumbnail_url': '/uploads/gif-poster.jpg',
          'attachments': [
            {
              'upload_id': 93,
              'kind': 'gif',
              'mime': 'image/gif',
              'chat_list_thumbnail_url': '/uploads/gif-poster.jpg',
            },
          ],
        },
      });

      final gif = message!.content! as GIFContent;
      expect(gif.uploadId, 93);
      expect(gif.thumbnailUrl, 'https://zenora.test//uploads/gif-poster.jpg');
    });

    test('maps forwarded origin display name into a dedicated field', () {
      final message = map({
        'last_message_id': 52,
        'last_message_sender_user_id': 7,
        'last_message_body': 'Forwarded text',
        'last_message_time': '2026-12-16T10:08:00Z',
        'last_message_preview': {
          'kind': 'text',
          'is_forwarded': true,
          'forwarded_from_message_id': 15,
          'forward_origin': {'type': 'user', 'name': 'Original author'},
          'forward_content': 'Forwarded text',
        },
      });
      expect(message, isNotNull);
      expect(message!.isForward, isTrue);
      expect(message.forwardedFromName, 'Original author');
    });

    test('maps video-note kind and keeps its compact list thumbnail', () {
      final message = map({
        'last_message_id': 53,
        'last_message_sender_user_id': 7,
        'last_message_time': '2026-12-16T10:09:00Z',
        'last_message_media_kind': 'video_note',
        'last_message_preview': {
          'kind': 'video_note',
          'chat_list_thumbnail_url': '/uploads/video-note-list.jpg',
          'attachments': [
            {
              'upload_id': 92,
              'kind': 'video_note',
              'mime': 'video/mp4',
              'chat_list_thumbnail_url': '/uploads/video-note-list.jpg',
            },
          ],
        },
      });
      expect(message, isNotNull);
      final video = message!.content! as VideoContent;
      expect(video.isVideoNote, isTrue);
      expect(video.thumbnailUrl, 'https://zenora.test//uploads/video-note-list.jpg');
    });

    test('keeps voice distinct from music and maps the total album count', () {
      final voice = map({
        'last_message_id': 54,
        'last_message_sender_user_id': 7,
        'last_message_media_kind': 'voice',
        'last_message_time': '2026-12-16T10:10:00Z',
        'last_message_preview': {'kind': 'voice'},
      });
      final album = map({
        'last_message_id': 55,
        'last_message_sender_user_id': 7,
        'last_message_time': '2026-12-16T10:11:00Z',
        'last_message_preview': {
          'kind': 'album',
          'attachment_count': 5,
          'attachments': [
            {'kind': 'photo', 'chat_list_thumbnail_url': '/uploads/1.jpg'},
            {'kind': 'video', 'chat_list_thumbnail_url': '/uploads/2.jpg'},
            {'kind': 'photo', 'chat_list_thumbnail_url': '/uploads/3.jpg'},
          ],
        },
      });
      expect((voice!.content! as AudioContent).isMusic, isFalse);
      expect(album!.mediaAttachmentCount, 5);
      expect((album.content! as ImageContent).mediaItems, hasLength(3));
    });

    test('falls back to filename tags and attachment artwork for music', () {
      final message = map({
        'last_message_id': 56,
        'last_message_sender_user_id': 7,
        'last_message_body': '',
        'last_message_media_kind': 'music',
        'last_message_time': '2026-12-16T10:12:00Z',
        'last_message_preview': {
          'kind': 'music',
          'attachments': [
            {
              'upload_id': 93,
              'kind': 'music',
              'mime': 'audio/mpeg',
              'original_name': 'The Artist - The Track.mp3',
              'audio_title': '',
              'audio_artist': '',
              'artwork_url': '/uploads/music-cover.webp',
            },
          ],
        },
      });

      expect(message, isNotNull);
      final audio = message!.content! as AudioContent;
      expect(audio.isMusic, isTrue);
      expect(audio.title, 'The Track');
      expect(audio.artist, 'The Artist');
      expect(audio.artworkUrl, 'https://zenora.test//uploads/music-cover.webp');
      expect(audio.mediaUrl, audio.artworkUrl);
    });

    test('never guesses that a missing or zero sender is the current user', () {
      final missing = map({
        'last_message_id': 57,
        'last_message_body': 'Preview without sender',
        'last_message_time': '2026-12-17T10:13:00Z',
      });
      final zero = map({
        'last_message_id': 58,
        'last_message_sender_user_id': 0,
        'last_message_body': 'Preview with zero sender',
        'last_message_time': '2026-12-17T10:14:00Z',
        'other_user_id': 99,
      });

      expect(missing, isNotNull);
      expect(missing!.senderId, '0');
      expect(missing.isPreviewOnly, isTrue);
      expect(missing.userStates, isEmpty);
      expect(zero, isNotNull);
      expect(zero!.senderId, '0');
      expect(zero.userStates, isEmpty);
    });

    test('hydrates linked-channel mirror identity without guessing self', () {
      final message = map({
        'type': 'group',
        'last_message_id': 59,
        'last_message_sender_user_id': 0,
        'last_message_sender_type': 'channel',
        'last_message_sender_room_id': 88,
        'last_message_sender_display_name': 'Zenora updates',
        'last_message_sender_avatar_url':
            'https://zenora.test/api/avatar_thumbnail.php?file=channel.jpg',
        'last_message_is_channel_group_mirror': 1,
        'last_message_channel_source_room': {
          'id': 88,
          'type': 'channel',
          'name': 'Zenora updates',
          'avatar_path': 'channel.jpg',
        },
        'last_message_body': 'A channel post',
        'last_message_time': '2026-12-17T10:15:00Z',
      });

      expect(message, isNotNull);
      expect(message!.senderId, '0');
      expect(message.isChannelGroupMirror, isTrue);
      expect(message.isPreviewOnly, isTrue);
      expect(message.searchSenderType, 'channel');
      expect(message.searchSenderRoomId, '88');
      expect(message.searchSenderDisplayName, 'Zenora updates');
      expect(message.searchSenderAvatarUrl,
          'https://zenora.test/api/avatar_thumbnail.php?file=channel.jpg');
      expect(message.userStates, isEmpty);
    });

    test('structurally identical preview snapshots compare equal', () {
      final first = map({
        'last_message_id': 60,
        'last_message_sender_user_id': 7,
        'last_message_body': 'Stable snapshot',
        'last_message_time': '2026-12-17T10:16:00Z',
      });
      final second = map({
        'last_message_id': 60,
        'last_message_sender_user_id': 7,
        'last_message_body': 'Stable snapshot',
        'last_message_time': '2026-12-17T10:16:00Z',
      });

      expect(first, isNotNull);
      expect(first, second);
      expect(first!.copyWith(), first);
    });


    test('does not use a message-sized preview as a chat-list thumbnail fallback', () {
      final message = map({
        'last_message_id': 61,
        'last_message_sender_user_id': 7,
        'last_message_media_kind': 'photo',
        'last_message_time': '2026-12-17T10:17:00Z',
        'last_message_preview': {
          'kind': 'photo',
          'preview_url': '/uploads/photo-200px.jpg',
          'message_thumbnail_url': '/uploads/legacy-message-thumb.jpg',
        },
      });

      expect(message, isNotNull);
      final image = message!.content! as ImageContent;
      expect(image.thumbnailUrl, isNull);
      expect(image.mediaUrl, isNull);
    });

    test('album chat-list thumbnails use only dedicated 30px derivative URLs', () {
      final message = map({
        'last_message_id': 62,
        'last_message_sender_user_id': 7,
        'last_message_time': '2026-12-17T10:18:00Z',
        'last_message_preview': {
          'kind': 'album',
          'attachment_count': 2,
          'attachments': [
            {
              'upload_id': 101,
              'kind': 'photo',
              'mime': 'image/jpeg',
              'preview_url': '/uploads/photo-preview-200px.jpg',
            },
            {
              'upload_id': 102,
              'kind': 'video',
              'mime': 'video/mp4',
              'chat_list_thumbnail_url': '/uploads/video-list-30px.jpg',
              'preview_url': '/uploads/video-preview-200px.jpg',
            },
          ],
        },
      });

      expect(message, isNotNull);
      final image = message!.content! as ImageContent;
      expect(image.mediaItems, hasLength(2));
      expect(image.mediaItems![0]['thumbnail_url'], '');
      expect(image.mediaItems![0]['chat_list_thumbnail_url'], '');
      expect(image.mediaItems![1]['thumbnail_url'],
          'https://zenora.test//uploads/video-list-30px.jpg');
    });

    test('returns null for rooms without a last message', () {
      expect(map({'last_message_id': 0}), isNull);
    });
  });
}
