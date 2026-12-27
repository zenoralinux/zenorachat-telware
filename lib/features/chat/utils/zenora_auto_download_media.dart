import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_kind.dart';

typedef ZenoraProtectedMediaUrlResolver = String Function({
  dynamic downloadUrl,
  dynamic publicUrl,
  dynamic storedName,
});

class ZenoraAutoDownloadMediaDescriptor {
  const ZenoraAutoDownloadMediaDescriptor({
    required this.messageId,
    required this.url,
    required this.cacheKey,
    required this.fileName,
    required this.mediaType,
    required this.sizeBytes,
    this.existingPath,
    this.uploadId = 0,
    this.mediaItemIndex,
    this.updateMediaItemPath = false,
  });

  final String messageId;
  final String url;
  final String cacheKey;
  final String fileName;
  final String mediaType;
  final int sizeBytes;
  final String? existingPath;
  final int uploadId;
  final int? mediaItemIndex;
  final bool updateMediaItemPath;
}

String _safeCachePart(String value) =>
    value.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');

int _intValue(dynamic value) =>
    value is int ? value : int.tryParse((value ?? '').toString()) ?? 0;

/// Produces the same stable cache identities used by the message widgets,
/// while centralizing media URL normalization and message-type classification.
List<ZenoraAutoDownloadMediaDescriptor> buildZenoraAutoDownloadDescriptors({
  required MessageModel message,
  required String roomId,
  required String chatType,
  required ZenoraProtectedMediaUrlResolver resolveUrl,
}) {
  final messageId = (message.id ?? message.localId).trim();
  if (messageId.isEmpty || roomId.trim().isEmpty || chatType.trim().isEmpty) {
    return const <ZenoraAutoDownloadMediaDescriptor>[];
  }

  final content = message.content;
  final descriptors = <ZenoraAutoDownloadMediaDescriptor>[];

  void add({
    required String url,
    required String cacheKey,
    required String fileName,
    required String mediaType,
    required int sizeBytes,
    String? existingPath,
    int uploadId = 0,
    int? mediaItemIndex,
    bool updateMediaItemPath = false,
  }) {
    if (url.trim().isEmpty) return;
    descriptors.add(
      ZenoraAutoDownloadMediaDescriptor(
        messageId: messageId,
        url: url.trim(),
        cacheKey: cacheKey,
        fileName: fileName,
        mediaType: mediaType,
        sizeBytes: sizeBytes < 0 ? 0 : sizeBytes,
        existingPath: existingPath,
        uploadId: uploadId,
        mediaItemIndex: mediaItemIndex,
        updateMediaItemPath: updateMediaItemPath,
      ),
    );
  }

  if (message.messageContentType == MessageContentType.GIF &&
      content is GIFContent) {
    final url = resolveUrl(
      downloadUrl: content.downloadUrl,
      publicUrl: content.mediaUrl,
      storedName: content.storedName,
    );
    final uploadId = content.uploadId ?? 0;
    add(
      url: url,
      cacheKey: 'gif-' + _safeCachePart(roomId) + '-' + _safeCachePart(messageId) + '-' + uploadId.toString(),
      fileName: content.fileName ?? 'GIF',
      mediaType: 'gifs',
      sizeBytes: content.sizeBytes ?? 0,
      existingPath: content.filePath,
    );
    return descriptors;
  }

  if (message.messageContentType == MessageContentType.image &&
      content is ImageContent) {
    final items = content.mediaItems ?? const <Map<String, dynamic>>[];
    if (items.isNotEmpty) {
      for (var index = 0; index < items.length; index++) {
        final item = items[index];
        final uploadId = _intValue(
          item['uploadId'] ?? item['upload_id'] ?? 0,
        );
        final kind = normalizeZenoraMediaItemKind(item);
        final mediaType = switch (kind) {
          'video' => 'videos',
          'gif' => 'gifs',
          'document' || 'file' => 'files',
          _ => 'photos',
        };
        final fileName =
            (item['fileName'] ?? item['file_name'] ?? '').toString().trim();
        final url = resolveUrl(
          downloadUrl: item['downloadUrl'] ?? item['download_url'],
          publicUrl: item['fileUrl'] ??
              item['file_url'] ??
              item['mediaUrl'] ??
              item['url'],
          storedName: item['storedName'] ?? item['stored_name'],
        );
        final prefix = switch (mediaType) {
          'videos' => 'video_',
          'gifs' => 'gif_',
          'files' => 'file_',
          _ => 'photo_',
        };
        final stableId = uploadId > 0 ? uploadId : index;
        final localPath =
            (item['filePath'] ?? item['file_path'] ?? '').toString().trim();
        add(
          url: url,
          cacheKey: prefix + _safeCachePart(messageId) + '_' + stableId.toString(),
          fileName: fileName.isEmpty
              ? (mediaType == 'videos'
                  ? 'video.mp4'
                  : mediaType == 'gifs'
                      ? 'animation.gif'
                      : mediaType == 'files'
                          ? 'Document'
                          : 'photo.jpg')
              : fileName,
          mediaType: mediaType,
          sizeBytes: _intValue(item['sizeBytes'] ?? item['size_bytes']),
          existingPath: localPath.isEmpty ? null : localPath,
          uploadId: uploadId,
          mediaItemIndex: index,
          updateMediaItemPath: items.length > 1,
        );
      }
      return descriptors;
    }

    final url = resolveUrl(
      downloadUrl: content.downloadUrl,
      publicUrl: content.mediaUrl,
    );
    add(
      url: url,
      cacheKey: 'photo_' + _safeCachePart(messageId) + '_' + (content.uploadId ?? 0).toString(),
      fileName: content.fileName ?? 'photo.jpg',
      mediaType: 'photos',
      sizeBytes: content.sizeBytes ?? 0,
      existingPath: content.filePath,
      uploadId: content.uploadId ?? 0,
    );
    return descriptors;
  }

  if (message.messageContentType == MessageContentType.video &&
      content is VideoContent) {
    final url = resolveUrl(
      downloadUrl: content.downloadUrl,
      publicUrl: content.mediaUrl,
      storedName: content.storedName,
    );
    final uploadId = content.uploadId ?? 0;
    if (content.isVideoNote) {
      add(
        url: url,
        cacheKey: 'video-note_' + roomId + ':' + messageId + '_' + uploadId.toString(),
        fileName: content.fileName ?? 'video-note.mp4',
        mediaType: 'videoNotes',
        sizeBytes: content.sizeBytes ?? 0,
        existingPath: content.filePath,
        uploadId: uploadId,
      );
    } else {
      add(
        url: url,
        cacheKey: 'video_' + _safeCachePart(messageId) + '_' + uploadId.toString(),
        fileName: content.fileName ?? 'video.mp4',
        mediaType: 'videos',
        sizeBytes: content.sizeBytes ?? 0,
        existingPath: content.filePath,
        uploadId: uploadId,
        updateMediaItemPath: uploadId > 0,
      );
    }
    return descriptors;
  }

  if (message.messageContentType == MessageContentType.file &&
      content is DocumentContent) {
    final url = resolveUrl(
      downloadUrl: content.downloadUrl,
      publicUrl: content.mediaUrl,
      storedName: content.storedName,
    );
    add(
      url: url,
      cacheKey: 'document_$roomId:$messageId',
      fileName: content.fileName ?? 'Document',
      mediaType: 'files',
      sizeBytes: content.sizeBytes ?? 0,
      existingPath: content.filePath,
    );
    return descriptors;
  }

  if (message.messageContentType == MessageContentType.audio &&
      content is AudioContent) {
    final isMusic = content.isMusic == true;
    final url = resolveUrl(
      downloadUrl: content.downloadUrl,
      publicUrl: content.mediaUrl,
    );
    final safeRoom = _safeCachePart(roomId);
    final safeMessage = _safeCachePart(messageId);
    add(
      url: url,
      cacheKey: isMusic
          ? 'music-$safeRoom-$safeMessage'
          : 'voice-$safeRoom-$safeMessage',
      fileName: content.fileName ?? (isMusic ? 'music.audio' : 'voice.m4a'),
      mediaType: isMusic ? 'audio' : 'voice',
      sizeBytes: content.sizeBytes ?? 0,
      existingPath: content.filePath,
    );
  }

  return descriptors;
}
