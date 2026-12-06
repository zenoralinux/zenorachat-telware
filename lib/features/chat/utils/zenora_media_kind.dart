/// Normalize the media kind returned by ZenoraChat.
///
/// Semantic voice/music values are authoritative. Generic legacy labels such as
/// "document", "file" and "audio" are reconciled with MIME and filename
/// evidence so older audio uploads are not rendered as ordinary documents.
/// An audio file is treated as music unless the API explicitly marks it as
/// voice or its legacy filename clearly identifies a voice recording.
String normalizeZenoraMediaKind(Map<String, dynamic> row) {
  const knownKinds = <String>{
    'text', 'photo', 'image', 'album', 'video', 'video_note', 'gif', 'sticker',
    'voice', 'music', 'audio', 'document', 'file',
  };

  final explicit = (row['media_kind'] ?? '').toString().trim().toLowerCase();
  final uploadKind =
      (row['upload_media_kind'] ?? '').toString().trim().toLowerCase();
  final attachments = row['media_items'];

  // Album identity comes from the ordered attachment contract, not MIME.
  if (explicit == 'album' || (attachments is List && attachments.length > 1)) {
    return 'album';
  }

  // Explicit semantic audio kinds always win over generic labels.
  if (explicit == 'voice' || explicit == 'music') return explicit;
  if (uploadKind == 'voice' || uploadKind == 'music') return uploadKind;

  // Preserve other explicit semantic kinds before using MIME inference.
  const semanticKinds = <String>{
    'photo', 'image', 'video', 'video_note', 'gif', 'sticker', 'text',
  };
  if (semanticKinds.contains(explicit)) return explicit;
  if (semanticKinds.contains(uploadKind)) return uploadKind;

  final body = (row['body'] ?? '').toString().trimLeft();
  if (body.startsWith(':sticker:')) return 'sticker';
  if (body.startsWith(':gif:')) return 'gif';

  final storedName = (row['stored_name'] ?? '').toString().trim().toLowerCase();
  final originalName =
      (row['original_name'] ?? '').toString().trim().toLowerCase();
  final thumbnailName =
      (row['thumbnail_stored_name'] ?? '').toString().trim().toLowerCase();

  if (storedName.startsWith('stickers/')) return 'sticker';
  if (thumbnailName.startsWith('thumbnails/video_note_') ||
      originalName.startsWith('video-note-')) {
    return 'video_note';
  }

  // Older voice messages can have generic document/audio labels. Recognize
  // their naming convention before promoting audio MIME/extensions to music.
  final voiceName = originalName.startsWith('voice') ||
      RegExp(r'(^|/)voice([/_ .-]|$)').hasMatch(storedName);
  if (voiceName) return 'voice';

  final mime =
      (row['mime'] ?? '').toString().split(';').first.trim().toLowerCase();
  if (mime == 'image/gif') return 'gif';
  if (mime.startsWith('image/')) return 'photo';
  if (mime.startsWith('video/')) return 'video';

  final audioExtension = RegExp(
    r'\.(mp3|mp2|mp1|mpga|flac|m4a|m4b|mp4a|aac|wav|wave|ogg|oga|opus|aiff|aif|wma|ape|amr|3ga)$',
  );
  final hasAudioExtension =
      audioExtension.hasMatch(originalName) || audioExtension.hasMatch(storedName);
  final hasAudioMime = mime.startsWith('audio/') ||
      mime == 'application/ogg' ||
      mime == 'application/x-ogg';

  if (hasAudioMime || hasAudioExtension || explicit == 'audio' || uploadKind == 'audio') {
    return 'music';
  }

  // A generic document/file label is only trusted after audio inference.
  if (knownKinds.contains(explicit) && (explicit == 'document' || explicit == 'file')) {
    return 'document';
  }
  if (knownKinds.contains(uploadKind) &&
      (uploadKind == 'document' || uploadKind == 'file')) {
    return 'document';
  }

  final uploadId = int.tryParse((row['upload_id'] ?? '0').toString()) ?? 0;
  if (uploadId > 0 || storedName.isNotEmpty) return 'document';
  return 'text';
}

/// Normalize a single attachment in a mixed album. An attachment's kind must
/// never be inferred from its siblings or from the album's logical message kind.
String normalizeZenoraMediaItemKind(Map<String, dynamic> item) {
  const knownKinds = <String>{
    'photo', 'image', 'video', 'gif', 'sticker', 'document', 'file',
  };
  final explicit = (item['media_kind'] ?? item['mediaKind'] ?? '')
      .toString().trim().toLowerCase();
  if (knownKinds.contains(explicit)) return explicit;
  final mime = (item['mime'] ?? item['mime_type'] ?? '')
      .toString().split(';').first.trim().toLowerCase();
  if (mime == 'image/gif') return 'gif';
  if (mime.startsWith('image/')) return 'photo';
  if (mime.startsWith('video/')) return 'video';
  return 'document';
}
