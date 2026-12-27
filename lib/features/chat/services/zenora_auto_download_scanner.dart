import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_auto_download_coordinator.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:telware_cross_platform/features/chat/utils/message_direction.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_kind.dart';

@immutable
class ZenoraAutoDownloadCandidate {
  const ZenoraAutoDownloadCandidate({
    required this.roomId,
    required this.messageId,
    required this.cacheKey,
    required this.mediaType,
    required this.downloadUrl,
    required this.fileName,
    required this.sizeBytes,
    this.localPath = '',
    this.uploadId = 0,
    this.updateMediaItemPath = false,
    this.videoNote = false,
  });
  final String roomId;
  final String messageId;
  final String cacheKey;
  final String mediaType;
  final String downloadUrl;
  final String fileName;
  final int sizeBytes;
  final String localPath;
  final int uploadId;
  final bool updateMediaItemPath;
  final bool videoNote;
}

class _ZenoraAutoDownloadScanRequest {
  const _ZenoraAutoDownloadScanRequest({
    required this.roomId,
    required this.roomType,
    required this.currentUserId,
    required this.isSavedMessages,
    required this.messages,
    required this.isMessageVisible,
    required this.onDownloaded,
  });

  final String roomId;
  final ChatType roomType;
  final String currentUserId;
  final bool isSavedMessages;
  final List<MessageModel> messages;
  final bool Function(String messageId) isMessageVisible;
  final void Function(ZenoraAutoDownloadCandidate, String) onDownloaded;
}

/// Scans the complete message snapshot, independent of lazy list-row creation.
class ZenoraAutoDownloadScanner {
  ZenoraAutoDownloadScanner._();
  static final ZenoraAutoDownloadScanner instance = ZenoraAutoDownloadScanner._();
  final Set<String> _scanningRooms = <String>{};
  final Map<String, _ZenoraAutoDownloadScanRequest> _pendingScans =
      <String, _ZenoraAutoDownloadScanRequest>{};

  static String _safeMusicPart(String value) {
    final cleaned = value.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    return cleaned.isEmpty ? 'unknown' : cleaned;
  }

  static int _asInt(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse((value ?? '').toString()) ?? 0;
  }

  static bool _hasFile(String? value) {
    final path = (value ?? '').trim();
    if (path.isEmpty) return false;
    try {
      final file = File(path);
      return file.existsSync() && file.lengthSync() > 0;
    } catch (_) {
      return false;
    }
  }

  static String _protectedDownloadUrl({
    required String? downloadUrl,
    required String? mediaUrl,
    String? storedName,
  }) {
    String resolve(String? raw) {
      final value = (raw ?? '').trim();
      if (value.isEmpty) return '';
      final parsed = Uri.tryParse(value);
      // A complete protected URL needs no client initialization. This also
      // keeps pure message planning independent of .env / network startup.
      if (parsed != null &&
          parsed.hasScheme &&
          parsed.path.endsWith('/media_download.php')) {
        return value;
      }
      final client = ZenoraApiClient.instance;
      final absolute = client.resolvePublicUrl(value);
      final uri = Uri.tryParse(absolute);
      if (uri != null &&
          uri.hasScheme &&
          uri.path.endsWith('/media_download.php')) {
        return absolute;
      }
      return client.mediaDownloadUrlFromPublicUrl(absolute);
    }

    final direct = resolve(downloadUrl);
    if (direct.isNotEmpty) return direct;
    final public = resolve(mediaUrl);
    if (public.isNotEmpty) return public;
    return ZenoraApiClient.instance.mediaDownloadUrl(storedName);
  }

