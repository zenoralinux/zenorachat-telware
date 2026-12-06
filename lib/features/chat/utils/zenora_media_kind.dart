/// Strictly normalize Zenora's server-provided media kind.
/// An explicit API kind always wins. video/webm alone never defines GIF/sticker.
String normalizeZenoraMediaKind(Map<String, dynamic> row) {
  const knownKinds = <String>{
    'text', 'photo', 'image', 'album', 'video', 'video_note', 'gif', 'sticker',
    'voice', 'music', 'audio', 'document', 'file',
  };
  final explicit = (row['media_kind'] ?? '').toString().trim().toLowerCase();
  final attachments = row['media_items'];
  // Album identity comes from the ordered attachment contract, not MIME.
  if (explicit == 'album' || (attachments is List && attachments.length > 1)) {
    return 'album';
  }
  if (knownKinds.contains(explicit)) return explicit;

  final uploadKind =
      (row['upload_media_kind'] ?? '').toString().trim().toLowerCase();
  if (knownKinds.contains(uploadKind)) return uploadKind;

  final body = (row['body'] ?? '').toString().trimLeft();
  if (body.startsWith(':sticker:')) return 'sticker';
  if (body.startsWith(':gif:')) return 'gif';

  final storedName = (row['stored_name'] ?? '').toString().toLowerCase();
  final thumbnailName =
      (row['thumbnail_stored_name'] ?? '').toString().toLowerCase();
  final originalName =
      (row['original_name'] ?? '').toString().toLowerCase();
  if (storedName.startsWith('stickers/')) return 'sticker';
  if (thumbnailName.startsWith('thumbnails/video_note_') ||
      originalName.startsWith('video-note-')) {
    return 'video_note';
  }

  final mime =
      (row['mime'] ?? '').toString().split(';').first.trim().toLowerCase();
  if (mime == 'image/gif') return 'gif';
  if (mime.startsWith('image/')) return 'photo';
  if (mime.startsWith('video/')) return 'video';
  if (mime.startsWith('audio/')) return 'audio';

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
