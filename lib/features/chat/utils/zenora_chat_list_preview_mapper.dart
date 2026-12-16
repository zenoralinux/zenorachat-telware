import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_kind.dart';

/// Converts the batch-hydrated rooms.php preview contract into Telware's
/// existing MessageModel without making per-chat requests or changing widgets.
class ZenoraChatListPreviewMapper {
  static MessageModel? mapLastMessage(
    Map<String, dynamic> row, {
    required String currentUserId,
    required String Function(dynamic) resolvePublicUrl,
    required String Function(dynamic) mediaDownloadUrlFromPublicUrl,
  }) {
    final messageId = _int(row['last_message_id']);
    if (messageId <= 0) return null;

    final preview = _map(row['last_message_preview']);
    final attachments = _list(preview['attachments'])
        .map(_map)
        .where((item) => item.isNotEmpty)
        .toList(growable: false);
    final firstAttachment =
        attachments.isEmpty ? <String, dynamic>{} : attachments.first;
    final audio = _map(preview['audio']);
    final attachmentAudio = _map(firstAttachment['audio']);
    final originalAudioFileName = _first(<dynamic>[
      firstAttachment['original_name'],
      preview['original_name'],
      row['last_message_original_name'],
    ]);
    final filenameAudio = _audioFilenameMetadata(originalAudioFileName);
    final forwardOrigin = _map(preview['forward_origin'] ?? row['forward_origin']);
    final album = _map(preview['album']);
    final body = (row['last_message_body'] ?? '').toString();
    final forwardedMessageId = _int(
      preview['forwarded_from_message_id'] ??
          row['forwarded_from_message_id'],
    );
    final isForward = _bool(preview['is_forwarded']) ||
        _bool(row['is_forwarded']) ||
        forwardedMessageId > 0;
    final forwardedFromName = _first(<dynamic>[
      forwardOrigin['name'],
      preview['forwarded_from_display_name'],
      row['forwarded_from_display_name'],
      forwardOrigin['username'],
      preview['forwarded_from_username'],
    ]);
    final mediaAttachmentCount = _int(
      preview['attachment_count'] ?? album['attachment_count'],
    );

    final rawKind = _first(<dynamic>[
      preview['kind'],
      row['last_message_media_kind'],
    ]).toLowerCase();
    final kind = normalizeZenoraMediaKind(<String, dynamic>{
      'media_kind': rawKind,
      'upload_media_kind': firstAttachment['kind'],
      'body': body,
      'mime': preview['mime'] ?? firstAttachment['mime'],
      'original_name': firstAttachment['original_name'],
      'upload_id': firstAttachment['upload_id'],
    });

    final previewCaption = _first(<dynamic>[
      preview['forward_content'],
      preview['caption'],
    ]);
    final displayBody = _cleanLegacyMediaBody(
      previewCaption.isNotEmpty ? previewCaption : body,
      kind,
    );

    final contentType = switch (kind) {
      'photo' || 'image' || 'album' => 'image',
      'gif' => 'GIF',
      'sticker' => 'sticker',
      'voice' || 'music' || 'audio' => 'audio',
      'video' || 'video_note' => 'video',
      'document' || 'file' => 'file',
      _ => 'text',
    };

    final rawThumbnailUrl = _first(<dynamic>[
      preview['chat_list_thumbnail_url'],
      preview['chat_thumbnail_url'],
      firstAttachment['chat_list_thumbnail_url'],
      firstAttachment['chat_thumbnail_url'],
      preview['thumbnail_url'],
      firstAttachment['thumbnail_url'],
      preview['preview_url'],
      firstAttachment['preview_url'],
      preview['message_thumbnail_url'],
      firstAttachment['message_thumbnail_url'],
    ]);
    final mediaUrl = _resolve(resolvePublicUrl, rawThumbnailUrl);
    final rawAudioTitle = _first(<dynamic>[
      audio['title'],
      audio['audio_title'],
      preview['audio_title'],
      attachmentAudio['title'],
      attachmentAudio['audio_title'],
      firstAttachment['audio_title'],
    ]);
    final rawAudioArtist = _first(<dynamic>[
      audio['artist'],
      audio['audio_artist'],
      preview['audio_artist'],
      attachmentAudio['artist'],
      attachmentAudio['audio_artist'],
      firstAttachment['audio_artist'],
    ]);
    final audioTitle = rawAudioTitle.isNotEmpty
        ? rawAudioTitle
        : kind == 'music'
            ? filenameAudio['title']!
            : '';
    final audioArtist = rawAudioArtist.isNotEmpty
        ? rawAudioArtist
        : kind == 'music'
            ? filenameAudio['artist']!
            : '';
    final audioAlbum = _first(<dynamic>[
      audio['album'],
      audio['audio_album'],
      preview['audio_album'],
      attachmentAudio['album'],
      attachmentAudio['audio_album'],
      firstAttachment['audio_album'],
    ]);
    final rawArtworkUrl = _first(<dynamic>[
      audio['artwork_url'],
      audio['artworkUrl'],
      preview['artwork_url'],
      preview['album_artwork_url'],
      attachmentAudio['artwork_url'],
      attachmentAudio['artworkUrl'],
      firstAttachment['artwork_url'],
      firstAttachment['album_artwork_url'],
      rawThumbnailUrl,
    ]);
    final artworkUrl = _resolve(resolvePublicUrl, rawArtworkUrl);

    // Chat-list preview payloads intentionally omit private stored_name values.
    // Only convert a real, server-returned public URL into a protected download
    // URL; never guess a storage path from an absent root-level field.
    final rawDownloadUrl = _first(<dynamic>[
      preview['download_url'],
      preview['media_url'],
      firstAttachment['download_url'],
      firstAttachment['media_url'],
      firstAttachment['url'],
    ]);
    final downloadUrl = rawDownloadUrl.isEmpty
        ? ''
        : mediaDownloadUrlFromPublicUrl(rawDownloadUrl);

    final defaultBody = switch (contentType) {
      'image' => 'Photo',
      'GIF' => 'GIF',
      'sticker' => 'Sticker',
      'audio' => kind == 'music' ? 'Music' : 'Voice message',
      'video' => kind == 'video_note' ? 'Video message' : 'Video',
      'file' => 'File',
      _ => '',
    };
    final contentLabel = displayBody.isNotEmpty ? displayBody : defaultBody;
    final duration = _durationSeconds(
      preview['duration'] ??
          firstAttachment['duration'] ??
          row['last_message_media_duration'],
    );
    final mime = _first(<dynamic>[preview['mime'], firstAttachment['mime']]);
    final uploadId = _int(firstAttachment['upload_id']);
    final sizeBytes = _int(firstAttachment['size_bytes']);
    final width = _int(preview['width'] ?? firstAttachment['width']);
    final height = _int(preview['height'] ?? firstAttachment['height']);

    final MessageContent content = switch (contentType) {
      'image' => ImageContent(
          mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
          thumbnailUrl: mediaUrl.isEmpty ? null : mediaUrl,
          downloadUrl: downloadUrl.isEmpty ? null : downloadUrl,
          fileName: contentLabel,
          caption: displayBody,
          uploadId: uploadId > 0 ? uploadId : null,
          mime: mime.isEmpty ? null : mime,
          sizeBytes: sizeBytes > 0 ? sizeBytes : null,
          imageWidth: width > 0 ? width : null,
          imageHeight: height > 0 ? height : null,
          mediaItems: attachments.isEmpty
              ? null
              : attachments.map((item) => _mapAlbumItem(
                    item,
                    resolvePublicUrl: resolvePublicUrl,
                  )).toList(growable: false),
        ),
      'GIF' => GIFContent(
          mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
          fileName: contentLabel,
        ),
      'sticker' => StickerContent(
          mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
          fileName: contentLabel,
        ),
      'audio' => AudioContent(
          // Music artwork is the list thumbnail. Keep the actual audio URL
          // reserved for playback/download and never render it as an image.
          mediaUrl: artworkUrl.isNotEmpty
              ? artworkUrl
              : (mediaUrl.isNotEmpty ? mediaUrl : null),
          downloadUrl: downloadUrl.isEmpty ? null : downloadUrl,
          fileName: contentLabel,
          duration: duration > 0 ? duration : null,
          isMusic: kind == 'music' || kind == 'audio',
          title: audioTitle.isEmpty ? null : audioTitle,
          artist: audioArtist.isEmpty ? null : audioArtist,
          album: audioAlbum.isEmpty ? null : audioAlbum,
          artworkUrl: artworkUrl.isEmpty ? null : artworkUrl,
          mime: mime.isEmpty ? null : mime,
          sizeBytes: sizeBytes > 0 ? sizeBytes : null,
          uploadId: uploadId > 0 ? uploadId : null,
        ),
      'video' => VideoContent(
          mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
          thumbnailUrl: mediaUrl.isEmpty ? null : mediaUrl,
          downloadUrl: downloadUrl.isEmpty ? null : downloadUrl,
          fileName: contentLabel,
          caption: displayBody,
          duration: duration > 0 ? duration : null,
          isVideoNote: kind == 'video_note',
          uploadId: uploadId > 0 ? uploadId : null,
          mime: mime.isEmpty ? null : mime,
          sizeBytes: sizeBytes > 0 ? sizeBytes : null,
          videoWidth: width > 0 ? width : null,
          videoHeight: height > 0 ? height : null,
        ),
      'file' => DocumentContent(
          mediaUrl: mediaUrl.isEmpty ? null : mediaUrl,
          fileName: contentLabel.isEmpty
              ? _first(<dynamic>[
                  firstAttachment['original_name'],
                  preview['original_name'],
                ])
              : contentLabel,
        ),
      _ => TextContent(displayBody),
    };

    final senderValue = _first(<dynamic>[
      row['last_message_sender_user_id'],
      row['last_message_sender_id'],
    ]);
    final senderId = senderValue.isEmpty || senderValue == '0'
        ? currentUserId
        : senderValue;
    final peerId = _first(<dynamic>[row['other_user_id']]);
    final roomType = _first(<dynamic>[
      row['type'],
      row['room_type'],
      row['chat_type'],
    ]).toLowerCase();
    final isPrivateRoom = roomType.isEmpty ||
        roomType == 'private' ||
        roomType == 'dm' ||
        roomType == 'direct';
    final otherLastReadId = _int(row['other_last_read_id']);
    final userStates = <String, MessageState>{};
    // Only private chats have one peer read cursor. Group/channel rows must
    // rely on their aggregate read counters instead of a fabricated peer tick.
    if (isPrivateRoom &&
        peerId.isNotEmpty &&
        peerId != '0' &&
        senderId == currentUserId) {
      userStates[peerId] = otherLastReadId >= messageId
          ? MessageState.read
          : MessageState.sent;
    }

    final parentMessageId = _first(<dynamic>[
      row['reply_to_id'],
      row['parent_message_id'],
      preview['reply_to_id'],
      preview['parent_message_id'],
    ]);
    final editedAt = _first(<dynamic>[row['edited_at'], preview['edited_at']]);
    final isEdited = _bool(row['is_edited']) ||
        _bool(preview['is_edited']) ||
        editedAt.isNotEmpty ||
        _int(row['edit_version'] ?? preview['edit_version']) > 1;
    final isAnnouncement = _bool(row['is_announcement']) ||
        _bool(preview['is_announcement']) ||
        _first(<dynamic>[row['message_type'], preview['message_type']])
                .toLowerCase() ==
            'announcement';
    final messageType = isForward
        ? MessageType.forward
        : isAnnouncement
            ? MessageType.announcement
            : MessageType.normal;

    return MessageModel(
      id: messageId.toString(),
      senderId: senderId,
      messageType: messageType,
      messageContentType: MessageContentType.getType(contentType),
      content: content,
      timestamp: _date(row['last_message_time']) ?? DateTime.now(),
      userStates: userStates,
      isPinned: _bool(row['last_message_is_pinned']),
      parentMessage:
          parentMessageId.isEmpty || parentMessageId == '0'
              ? null
              : parentMessageId,
      isForward: isForward,
      forwardedFromName: forwardedFromName.isEmpty ? null : forwardedFromName,
      mediaAttachmentCount: mediaAttachmentCount,
      isAnnouncement: isAnnouncement,
      isEdited: isEdited,
      readByCount: _int(row['last_message_read_by_count']),
      isReadBySomeone: _bool(row['last_message_is_read_by_someone']),
      viewCount: _int(row['last_message_view_count'] ?? row['view_count']),
    );
  }