  static List<ZenoraAutoDownloadCandidate> buildPlan({
    required String roomId,
    required ChatType roomType,
    required String currentUserId,
    required List<MessageModel> messages,
    bool isSavedMessages = false,
  }) {
    final normalizedRoomId = roomId.trim();
    final normalizedCurrentUserId = currentUserId.trim();
    if (normalizedRoomId.isEmpty ||
        (!isSavedMessages &&
            roomType != ChatType.channel &&
            normalizedCurrentUserId.isEmpty)) {
      return const [];
    }
    final plan = <ZenoraAutoDownloadCandidate>[];

    for (final message in messages) {
      // Saved Messages is a personal archive: messages authored by the
      // current account are incoming archive content in this room.
      if (!isSavedMessages &&
          isZenoraMessageOutgoing(
            roomType: roomType,
            senderId: message.senderId,
            currentUserId: normalizedCurrentUserId,
            isChannelGroupMirror: message.isChannelGroupMirror,
          )) {
        continue;
      }

      final rawMessageId = (message.id ?? '').trim();
      final messageId = rawMessageId.isNotEmpty ? rawMessageId : message.localId.trim();
      if (messageId.isEmpty) continue;
      final content = message.content;
      if (content == null) continue;

      if (content is ImageContent) {
        if (content.isUploading || content.uploadFailed) continue;
        final items = content.mediaItems ?? const <Map<String, dynamic>>[];
        if (items.isNotEmpty) {
          for (final item in items) {
            final kind = normalizeZenoraMediaItemKind(item);
            if (kind != 'photo' && kind != 'image' && kind != 'video') continue;
            final mediaType = kind == 'video' ? 'video' : 'photo';
            final uploadId = _asInt(item['uploadId'] ?? item['upload_id']);
            final cacheKey = '${mediaType}_${messageId}_$uploadId';
            final itemLocalPath =
                (item['filePath'] ?? item['file_path'] ?? '').toString().trim();
            final itemPath = itemLocalPath.isNotEmpty
                ? itemLocalPath
                : items.length == 1
                    ? (content.filePath ?? '')
                    : '';
            final url = _protectedDownloadUrl(
              downloadUrl: (item['downloadUrl'] ?? item['download_url'])?.toString(),
              mediaUrl: (item['fileUrl'] ?? item['file_url'])?.toString(),
              storedName: (item['storedName'] ?? item['stored_name'])?.toString(),
            );
            plan.add(ZenoraAutoDownloadCandidate(
              roomId: normalizedRoomId,
              messageId: messageId,
              cacheKey: cacheKey,
              mediaType: mediaType,
              downloadUrl: url,
              fileName: (item['fileName'] ?? item['original_name'] ??
                  (mediaType == 'video' ? 'video.mp4' : 'photo.jpg')).toString(),
              sizeBytes: _asInt(item['sizeBytes'] ?? item['size_bytes']),
              localPath: itemPath,
              uploadId: uploadId,
              updateMediaItemPath: items.length > 1,
            ));
          }
        } else {
          final uploadId = content.uploadId ?? 0;
          plan.add(ZenoraAutoDownloadCandidate(
            roomId: normalizedRoomId,
            messageId: messageId,
            cacheKey: 'photo_${messageId}_$uploadId',
            mediaType: 'photo',
            downloadUrl: _protectedDownloadUrl(
              downloadUrl: content.downloadUrl,
              mediaUrl: content.mediaUrl,
            ),
            fileName: content.fileName ?? 'photo.jpg',
            sizeBytes: content.sizeBytes ?? 0,
            localPath: content.filePath ?? '',
            uploadId: uploadId,
          ));
        }
        continue;
      }

      if (content is VideoContent) {
        if (content.isUploading || content.uploadFailed) continue;
        final isVideoNote = content.isVideoNote;
        final uploadId = content.uploadId ?? 0;
        final roomMessageKey = '$normalizedRoomId:$messageId';
        plan.add(ZenoraAutoDownloadCandidate(
          roomId: normalizedRoomId,
          messageId: messageId,
          cacheKey: isVideoNote ? 'video-note:$roomMessageKey' : 'video_${messageId}_$uploadId',
          mediaType: isVideoNote ? 'videoNote' : 'video',
          downloadUrl: _protectedDownloadUrl(
            downloadUrl: content.downloadUrl,
            mediaUrl: content.mediaUrl,
            storedName: content.storedName,
          ),
          fileName: content.fileName ?? 'video.mp4',
          sizeBytes: content.sizeBytes ?? 0,
          localPath: content.filePath ?? '',
          uploadId: uploadId,
          updateMediaItemPath: !isVideoNote && uploadId > 0,
          videoNote: isVideoNote,
        ));
        continue;
      }

      if (content is AudioContent) {
        if (content.isUploading || content.uploadFailed) continue;
        final isMusic = content.isMusic == true;
        final cacheKey = isMusic
            ? 'music-${_safeMusicPart(normalizedRoomId)}-${_safeMusicPart(messageId)}'
            : 'voice-$normalizedRoomId-$messageId';
        plan.add(ZenoraAutoDownloadCandidate(
          roomId: normalizedRoomId,
          messageId: messageId,
          cacheKey: cacheKey,
          mediaType: isMusic ? 'music' : 'voice',
          downloadUrl: _protectedDownloadUrl(
            downloadUrl: content.downloadUrl,
            mediaUrl: content.mediaUrl,
            storedName: content.storedName,
          ),
          fileName: content.fileName ?? (isMusic ? 'music.audio' : 'voice.m4a'),
          sizeBytes: content.sizeBytes ?? 0,
          localPath: content.filePath ?? '',
        ));
        continue;
      }

      if (content is DocumentContent) {
        if (content.isUploading || content.uploadFailed) continue;
        plan.add(ZenoraAutoDownloadCandidate(
          roomId: normalizedRoomId,
          messageId: messageId,
          cacheKey: 'document_$normalizedRoomId:$messageId',
          mediaType: 'file',
          downloadUrl: _protectedDownloadUrl(
            downloadUrl: content.downloadUrl,
            mediaUrl: content.mediaUrl,
            storedName: content.storedName,
          ),
          fileName: content.fileName ?? 'Document',
          sizeBytes: content.sizeBytes ?? 0,
          localPath: content.filePath ?? '',
        ));
        continue;
      }

      if (content is GIFContent) {
        final uploadId = content.uploadId ?? 0;
        final url = _protectedDownloadUrl(
          downloadUrl: content.downloadUrl,
          mediaUrl: content.mediaUrl,
          storedName: content.storedName,
        );
        final path = Uri.tryParse(url)?.queryParameters['path'] ?? '';
        final safePath = path.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
        final cacheKey = uploadId > 0
            ? 'gif-$uploadId'
            : safePath.isNotEmpty ? 'gif-$safePath' : 'gif-0';
        plan.add(ZenoraAutoDownloadCandidate(
          roomId: normalizedRoomId,
          messageId: messageId,
          cacheKey: cacheKey,
          mediaType: 'gif',
          downloadUrl: url,
          fileName: content.fileName ?? 'GIF',
          sizeBytes: content.sizeBytes ?? 0,
          localPath: content.filePath ?? '',
          uploadId: uploadId,
        ));
      }
    }
    return plan;
  }

