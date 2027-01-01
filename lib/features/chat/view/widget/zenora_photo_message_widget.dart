import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/core/services/zenora_auto_download_coordinator.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_kind.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_viewer.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_preview_effect.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_cached_media_preview.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_telegram_media_action.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_bubble_layout.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_thumbnail_url.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_preview_policy.dart';

class ZenoraPhotoMessageWidget extends StatelessWidget {
  final ImageContent content;
  final String messageKey;
  final String senderName;
  final int roomId;
  final int messageId;
  final DateTime timestamp;
  final void Function(String?) onDownloadTap;
  final ZenoraPhotoDownloaded? onMediaItemDownloaded;
  final VoidCallback? onForward;
  final bool isUploading;
  final bool autoDownloadEligible;
  final double uploadProgress;
  final bool uploadFailed;
  final int uploadingMediaIndex;
  final VoidCallback? onCancelUpload;
  final VoidCallback? onRetryUpload;

  const ZenoraPhotoMessageWidget({
    super.key,
    required this.content,
    required this.messageKey,
    required this.senderName,
    required this.timestamp,
    this.roomId = 0,
    this.messageId = 0,
    required this.onDownloadTap,
    this.onMediaItemDownloaded,
    this.onForward,
    this.isUploading = false,
    this.autoDownloadEligible = false,
    this.uploadProgress = 0,
    this.uploadFailed = false,
    this.uploadingMediaIndex = 0,
    this.onCancelUpload,
    this.onRetryUpload,
  });

  List<Map<String, dynamic>> _items() {
    final raw = content.mediaItems;
    if (raw != null && raw.isNotEmpty) {
      final items = raw.map((item) => Map<String, dynamic>.from(item)).toList();
      // Legacy and single-photo cache updates persist the local path on the
      // ImageContent itself; mirror it into the one-item media contract.
      final localPath = (content.filePath ?? '').trim();
      if (items.length == 1 && localPath.isNotEmpty) {
        items.first['filePath'] = localPath;
      }
      return items;
    }
    return <Map<String, dynamic>>[
      <String, dynamic>{
        'uploadId': content.uploadId ?? 0,
        'fileName': content.fileName ?? 'photo.jpg',
        'mime': content.mime ?? 'image/jpeg',
        'sizeBytes': content.sizeBytes ?? 0,
        'width': content.imageWidth ?? 0,
        'height': content.imageHeight ?? 0,
        'fileUrl': content.mediaUrl ?? '',
        'thumbnailUrl': content.thumbnailUrl ?? '',
        'downloadUrl': content.downloadUrl ?? '',
        'filePath': content.filePath ?? '',
      },
    ];
  }

  double _aspectRatio(Map<String, dynamic> item) {
    final width = double.tryParse((item['width'] ?? 0).toString()) ?? 0;
    final height = double.tryParse((item['height'] ?? 0).toString()) ?? 0;
    return ZenoraMediaBubbleLayout.ratioForDimensions(
      width: width,
      height: height,
      fallback: 1,
    );
  }