  static Map<String, dynamic> _map(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  static List<dynamic> _list(dynamic value) =>
      value is List ? value : const <dynamic>[];

  static String _first(Iterable<dynamic> values) {
    for (final value in values) {
      final text = (value ?? '').toString().trim();
      if (text.isNotEmpty && text.toLowerCase() != 'null') return text;
    }
    return '';
  }

  /// Mirrors the Web metadata fallback: filename-only metadata is used
  /// only when the server could not provide embedded audio tags.
  static Map<String, String> _audioFilenameMetadata(String rawName) {
    var name = rawName.trim();
    if (name.isEmpty) return const <String, String>{'title': 'Music', 'artist': ''};
    name = name.replaceAll('\\\\', '/').split('/').last;
    name = name.replaceFirst(RegExp(r'[?#].*    final value = _first(<dynamic>[first, second]);
    return value.isEmpty ? null : value;
  }

  static int _int(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse((value ?? '').toString().trim()) ?? 0;
  }

  static int _durationSeconds(dynamic value) {
    if (value is num) return value.floor();
    return double.tryParse((value ?? '').toString().trim())?.floor() ?? 0;
  }

  static bool _bool(dynamic value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    final normalized = (value ?? '').toString().trim().toLowerCase();
    return normalized == '1' ||
        normalized == 'true' ||
        normalized == 'yes';
  }

  static DateTime? _date(dynamic value) {
    if (value == null || value.toString().trim().isEmpty) return null;
    if (value is num) {
      return DateTime.fromMillisecondsSinceEpoch(value.toInt() * 1000);
    }
    return DateTime.tryParse(value.toString());
  }

  static String _resolve(
    String Function(dynamic) resolver,
    dynamic value,
  ) {
    final raw = (value ?? '').toString().trim();
    if (raw.isEmpty) return '';
    return resolver(raw);
  }

  static String _cleanLegacyMediaBody(String body, String kind) {
    final value = body.trim();
    if (kind == 'gif' || kind == 'sticker') {
      final marker = kind == 'gif' ? ':gif:' : ':sticker:';
      if (value.startsWith(marker)) return '';
    }
    return value;
  }

  static Map<String, dynamic> _mapAlbumItem(
    Map<String, dynamic> item, {
    required String Function(dynamic) resolvePublicUrl,
  }) {
    final rawThumbnail = _first(<dynamic>[
      item['chat_list_thumbnail_url'],
      item['chat_thumbnail_url'],
      item['thumbnail_url'],
      item['preview_url'],
      item['message_thumbnail_url'],
    ]);
    final rawPreview = _first(<dynamic>[
      item['preview_url'],
      item['message_thumbnail_url'],
    ]);
    final kind = normalizeZenoraMediaItemKind(<String, dynamic>{
      'media_kind': item['kind'] ?? item['media_kind'],
      'mime': item['mime'],
    });
    final audio = _map(item['audio']);
    return <String, dynamic>{
      'upload_id': _int(item['upload_id']),
      'kind': kind,
      'mime': _first(<dynamic>[item['mime']]),
      'size_bytes': _int(item['size_bytes']),
      'duration': _durationSeconds(item['duration']),
      'width': _int(item['width']),
      'height': _int(item['height']),
      'thumbnail_url': _resolve(resolvePublicUrl, rawThumbnail),
      'chat_list_thumbnail_url': _resolve(resolvePublicUrl, rawThumbnail),
      'preview_url': _resolve(resolvePublicUrl, rawPreview),
      'original_name': _first(<dynamic>[item['original_name']]),
      'audio': <String, dynamic>{
        'title': _first(<dynamic>[audio['title']]),
        'artist': _first(<dynamic>[audio['artist']]),
        'album': _first(<dynamic>[audio['album']]),
        'artwork_url': _resolve(resolvePublicUrl, audio['artwork_url']),
      },
    };
  }
}
), '');
    final extension = name.lastIndexOf('.');
    if (extension > 0) name = name.substring(0, extension);
    name = name
        .replaceAll(RegExp(r'[_\\.]'), ' ')
        .replaceAll(RegExp(r'\\s+'), ' ')
        .trim();
    name = name.replaceAll(RegExp(r'^[–—\\s]+|[–—\\s]+    final value = _first(<dynamic>[first, second]);
    return value.isEmpty ? null : value;
  }

  static int _int(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse((value ?? '').toString().trim()) ?? 0;
  }

  static int _durationSeconds(dynamic value) {
    if (value is num) return value.floor();
    return double.tryParse((value ?? '').toString().trim())?.floor() ?? 0;
  }

  static bool _bool(dynamic value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    final normalized = (value ?? '').toString().trim().toLowerCase();
    return normalized == '1' ||
        normalized == 'true' ||
        normalized == 'yes';
  }

  static DateTime? _date(dynamic value) {
    if (value == null || value.toString().trim().isEmpty) return null;
    if (value is num) {
      return DateTime.fromMillisecondsSinceEpoch(value.toInt() * 1000);
    }
    return DateTime.tryParse(value.toString());
  }

  static String _resolve(
    String Function(dynamic) resolver,
    dynamic value,
  ) {
    final raw = (value ?? '').toString().trim();
    if (raw.isEmpty) return '';
    return resolver(raw);
  }

  static String _cleanLegacyMediaBody(String body, String kind) {
    final value = body.trim();
    if (kind == 'gif' || kind == 'sticker') {
      final marker = kind == 'gif' ? ':gif:' : ':sticker:';
      if (value.startsWith(marker)) return '';
    }
    return value;
  }

  static Map<String, dynamic> _mapAlbumItem(
    Map<String, dynamic> item, {
    required String Function(dynamic) resolvePublicUrl,
  }) {
    final rawThumbnail = _first(<dynamic>[
      item['chat_list_thumbnail_url'],
      item['chat_thumbnail_url'],
      item['thumbnail_url'],
      item['preview_url'],
      item['message_thumbnail_url'],
    ]);
    final rawPreview = _first(<dynamic>[
      item['preview_url'],
      item['message_thumbnail_url'],
    ]);
    final kind = normalizeZenoraMediaItemKind(<String, dynamic>{
      'media_kind': item['kind'] ?? item['media_kind'],
      'mime': item['mime'],
    });
    final audio = _map(item['audio']);
    return <String, dynamic>{
      'upload_id': _int(item['upload_id']),
      'kind': kind,
      'mime': _first(<dynamic>[item['mime']]),
      'size_bytes': _int(item['size_bytes']),
      'duration': _durationSeconds(item['duration']),
      'width': _int(item['width']),
      'height': _int(item['height']),
      'thumbnail_url': _resolve(resolvePublicUrl, rawThumbnail),
      'chat_list_thumbnail_url': _resolve(resolvePublicUrl, rawThumbnail),
      'preview_url': _resolve(resolvePublicUrl, rawPreview),
      'original_name': _first(<dynamic>[item['original_name']]),
      'audio': <String, dynamic>{
        'title': _first(<dynamic>[audio['title']]),
        'artist': _first(<dynamic>[audio['artist']]),
        'album': _first(<dynamic>[audio['album']]),
        'artwork_url': _resolve(resolvePublicUrl, audio['artwork_url']),
      },
    };
  }
}
), '');
    var artist = '';
    var title = name;
    final separator = name.indexOf(' - ');
    if (separator > 0 && separator < name.length - 3) {
      artist = name.substring(0, separator).trim();
      title = name.substring(separator + 3).trim();
    }
    return <String, String>{
      'title': title.isEmpty ? 'Music' : title,
      'artist': artist,
    };
  }

  static String? _nullableFirst(dynamic first, dynamic second) {
    final value = _first(<dynamic>[first, second]);
    return value.isEmpty ? null : value;
  }

  static int _int(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse((value ?? '').toString().trim()) ?? 0;
  }

  static int _durationSeconds(dynamic value) {
    if (value is num) return value.floor();
    return double.tryParse((value ?? '').toString().trim())?.floor() ?? 0;
  }

  static bool _bool(dynamic value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    final normalized = (value ?? '').toString().trim().toLowerCase();
    return normalized == '1' ||
        normalized == 'true' ||
        normalized == 'yes';
  }

  static DateTime? _date(dynamic value) {
    if (value == null || value.toString().trim().isEmpty) return null;
    if (value is num) {
      return DateTime.fromMillisecondsSinceEpoch(value.toInt() * 1000);
    }
    return DateTime.tryParse(value.toString());
  }

  static String _resolve(
    String Function(dynamic) resolver,
    dynamic value,
  ) {
    final raw = (value ?? '').toString().trim();
    if (raw.isEmpty) return '';
    return resolver(raw);
  }

  static String _cleanLegacyMediaBody(String body, String kind) {
    final value = body.trim();
    if (kind == 'gif' || kind == 'sticker') {
      final marker = kind == 'gif' ? ':gif:' : ':sticker:';
      if (value.startsWith(marker)) return '';
    }
    return value;
  }

  static Map<String, dynamic> _mapAlbumItem(
    Map<String, dynamic> item, {
    required String Function(dynamic) resolvePublicUrl,
  }) {
    final rawThumbnail = _first(<dynamic>[
      item['chat_list_thumbnail_url'],
      item['chat_thumbnail_url'],
      item['thumbnail_url'],
      item['preview_url'],
      item['message_thumbnail_url'],
    ]);
    final rawPreview = _first(<dynamic>[
      item['preview_url'],
      item['message_thumbnail_url'],
    ]);
    final kind = normalizeZenoraMediaItemKind(<String, dynamic>{
      'media_kind': item['kind'] ?? item['media_kind'],
      'mime': item['mime'],
    });
    final audio = _map(item['audio']);
    return <String, dynamic>{
      'upload_id': _int(item['upload_id']),
      'kind': kind,
      'mime': _first(<dynamic>[item['mime']]),
      'size_bytes': _int(item['size_bytes']),
      'duration': _durationSeconds(item['duration']),
      'width': _int(item['width']),
      'height': _int(item['height']),
      'thumbnail_url': _resolve(resolvePublicUrl, rawThumbnail),
      'chat_list_thumbnail_url': _resolve(resolvePublicUrl, rawThumbnail),
      'preview_url': _resolve(resolvePublicUrl, rawPreview),
      'original_name': _first(<dynamic>[item['original_name']]),
      'audio': <String, dynamic>{
        'title': _first(<dynamic>[audio['title']]),
        'artist': _first(<dynamic>[audio['artist']]),
        'album': _first(<dynamic>[audio['album']]),
        'artwork_url': _resolve(resolvePublicUrl, audio['artwork_url']),
      },
    };
  }
}
