import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_local_media_variant_service.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_viewer.dart';

class ZenoraVideoMessageWidget extends StatefulWidget {
  final VideoContent content;
  final String messageKey;
  final int roomId;
  final int messageId;
  final String senderName;
  final DateTime timestamp;
  final void Function(String?) onDownloadTap;
  final void Function(int uploadId, String filePath)? onMediaDownloaded;
  final VoidCallback? onForward;
  final VoidCallback? onCancelUpload;
  final VoidCallback? onRetryUpload;

  const ZenoraVideoMessageWidget({
    super.key,
    required this.content,
    required this.messageKey,
    required this.roomId,
    required this.messageId,
    required this.senderName,
    required this.timestamp,
    required this.onDownloadTap,
    this.onMediaDownloaded,
    this.onForward,
    this.onCancelUpload,
    this.onRetryUpload,
  });

  @override
  State<ZenoraVideoMessageWidget> createState() => _ZenoraVideoMessageWidgetState();
}

class _ZenoraVideoMessageWidgetState extends State<ZenoraVideoMessageWidget> {
  String? _localPath;
  String? _posterPath;
  int _posterGeneration = 0;
  bool _downloading = false;
  bool _failed = false;
  double? _progress;

  int get _uploadId => widget.content.uploadId ?? 0;
  String get _fileName => (widget.content.fileName ?? '').trim().isEmpty
      ? 'video.mp4' : widget.content.fileName!.trim();
  String get _downloadUrl => (widget.content.downloadUrl ?? '').trim();
  String get _thumbnailUrl => (widget.content.thumbnailUrl ?? '').trim();
  int get _duration => widget.content.duration ?? 0;
  int get _size => widget.content.sizeBytes ?? 0;
  String get _cacheKey => 'video_${widget.messageKey}_$_uploadId';

  bool get _hasLocalFile {
    final path = (_localPath ?? '').trim();
    return path.isNotEmpty && File(path).existsSync();
  }

  @override
  void initState() {
    super.initState();
    final initial = (widget.content.filePath ?? '').trim();
    if (initial.isNotEmpty && File(initial).existsSync()) {
      _localPath = initial;
      unawaited(_prepareLocalPoster(initial));
    } else {
      _restoreCachedFile();
    }
  }

  @override
  void didUpdateWidget(covariant ZenoraVideoMessageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final path = (widget.content.filePath ?? '').trim();
    if (path.isNotEmpty && File(path).existsSync() && path != _localPath) {
      _localPath = path;
      _posterPath = null;
      unawaited(_prepareLocalPoster(path));
    }
  }

  Future<void> _prepareLocalPoster(String sourcePath) async {
    final generation = ++_posterGeneration;
    final poster = await ZenoraLocalMediaVariantService.instance
        .createVideoPosterFromFile(
      sourcePath: sourcePath,
      cacheKey: 'video-poster:$_cacheKey',
      maxWidth: 480,
      timeMs: 500,
    );
    if (!mounted || generation != _posterGeneration || poster == null) return;
    if (_posterPath != poster.path) {
      setState(() => _posterPath = poster.path);
    }
  }

  Future<void> _restoreCachedFile() async {
    if (_downloadUrl.isEmpty) return;
    try {
      final path = await ZenoraApiClient.instance.cachedProtectedMediaPath(
        url: _downloadUrl,
        cacheKey: _cacheKey,
        fileName: _fileName,
      );
      if (mounted && path != null) {
        setState(() => _localPath = path);
        unawaited(_prepareLocalPoster(path));
      }
    } catch (error) {
      debugPrint('Zenora video cache lookup failed: $error');
    }
  }