  Future<void> scan({
    required String roomId,
    required ChatType roomType,
    required String currentUserId,
    required bool isSavedMessages,
    required List<MessageModel> messages,
    required bool Function(String messageId) isMessageVisible,
    required void Function(ZenoraAutoDownloadCandidate candidate, String filePath) onDownloaded,
  }) async {
    final normalizedRoomId = roomId.trim();
    if (normalizedRoomId.isEmpty) return;
    final request = _ZenoraAutoDownloadScanRequest(
      roomId: normalizedRoomId,
      roomType: roomType,
      currentUserId: currentUserId,
      isSavedMessages: isSavedMessages,
      messages: List<MessageModel>.unmodifiable(messages),
      isMessageVisible: isMessageVisible,
      onDownloaded: onDownloaded,
    );
    if (!_scanningRooms.add(normalizedRoomId)) {
      // Retain the newest message snapshot so live messages arriving during
      // a long scan are not lost when the current scan completes.
      _pendingScans[normalizedRoomId] = request;
      return;
    }
    try {
      await ZenoraAutoDownloadCoordinator.instance.initialize();
      await ZenoraAutoDownloadCoordinator.instance.refreshNetworkType();
      final plan = buildPlan(
        roomId: normalizedRoomId,
        roomType: roomType,
        currentUserId: currentUserId,
        messages: messages,
        isSavedMessages: isSavedMessages,
      );
      for (final candidate in plan) {
        if (!isMessageVisible(candidate.messageId)) continue;
        await _scheduleCandidate(
          candidate,
          onDownloaded,
          () => isMessageVisible(candidate.messageId),
        );
      }
      debugPrint(
        '[Zenora auto-download] scan room=$normalizedRoomId '
        'messages=${messages.length} candidates=${plan.length} '
        '${ZenoraAutoDownloadCoordinator.instance.diagnosticSnapshot}',
      );
    } catch (error, stackTrace) {
      debugPrint('[Zenora auto-download] scan failed: $error');
      debugPrint(stackTrace.toString());
    } finally {
      _scanningRooms.remove(normalizedRoomId);
      final pending = _pendingScans.remove(normalizedRoomId);
      if (pending != null) {
        unawaited(scan(
          roomId: pending.roomId,
          roomType: pending.roomType,
          currentUserId: pending.currentUserId,
          isSavedMessages: pending.isSavedMessages,
          messages: pending.messages,
          isMessageVisible: pending.isMessageVisible,
          onDownloaded: pending.onDownloaded,
        ));
      }
    }
  }

