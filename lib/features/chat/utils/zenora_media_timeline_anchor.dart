/// Finds a media item by its immutable message/upload identity.
///
/// Upload IDs alone are not sufficient: the same opening message can contain
/// multiple attachments, and timeline responses may include media from many
/// messages. A missing/invalid identity must never resolve to an arbitrary row.
int findZenoraMediaTimelineAnchorIndex({
  required List<Map<String, dynamic>> items,
  required int messageId,
  required int uploadId,
}) {
  if (messageId <= 0 || uploadId <= 0) return -1;

  for (var index = 0; index < items.length; index++) {
    final item = items[index];
    final itemMessageId = int.tryParse(
          (item['message_id'] ?? item['messageId'] ?? '').toString(),
        ) ??
        0;
    final itemUploadId = int.tryParse(
          (item['upload_id'] ?? item['uploadId'] ?? '').toString(),
        ) ??
        0;

    if (itemMessageId == messageId && itemUploadId == uploadId) {
      return index;
    }
  }

  return -1;
}