  Future<void> _downloadOrCancel() async {
    if (_downloading) {
      ZenoraMediaTransferManager.instance.cancel(_cacheKey);
      return;
    }
    if (_hasLocalFile) {
      _openViewer();
      return;
    }
    if (_downloadUrl.isEmpty) {
      _showMessage('Video download link is unavailable');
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
        _failed = false;
        _progress = null;
      });
      unawaited(_prepareLocalPoster(path));
      if (_uploadId > 0) {
        widget.onMediaDownloaded?.call(_uploadId, path);
      } else {
        widget.onDownloadTap(path);
      }
    } catch (error) {
      if (!mounted) return;
      final cancelled = error is DioException && error.type == DioExceptionType.cancel;
      setState(() {
        _downloading = false;
        _failed = !cancelled;
        _progress = null;
      });
      if (!cancelled) {
        debugPrint('Zenora video download failed: $error');
        _showMessage('Download failed. Tap to retry.');
      }
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  String _formatDuration(int seconds) {
    if (seconds <= 0) return '';
    final hours = seconds ~/ 3600;
    final minutes = (seconds ~/ 60) % 60;
    final rest = seconds % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = rest.toString().padLeft(2, '0');
    return hours > 0 ? '${hours.toString().padLeft(2, '0')}:$mm:$ss' : '$mm:$ss';
  }

  String _formatSize(int bytes) {
    if (bytes <= 0) return '';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  void _openViewer() {
    if (widget.content.isUploading || widget.content.uploadFailed) return;
    final item = <String, dynamic>{
      'upload_id': _uploadId,
      'uploadId': _uploadId,
      'message_id': widget.messageId,
      'room_id': widget.roomId,
      'created_at': widget.timestamp.toIso8601String(),
      'sender_display_name': widget.senderName,
      'caption': widget.content.caption ?? '',
      'stored_name': widget.content.storedName ?? '',
      'original_name': _fileName,
      'fileName': _fileName,
      'mime': widget.content.mime ?? 'video/mp4',
      'media_kind': 'video',
      'mediaKind': 'video',
      'size_bytes': _size,
      'sizeBytes': _size,
      'media_duration': _duration,
      'duration': _duration,
      'media_width': widget.content.videoWidth ?? 0,
      'media_height': widget.content.videoHeight ?? 0,
      'file_url': widget.content.mediaUrl ?? '',
      'thumbnail_url': _thumbnailUrl,
      'download_url': _downloadUrl,
      'downloadUrl': _downloadUrl,
      'filePath': _localPath ?? widget.content.filePath ?? '',
    };
    showZenoraMediaViewer(
      context: context,
      items: <Map<String, dynamic>>[item],
      initialIndex: 0,
      caption: widget.content.caption ?? '',
      senderName: widget.senderName,
      timestamp: widget.timestamp,
      messageKey: widget.messageKey,
      roomId: widget.roomId,
      messageId: widget.messageId,
      uploadId: _uploadId,
      onDownloaded: (uploadId, path) {
        if (uploadId > 0) {
          widget.onMediaDownloaded?.call(uploadId, path);
        } else {
          widget.onDownloadTap(path);
        }
        if (mounted) setState(() => _localPath = path);
      },
      onForward: widget.onForward,
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = (MediaQuery.sizeOf(context).width * .72).clamp(190.0, 320.0).toDouble();
    final ratio = widget.content.videoWidth != null &&
            widget.content.videoHeight != null &&
            widget.content.videoWidth! > 0 &&
            widget.content.videoHeight! > 0
        ? (widget.content.videoWidth! / widget.content.videoHeight!).clamp(.65, 1.9).toDouble()
        : 16 / 9;
    final local = _hasLocalFile;
    final durationText = _formatDuration(_duration);
    final sizeText = _formatSize(_size);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320, maxHeight: 390),
          child: SizedBox(
            width: width,
            child: AspectRatio(
              aspectRatio: ratio,
              child: Material(
                color: const Color(0xFF202127),
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _openViewer,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if ((_posterPath ?? '').isNotEmpty &&
                          File(_posterPath!).existsSync())
                        Image.file(
                          File(_posterPath!),
                          fit: BoxFit.cover,
                          cacheWidth: 480,
                          gaplessPlayback: true,
                          errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFF24262C)),
                        )
                      else if (_thumbnailUrl.isNotEmpty)
                        Image.network(
                          _thumbnailUrl,
                          fit: BoxFit.cover,
                          cacheWidth: 480,
                          gaplessPlayback: true,
                          errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFF24262C)),
                        )
                      else
                        const ColoredBox(color: Color(0xFF24262C)),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.transparent, Color(0x66000000)],
                          ),
                        ),
                      ),
                      Center(
                        child: Material(
                          color: Colors.black.withOpacity(.52),
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: widget.content.isUploading
                                ? widget.onCancelUpload
                                : widget.content.uploadFailed
                                    ? widget.onRetryUpload
                                    : (_downloading
                                        ? _downloadOrCancel
                                        : (local ? _openViewer : _downloadOrCancel)),
                            child: SizedBox(
                              width: 58,
                              height: 58,
                              child: Center(
                                child: widget.content.isUploading
                                    ? Stack(
                                        alignment: Alignment.center,
                                        children: [
                                          SizedBox(
                                            width: 35,
                                            height: 35,
                                            child: CircularProgressIndicator(
                                              value: widget.content.uploadProgress,
                                              strokeWidth: 2.8,
                                              color: Colors.white,
                                              backgroundColor: Colors.white24,
                                            ),
                                          ),
                                          const Icon(Icons.close_rounded, color: Colors.white, size: 21),
                                        ],
                                      )
                                    : widget.content.uploadFailed
                                        ? const Icon(Icons.refresh_rounded, color: Colors.white, size: 32)
                                        : _downloading
                                            ? SizedBox(
                                                width: 35,
                                                height: 35,
                                                child: CircularProgressIndicator(
                                                  value: _progress,
                                                  strokeWidth: 2.8,
                                                  color: Colors.white,
                                                  backgroundColor: Colors.white24,
                                                ),
                                              )
                                            : Icon(
                                                _failed ? Icons.refresh_rounded
                                                    : (local ? Icons.play_arrow_rounded : Icons.download_rounded),
                                                color: Colors.white,
                                                size: 32,
                                              ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (durationText.isNotEmpty)
                        Positioned(left: 9, bottom: 9, child: _VideoBadge(text: durationText)),
                      if (sizeText.isNotEmpty)
                        Positioned(right: 9, bottom: 9, child: _VideoBadge(text: sizeText)),
                      if (_failed)
                        const Positioned(right: 9, top: 9, child: Icon(Icons.error_outline, color: Colors.white, size: 19)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if ((widget.content.caption ?? '').trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
            child: Text(widget.content.caption!, style: const TextStyle(color: Colors.white, fontSize: 14)),
          ),
      ],
    );
  }
  @override
  void dispose() {
    _posterGeneration++;
    super.dispose();
  }
}

class _VideoBadge extends StatelessWidget {
  const _VideoBadge({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(color: const Color(0xB8000000), borderRadius: BorderRadius.circular(5)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
        ),
      );
}
