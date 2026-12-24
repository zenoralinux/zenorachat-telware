import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_local_media_variant_service.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_kind.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_viewer.dart';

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
    if (width <= 0 || height <= 0) return 1;
    return (width / height).clamp(.58, 1.85).toDouble();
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
      final width = (MediaQuery.sizeOf(context).width * .72).clamp(180.0, 310.0).toDouble();
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 310, maxHeight: 390),
            child: SizedBox(
              width: width,
              child: AspectRatio(
                aspectRatio: ratio,
                child: _ZenoraPhotoTile(
                  item: item,
                  messageKey: messageKey,
                  forceSquare: false,
                  onOpen: () => _openViewer(context, items, 0),
                  onDownloaded: (uploadId, path) => onDownloadTap(path),
                  isUploading: isUploading,
                  uploadProgress: uploadProgress,
                  uploadFailed: uploadFailed,
                  onCancelUpload: onCancelUpload,
                  onRetryUpload: onRetryUpload,
                ),
              ),
            ),
          ),
          if ((content.caption ?? '').trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 9, 8, 5),
              child: Text(
                content.caption!,
                style: const TextStyle(color: Colors.white, fontSize: 14),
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
              style: const TextStyle(color: Colors.white, fontSize: 14),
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

  String get _thumbnailUrl => (
        widget.item['thumbnailUrl'] ??
        widget.item['thumbnail_url'] ??
        widget.item['message_thumbnail_url'] ??
        widget.item['chat_thumbnail_url'] ??
        ''
      ).toString().trim();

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
    if (_localPath!.isEmpty || !File(_localPath!).existsSync()) _localPath = null;
  }

  @override
  void didUpdateWidget(covariant _ZenoraPhotoTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    final path = (widget.item['filePath'] ?? widget.item['file_path'] ?? '').toString();
    if (path.isNotEmpty && File(path).existsSync()) _localPath = path;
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
    return Image.network(
      _thumbnailUrl,
      width: double.infinity,
      height: double.infinity,
      fit: widget.forceSquare ? BoxFit.cover : BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => const ColoredBox(
        color: Color(0xFF24262C),
        child: Center(child: Icon(Icons.broken_image_outlined, color: Colors.white38, size: 34)),
      ),
    );
  }

  Widget _photoPlaceholder() {
    return const ColoredBox(
      color: Color(0xFF24262C),
      child: Center(
        child: Icon(Icons.image_outlined, color: Colors.white38, size: 34),
      ),
    );
  }

  Widget _photo(BuildContext context) {
    // Video posters remain on their existing path; phase 2 adds local video
    // frame extraction. Photos use only an on-device derivative once the
    // original has already been downloaded.
    if (_isVideo) return _thumbnailFallback();

    final path = _localPath;
    if (path == null || !File(path).existsSync()) {
      return _photoPlaceholder();
    }

    final displayWidth =
        (MediaQuery.sizeOf(context).width * .72).clamp(180.0, 320.0).toDouble();
    final pixelSide = (displayWidth * MediaQuery.devicePixelRatioOf(context))
        .ceil()
        .clamp(128, 960)
        .toInt();
    final fit = widget.forceSquare ? BoxFit.cover : BoxFit.contain;

    return FutureBuilder<File?>(
      future: ZenoraLocalMediaVariantService.instance.createVariantFromFile(
        sourcePath: path,
        cacheKey: _cacheKey,
        maxWidth: pixelSide,
        maxHeight: pixelSide,
        fit: widget.forceSquare ? 'cover' : 'contain',
      ),
      builder: (context, snapshot) {
        final variant = snapshot.data;
        if (variant != null) {
          return Image.file(
            variant,
            width: double.infinity,
            height: double.infinity,
            fit: fit,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => _photoPlaceholder(),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return _photoPlaceholder();
        }

        // If a format cannot be decoded by the local processor, Flutter still
        // decodes the original at the requested display size instead of its
        // full native dimensions.
        return Image.file(
          File(path),
          width: double.infinity,
          height: double.infinity,
          cacheWidth: pixelSide,
          cacheHeight: pixelSide,
          fit: fit,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => _photoPlaceholder(),
        );
      },
    );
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
            _photo(context),
            if (_isVideo)
              Positioned(
                right: 8,
                bottom: 8,
                child: DecoratedBox(
                  decoration: BoxDecoration(color: Color(0xB8000000), shape: BoxShape.circle),
                  child: Padding(
                    padding: EdgeInsets.all(5),
                    child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 19),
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
                        child: widget.isUploading
                            ? Stack(
                                alignment: Alignment.center,
                                children: [
                                  SizedBox(
                                    width: 31,
                                    height: 31,
                                    child: CircularProgressIndicator(
                                      value: widget.uploadProgress,
                                      strokeWidth: 2.8,
                                      color: Colors.white,
                                      backgroundColor: Colors.white30,
                                    ),
                                  ),
                                  const Icon(Icons.close_rounded, color: Colors.white, size: 18),
                                ],
                              )
                            : const Icon(Icons.refresh_rounded, color: Colors.white, size: 27),
                      ),
                    ),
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
                        child: _downloading
                            ? SizedBox(
                                width: 27,
                                height: 27,
                                child: CircularProgressIndicator(
                                  value: _progress,
                                  strokeWidth: 2.4,
                                  color: Colors.white,
                                  backgroundColor: Colors.white24,
                                ),
                              )
                            : Icon(
                                _failed ? Icons.refresh : Icons.download_rounded,
                                color: Colors.white,
                                size: widget.forceSquare ? 23 : 27,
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