  void _openViewer(BuildContext context, List<Map<String, dynamic>> items, int index) {
    if (isUploading || uploadFailed) return;
    final viewerItems = items.map((item) => <String, dynamic>{
      ...item,
      'message_id': messageId,
      'room_id': roomId,
      'created_at': timestamp.toIso8601String(),
      'sender_display_name': senderName,
      'caption': content.caption ?? '',
    }).toList();
    showZenoraMediaViewer(
      context: context,
      items: viewerItems,
      initialIndex: index,
      caption: content.caption ?? '',
      senderName: senderName,
      timestamp: timestamp,
      messageKey: messageKey,
      roomId: roomId,
      messageId: messageId,
      uploadId: int.tryParse((items[index]['uploadId'] ?? items[index]['upload_id'] ?? '0').toString()) ?? 0,
      onForward: onForward,
      onDownloaded: (uploadId, path) {
        if (items.length == 1) {
          onDownloadTap(path);
        } else {
          onMediaItemDownloaded?.call(uploadId, path);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _items();
    if (items.length <= 1) {
      final item = items.first;
      final ratio = _aspectRatio(item);
      final mediaSize = ZenoraMediaBubbleLayout.fromViewport(
        viewportWidth: MediaQuery.sizeOf(context).width,
        widthFraction: .72,
        minWidth: 180,
        maxWidth: 310,
        aspectRatio: ratio,
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: mediaSize.width,
            height: mediaSize.height,
            child: _ZenoraPhotoTile(
              item: item,
              messageKey: messageKey,
              forceSquare: false,
              onOpen: () => _openViewer(context, items, 0),
              onDownloaded: (uploadId, path) => onDownloadTap(path),
              isUploading: isUploading,
              autoDownloadEligible: autoDownloadEligible,
              uploadProgress: uploadProgress,
              uploadFailed: uploadFailed,
              onCancelUpload: onCancelUpload,
              onRetryUpload: onRetryUpload,
            ),
          ),
          if ((content.caption ?? '').trim().isNotEmpty)
            SizedBox(
              width: mediaSize.width,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 9, 8, 5),
                child: Text(
                  content.caption!,
                  style: TextStyle(
                    color: Theme.of(context).brightness == Brightness.light
                        ? const Color(0xFF17212B)
                        : Colors.white,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
        ],
      );
    }

    final visibleCount = items.length > 4 ? 4 : items.length;
    final activeTileIndex = items.length > 4 && uploadingMediaIndex > 3
        ? 3
        : uploadingMediaIndex;
    Widget tile(int index, {bool showRemainder = false}) {
      return _ZenoraPhotoTile(
        item: items[index],
        messageKey: messageKey,
        autoDownloadEligible: autoDownloadEligible,
        forceSquare: true,
        isUploading: isUploading && activeTileIndex == index,
        uploadProgress: uploadProgress,
        uploadFailed: uploadFailed && activeTileIndex == index,
        onCancelUpload: onCancelUpload,
        onRetryUpload: onRetryUpload,
        remainderCount: showRemainder ? items.length - 4 : 0,
        onOpen: () => _openViewer(context, items, index),
        onDownloaded: (uploadId, path) => onMediaItemDownloaded?.call(uploadId, path),
      );
    }

    final width = (MediaQuery.sizeOf(context).width * .72).clamp(180.0, 310.0).toDouble();
    Widget albumGrid;
    if (items.length == 3) {
      albumGrid = SizedBox(
        width: width,
        height: 190,
        child: Row(
          children: [
            Expanded(flex: 2, child: tile(0)),
            const SizedBox(width: 2),
            Expanded(
              child: Column(
                children: [
                  Expanded(child: tile(1)),
                  const SizedBox(height: 2),
                  Expanded(child: tile(2)),
                ],
              ),
            ),
          ],
        ),
      );
    } else {
      albumGrid = SizedBox(
        width: width,
        child: GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 2,
          crossAxisSpacing: 2,
          childAspectRatio: 1,
          children: List<Widget>.generate(
            visibleCount,
            (index) => tile(index, showRemainder: items.length > 4 && index == 3),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: albumGrid,
        ),
        if ((content.caption ?? '').trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 9, 8, 5),
            child: Text(
              content.caption!,
              style: TextStyle(
                    color: Theme.of(context).brightness == Brightness.light
                        ? const Color(0xFF17212B)
                        : Colors.white,
                    fontSize: 14,
                  ),
            ),
          ),
      ],
    );
  }
}

class _ZenoraPhotoTile extends StatefulWidget {
  final Map<String, dynamic> item;
  final String messageKey;
  final bool forceSquare;
  final int remainderCount;
  final VoidCallback onOpen;
  final ZenoraPhotoDownloaded onDownloaded;
  final bool isUploading;
  final bool autoDownloadEligible;
  final double uploadProgress;
  final bool uploadFailed;
  final VoidCallback? onCancelUpload;
  final VoidCallback? onRetryUpload;

  const _ZenoraPhotoTile({
    required this.item,
    required this.messageKey,
    required this.forceSquare,
    required this.onOpen,
    required this.onDownloaded,
    this.remainderCount = 0,
    this.isUploading = false,
    this.autoDownloadEligible = false,
    this.uploadProgress = 0,
    this.uploadFailed = false,
    this.onCancelUpload,
    this.onRetryUpload,
  });

  @override
  State<_ZenoraPhotoTile> createState() => _ZenoraPhotoTileState();
}

class _ZenoraPhotoTileState extends State<_ZenoraPhotoTile> {
  bool _downloading = false;
  bool _failed = false;
  double? _progress;
  String? _localPath;
  bool _restoringCache = false;
  int get _uploadId =>
      int.tryParse((widget.item['uploadId'] ?? widget.item['upload_id'] ?? 0).toString()) ?? 0;

  String get _fileName {
    final name = (widget.item['fileName'] ?? widget.item['original_name'] ?? '').toString().trim();
    return name.isEmpty ? (_isVideo ? 'video.mp4' : 'photo.jpg') : name;
  }

  bool get _isVideo => normalizeZenoraMediaItemKind(widget.item) == 'video';

  int get _durationSeconds => int.tryParse(
        (widget.item['duration'] ?? widget.item['media_duration'] ?? 0).toString(),
      ) ?? 0;

  String get _cacheKey => '${_isVideo ? 'video' : 'photo'}_${widget.messageKey}_$_uploadId';

  bool get _hasLocalFile {
    final path = (_localPath ?? '').trim();
    return path.isNotEmpty && File(path).existsSync();
  }

  // A blank previewUrl is common for legacy uploads. Null-coalescing alone
  // would stop at that empty string and hide a perfectly valid thumbnail.
  // Keep the new preview first, then fall back through the established API
  // thumbnail fields and the legacy derivative.
  String get _thumbnailUrl => zenoraFirstNonEmptyMediaUrl(
        _isVideo
            ? <dynamic>[
                // Video and video-note messages may carry a sender-selected
                // frame in the message thumbnail field. Keep it ahead of the
                // generic derivative poster.
                widget.item['thumbnailUrl'],
                widget.item['thumbnail_url'],
                widget.item['message_thumbnail_url'],
                widget.item['previewUrl'],
                widget.item['preview_url'],
                widget.item['chat_thumbnail_url'],
                widget.item['legacyThumbnailUrl'],
                widget.item['legacy_thumbnail_url'],
              ]
            : <dynamic>[
                widget.item['previewUrl'],
                widget.item['preview_url'],
                widget.item['thumbnailUrl'],
                widget.item['thumbnail_url'],
                widget.item['message_thumbnail_url'],
                widget.item['chat_thumbnail_url'],
                widget.item['legacyThumbnailUrl'],
                widget.item['legacy_thumbnail_url'],
              ],
      );

  String get _downloadUrl => (
        widget.item['downloadUrl'] ??
        widget.item['download_url'] ??
        widget.item['fileDownloadUrl'] ??
        ''
      ).toString().trim();

  @override
  void initState() {
    super.initState();
    _localPath = (widget.item['filePath'] ?? widget.item['file_path'] ?? '').toString();
    if (_localPath!.isEmpty || !File(_localPath!).existsSync()) {
      _localPath = null;
      _restoringCache = _downloadUrl.isNotEmpty;
      unawaited(_restoreCachedMedia().then((_) => _scheduleAutoDownload()));
    } else {
      _scheduleAutoDownload();
    }
  }

  void _scheduleAutoDownload() {
    if (!widget.autoDownloadEligible || widget.isUploading || widget.uploadFailed ||
        _hasLocalFile || _downloadUrl.isEmpty) return;
    final rawSize = widget.item['sizeBytes'] ?? widget.item['size_bytes'] ?? 0;
    final sizeBytes = int.tryParse(rawSize.toString()) ?? 0;
    var downloadStarted = false;
    unawaited(ZenoraAutoDownloadCoordinator.instance.schedule(
      cacheKey: _cacheKey,
      mediaType: _isVideo ? 'video' : 'photo',
      sizeBytes: sizeBytes,
      isMounted: () => downloadStarted || (mounted && widget.autoDownloadEligible),
      // The central scanner and this bubble share one transfer key. Do not
      // attach a second downloader to the same in-flight queue item.
      attachToExisting: false,
      download: () async {
        downloadStarted = true;
        await _downloadAutomatically();
      },
      cancel: () => ZenoraMediaTransferManager.instance.cancel(_cacheKey),
    ));
  }

  Future<void> _downloadAutomatically() async {
    if (_hasLocalFile) return;
    await _downloadOrCancel();
    if (!_hasLocalFile) throw StateError('Automatic photo download did not complete.');
  }

  Future<void> _restoreCachedMedia() async {
    if (_downloadUrl.isEmpty ||
        (_uploadId <= 0 && widget.messageKey.trim().isEmpty)) {
      if (mounted && _restoringCache) {
        setState(() => _restoringCache = false);
      }
      return;
    }
    try {
      final path = await ZenoraApiClient.instance.cachedProtectedMediaPath(
        url: _downloadUrl,
        cacheKey: _cacheKey,
        fileName: _fileName,
      );
      if (!mounted || path == null) return;
      setState(() => _localPath = path);
      if (_uploadId > 0) widget.onDownloaded(_uploadId, path);
    } catch (error) {
      debugPrint('Zenora photo cache restore failed: $error');
    } finally {
      if (mounted) setState(() => _restoringCache = false);
    }
  }

  @override
  void didUpdateWidget(covariant _ZenoraPhotoTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    final path = (widget.item['filePath'] ?? widget.item['file_path'] ?? '').toString();
    if (path.isNotEmpty && File(path).existsSync()) {
      _localPath = path;
    } else if (oldWidget.messageKey != widget.messageKey ||
        oldWidget.item['uploadId'] != widget.item['uploadId'] ||
        oldWidget.item['upload_id'] != widget.item['upload_id'] ||
        oldWidget.item['downloadUrl'] != widget.item['downloadUrl'] ||
        oldWidget.item['download_url'] != widget.item['download_url']) {
      _localPath = null;
      _restoringCache = _downloadUrl.isNotEmpty;
      unawaited(_restoreCachedMedia().then((_) => _scheduleAutoDownload()));
    }
    if (!oldWidget.autoDownloadEligible && widget.autoDownloadEligible) {
      _scheduleAutoDownload();
    }
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _downloadOrCancel() async {
    if (_downloading) {
      ZenoraMediaTransferManager.instance.cancel(_cacheKey);
      return;
    }
    if (_localPath != null && File(_localPath!).existsSync()) {
      widget.onOpen();
      return;
    }
    if (_downloadUrl.isEmpty) {
      showToastMessage('Download link is unavailable');
      return;
    }

    setState(() {
      _downloading = true;
      _failed = false;
      _progress = null;
    });
    try {
      final path = await ZenoraMediaTransferManager.instance.download(
        url: _downloadUrl,
        fileName: _fileName,
        cacheKey: _cacheKey,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _progress = total > 0
                ? (received / total).clamp(0.0, 1.0).toDouble()
                : null;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _localPath = path;
        _downloading = false;
        _progress = null;
      });
      widget.onDownloaded(_uploadId, path);
    } catch (error) {
      if (!mounted) return;
      final cancelled = error is DioException && error.type == DioExceptionType.cancel;
      setState(() {
        _downloading = false;
        _failed = !cancelled;
        _progress = null;
      });
      if (!cancelled) {
        debugPrint('Zenora photo download failed: $error');
        showToastMessage('Download failed. Tap to retry.');
      }
    }
  }

  Widget _thumbnailFallback() {
    if (_thumbnailUrl.isEmpty) {
      return const ColoredBox(
        color: Color(0xFF24262C),
        child: Center(child: Icon(Icons.image_outlined, color: Colors.white38, size: 34)),
      );
    }
    final image = ZenoraCachedMediaPreview(
      url: _thumbnailUrl,
      cacheKey:
          '${_cacheKey}-${_isVideo ? 'viewer-poster' : 'viewer-preview'}',
      width: double.infinity,
      height: double.infinity,
      fit: widget.forceSquare ? BoxFit.cover : BoxFit.contain,
      errorPlaceholder: const ColoredBox(
        color: Color(0xFF24262C),
        child: Center(child: Icon(Icons.broken_image_outlined, color: Colors.white38, size: 34)),
      ),
    );
    // Every URL selected by _thumbnailUrl is a static derivative/poster.
    // Do not infer that it is already blurred from its legacy field name:
    // server-side preview generation resizes media but does not blur pixels.
    // A downloaded video still renders this poster in its bubble, so it stays
    // a preview until the user opens the full-media viewer.
    final shouldBlur = ZenoraMediaPreviewPolicy.shouldBlurImage(
      previewUrl: _thumbnailUrl,
      fullMediaVisible: false,
    );
    if (!shouldBlur) return image;

    if (_isVideo) {
      return ZenoraMediaPreviewEffect.motion(
        enabled: shouldBlur,
        child: image,
      );
    }

    return widget.forceSquare
        ? ZenoraMediaPreviewEffect.albumPhoto(child: image, enabled: shouldBlur)
        : ZenoraMediaPreviewEffect.photo(child: image, enabled: shouldBlur);
  }

  Widget _photo() {
    // A downloaded video is not a still image; keep its poster in the bubble.
    if (_isVideo) return _thumbnailFallback();
    final path = _localPath;
    if (path != null && File(path).existsSync()) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final logicalWidth = constraints.maxWidth.isFinite &&
                  constraints.maxWidth > 0
              ? constraints.maxWidth
              : 320.0;
          final decodeWidth = (logicalWidth *
                  MediaQuery.devicePixelRatioOf(context))
              .round()
              .clamp(1, 1600)
              .toInt();
          return Image.file(
            File(path),
            width: double.infinity,
            height: double.infinity,
            cacheWidth: decodeWidth,
            fit: widget.forceSquare ? BoxFit.cover : BoxFit.contain,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => _thumbnailFallback(),
          );
        },
      );
    }
    return _thumbnailFallback();
  }

  String _formatDuration(int seconds) {
    final minutes = seconds ~/ 60;
    final rest = seconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${rest.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final fileSize = int.tryParse((widget.item['sizeBytes'] ?? widget.item['size_bytes'] ?? 0).toString()) ?? 0;
    final downloaded = _localPath != null && File(_localPath!).existsSync();
    return Material(
      color: const Color(0xFF202127),
      child: InkWell(
        onTap: widget.onOpen,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _photo(),
            if (_isVideo)
              Positioned(
                right: 8,
                bottom: 8,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: Color(0xB8000000), shape: BoxShape.circle),
                  child: Padding(
                    padding: EdgeInsets.all(5),
                    child: ZenoraTelegramMediaActionIcon(icon: ZenoraTelegramMediaActionType.play, size: 19, glyphSize: 19),
                  ),
                ),
              ),
            if (_isVideo && _durationSeconds > 0)
              Positioned(
                left: 8,
                bottom: 8,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: Color(0xB8000000), borderRadius: BorderRadius.circular(5)),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    child: Text(_formatDuration(_durationSeconds), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
            if (widget.isUploading || widget.uploadFailed)
              Center(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: widget.isUploading ? widget.onCancelUpload : widget.onRetryUpload,
                    child: Container(
                      width: widget.forceSquare ? 48 : 56,
                      height: widget.forceSquare ? 48 : 56,
                      decoration: const BoxDecoration(
                        color: Color(0xCC080B12),
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: ZenoraTelegramMediaActionIcon(
                          icon: widget.isUploading ? ZenoraTelegramMediaActionType.cancel : ZenoraTelegramMediaActionType.retry,
                          size: widget.forceSquare ? 48 : 56,
                          glyphSize: widget.forceSquare ? 20 : 23,
                          showProgress: widget.isUploading,
                          progress: widget.isUploading && widget.uploadProgress > 0 ? widget.uploadProgress : null,
                          strokeWidth: 2.8,
                          trackColor: Colors.white30,
                        ),
                      ),
                    ),
                  ),
                ),
              )
            else if (_restoringCache)
              const Center(
                child: SizedBox(
                  width: 28,
                  height: 28,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: Colors.white70,
                  ),
                ),
              )
            else if (!downloaded)
              Center(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _downloadOrCancel,
                    child: Container(
                      width: widget.forceSquare ? 46 : 58,
                      height: widget.forceSquare ? 46 : 58,
                      decoration: BoxDecoration(
                        color: const Color(0x99050910),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white24, width: 1),
                      ),
                      child: Center(
                        child: ZenoraTelegramMediaActionIcon(
                          icon: _downloading ? ZenoraTelegramMediaActionType.cancel : _failed ? ZenoraTelegramMediaActionType.retry : ZenoraTelegramMediaActionType.download,
                          size: widget.forceSquare ? 46 : 58,
                          glyphSize: widget.forceSquare ? 23 : 27,
                          showProgress: _downloading,
                          progress: _progress,
                          strokeWidth: widget.forceSquare ? 2.4 : 2.7,
                          trackColor: Colors.white24,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (fileSize > 0 && !widget.forceSquare)
              Positioned(
                left: 7,
                bottom: 7,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xAA05070B),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _formatFileSize(fileSize),
                    style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            if (widget.remainderCount > 0)
              Container(
                color: const Color(0x99000000),
                alignment: Alignment.center,
                child: Text(
                  '+${widget.remainderCount}',
                  style: const TextStyle(color: Colors.white, fontSize: 29, fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