  Future<void> _scheduleCandidate(
    ZenoraAutoDownloadCandidate candidate,
    void Function(ZenoraAutoDownloadCandidate, String) onDownloaded,
    bool Function() isMessageVisible,
  ) async {
    final coordinator = ZenoraAutoDownloadCoordinator.instance;
    if (_hasFile(candidate.localPath)) return;
    if (candidate.downloadUrl.isEmpty) {
      coordinator.reportSkipped(
        roomId: candidate.roomId,
        messageId: candidate.messageId,
        mediaType: candidate.mediaType,
        reason: 'protected_download_url_missing',
      );
      return;
    }

    final api = ZenoraApiClient.instance;
    try {
      final cached = candidate.videoNote
          ? await cachedVideoNotePath(url: candidate.downloadUrl, originalFileName: candidate.fileName)
          : await api.cachedProtectedMediaPath(
              url: candidate.downloadUrl,
              cacheKey: candidate.cacheKey,
              fileName: candidate.fileName,
            );
      if (_hasFile(cached)) {
        if (isMessageVisible()) onDownloaded(candidate, cached!);
        return;
      }
    } catch (error) {
      debugPrint('[Zenora auto-download] cache lookup failed key=${candidate.cacheKey}: $error');
    }

    if (!isMessageVisible()) return;
    var downloadStarted = false;
    CancelToken? activeVideoNoteToken;
    await coordinator.schedule(
      cacheKey: candidate.cacheKey,
      mediaType: candidate.mediaType,
      sizeBytes: candidate.sizeBytes,
      isMounted: () => downloadStarted || isMessageVisible(),
      attachToExisting: false,
      cancel: candidate.videoNote
          ? () => activeVideoNoteToken?.cancel('Auto-download policy changed.')
          : () => ZenoraMediaTransferManager.instance.cancel(candidate.cacheKey),
      download: () async {
        downloadStarted = true;
        if (candidate.videoNote) {
          // A policy cancellation invalidates its token permanently. Create
          // a fresh token for every retry so a later allowed network can run.
          final attemptToken = CancelToken();
          activeVideoNoteToken = attemptToken;
          try {
            final path = await downloadAndCacheVideoNote(
              url: candidate.downloadUrl,
              originalFileName: candidate.fileName,
              cancelToken: attemptToken,
              onReceiveProgress: (received, total) {
                debugPrint('[Zenora auto-download] video-note progress key=${candidate.cacheKey} received=$received total=$total');
              },
            );
            if (!_hasFile(path)) throw StateError('Video Note automatic download returned no file.');
            onDownloaded(candidate, path!);
          } finally {
            if (identical(activeVideoNoteToken, attemptToken)) {
              activeVideoNoteToken = null;
            }
          }
          return;
        }

        final path = await ZenoraMediaTransferManager.instance.download(
          url: candidate.downloadUrl,
          fileName: candidate.fileName,
          cacheKey: candidate.cacheKey,
        );
        if (!_hasFile(path)) throw StateError('Automatic download returned an invalid file.');
        onDownloaded(candidate, path);
      },
    );
  }
}
