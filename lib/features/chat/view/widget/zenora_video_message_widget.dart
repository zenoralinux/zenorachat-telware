import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/core/services/zenora_auto_download_coordinator.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_viewer.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_preview_effect.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_cached_media_preview.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_telegram_media_action.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_bubble_layout.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_aspect_ratio.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_preview_policy.dart';
import 'package:video_player/video_player.dart';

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
  final bool autoDownloadEligible;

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
    this.autoDownloadEligible = false,
  });

  @override
  State<ZenoraVideoMessageWidget> createState() => _ZenoraVideoMessageWidgetState();
}

class _ZenoraVideoMessageWidgetState extends State<ZenoraVideoMessageWidget> {
  String? _localPath;
  bool _downloading = false;
  bool _failed = false;
  double? _progress;
  int? _posterWidth;
  int? _posterHeight;
  int _dimensionProbeGeneration = 0;
  bool _localDimensionProbeInProgress = false;
  String? _pendingLocalDimensionProbePath;
  ImageStream? _posterImageStream;
  ImageStreamListener? _posterImageListener;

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
    _posterWidth = widget.content.videoWidth;
    _posterHeight = widget.content.videoHeight;
    final initial = (widget.content.filePath ?? '').trim();
    if (initial.isNotEmpty && File(initial).existsSync()) {
      _localPath = initial;
    } else {
      unawaited(_restoreCachedFile().then((_) => _scheduleAutoDownload()));
    }
    _probePosterDimensions();
    if (_hasLocalFile) {
      // Local source dimensions, with rotation applied by the native player,
      // are more authoritative than server metadata or a selected poster.
      unawaited(_probeLocalVideoDimensions(_localPath!));
    }
  }

  @override
  void didUpdateWidget(covariant ZenoraVideoMessageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final path = (widget.content.filePath ?? '').trim();
    if (path.isNotEmpty && File(path).existsSync() && path != _localPath) {
      _localPath = path;
      _dimensionProbeGeneration++;
      unawaited(_probeLocalVideoDimensions(path));
    }
    if (oldWidget.content.thumbnailUrl != widget.content.thumbnailUrl) {
      _posterWidth = widget.content.videoWidth;
      _posterHeight = widget.content.videoHeight;
      _probePosterDimensions();
    } else if (oldWidget.content.videoWidth != widget.content.videoWidth ||
        oldWidget.content.videoHeight != widget.content.videoHeight) {
      _posterWidth = widget.content.videoWidth;
      _posterHeight = widget.content.videoHeight;
      if (_hasLocalFile) {
        unawaited(_probeLocalVideoDimensions(_localPath!));
      } else {
        _probePosterDimensions();
      }
    }
    if (!oldWidget.autoDownloadEligible && widget.autoDownloadEligible) {
      _scheduleAutoDownload();
    }
  }

  bool get _hasUsefulPosterDimensions =>
      ZenoraMediaAspectRatio.hasUsefulPosterDimensions(
        width: _posterWidth ?? 0,
        height: _posterHeight ?? 0,
      );

  void _probePosterDimensions() {
    final url = _thumbnailUrl;
    _dimensionProbeGeneration++;
    final generation = _dimensionProbeGeneration;
    final oldStream = _posterImageStream;
    final oldListener = _posterImageListener;
    if (oldStream != null && oldListener != null) {
      oldStream.removeListener(oldListener);
    }
    _posterImageStream = null;
    _posterImageListener = null;
    if (_hasLocalFile) {
      unawaited(_probeLocalVideoDimensions(_localPath!));
      return;
    }
    if (_hasUsefulPosterDimensions || url.isEmpty) return;

    final stream = NetworkImage(url).resolve(const ImageConfiguration());
    late final ImageStreamListener listener;
    var attached = true;
    void detach() {
      if (!attached) return;
      attached = false;
      stream.removeListener(listener);
      if (identical(_posterImageStream, stream)) {
        _posterImageStream = null;
        _posterImageListener = null;
      }
    }

    listener = ImageStreamListener(
      (ImageInfo info, bool synchronousCall) {
        detach();
        final width = info.image.width;
        final height = info.image.height;
        if (_hasLocalFile) {
          // A cached/downloaded source outranks poster pixels, which may be
          // a sender-selected or cropped frame.
          unawaited(_probeLocalVideoDimensions(_localPath!));
          return;
        }
        if (!ZenoraMediaAspectRatio.hasUsefulPosterDimensions(
          width: width,
          height: height,
        )) return;
        if (!mounted || generation != _dimensionProbeGeneration) return;
        if (_posterWidth != width || _posterHeight != height) {
          // The displayed poster is the most reliable display-orientation
          // fallback for older API rows whose media dimensions are absent or
          // describe the encoded track before its rotation is applied.
          setState(() {
            _posterWidth = width;
            _posterHeight = height;
          });
        }
      },
      onError: (Object error, StackTrace? stackTrace) {
        detach();
        if (_hasLocalFile) {
          unawaited(_probeLocalVideoDimensions(_localPath!));
        }
      },
    );
    _posterImageStream = stream;
    _posterImageListener = listener;
    stream.addListener(listener);
  }

  Future<void> _probeLocalVideoDimensions(String filePath) async {
    if (!File(filePath).existsSync()) return;
    if (_localDimensionProbeInProgress) {
      _pendingLocalDimensionProbePath = filePath;
      return;
    }

    _localDimensionProbeInProgress = true;
    var nextPath = filePath;
    try {
      while (nextPath.isNotEmpty) {
        final activePath = nextPath;
        _pendingLocalDimensionProbePath = null;
        final generation = _dimensionProbeGeneration;
        VideoPlayerController? controller;
        try {
          controller = VideoPlayerController.file(File(activePath));
          await controller.initialize().timeout(const Duration(seconds: 8));
          final value = controller.value;
          final dimensions = ZenoraMediaAspectRatio.orientedDimensions(
            width: value.size.width,
            height: value.size.height,
            rotationCorrection: value.rotationCorrection,
          );
          if (mounted &&
              generation == _dimensionProbeGeneration &&
              activePath == _localPath &&
              ZenoraMediaAspectRatio.hasValidDimensions(
                width: dimensions.width,
                height: dimensions.height,
              )) {
            setState(() {
              _posterWidth = dimensions.width;
              _posterHeight = dimensions.height;
            });
          }
        } catch (error) {
          debugPrint('Zenora local video dimension probe skipped: $error');
        } finally {
          if (controller != null) {
            try {
              await controller.dispose();
            } catch (_) {}
          }
        }
        nextPath = _pendingLocalDimensionProbePath ?? '';
      }
    } finally {
      _localDimensionProbeInProgress = false;
      final pendingPath = _pendingLocalDimensionProbePath;
      _pendingLocalDimensionProbePath = null;
      if (pendingPath != null && pendingPath != _localPath) {
        unawaited(_probeLocalVideoDimensions(pendingPath));
      }
    }
  }

  @override
  void dispose() {
    _dimensionProbeGeneration++;
    final stream = _posterImageStream;
    final listener = _posterImageListener;
    if (stream != null && listener != null) stream.removeListener(listener);
    _posterImageStream = null;
    _posterImageListener = null;
    super.dispose();
  }

  void _scheduleAutoDownload() {
    if (!widget.autoDownloadEligible || widget.content.isUploading ||
        widget.content.uploadFailed || _hasLocalFile || _downloadUrl.isEmpty) return;
    var downloadStarted = false;
    unawaited(ZenoraAutoDownloadCoordinator.instance.schedule(
      cacheKey: _cacheKey,
      mediaType: 'video',
      sizeBytes: _size,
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
    if (!_hasLocalFile) throw StateError('Automatic video download did not complete.');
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
        _dimensionProbeGeneration++;
        setState(() => _localPath = path);
        unawaited(_probeLocalVideoDimensions(path));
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
      _dimensionProbeGeneration++;
      setState(() {
        _localPath = path;
        _downloading = false;
        _failed = false;
        _progress = null;
      });
      unawaited(_probeLocalVideoDimensions(path));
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
    final local = _hasLocalFile;
    final ratio = ZenoraMediaAspectRatio.fromDimensions(
      width: _posterWidth ?? widget.content.videoWidth ?? 0,
      height: _posterHeight ?? widget.content.videoHeight ?? 0,
      fallback: 16 / 9,
    );
    final mediaSize = ZenoraMediaBubbleLayout.fromViewport(
      viewportWidth: MediaQuery.sizeOf(context).width,
      widthFraction: .72,
      minWidth: 190,
      maxWidth: 320,
      aspectRatio: ratio,
    );
    final durationText = _formatDuration(_duration);
    final sizeText = _formatSize(_size);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: mediaSize.width,
          height: mediaSize.height,
          child: Material(
            color: const Color(0xFF202127),
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _openViewer,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_thumbnailUrl.isNotEmpty)
                    ZenoraMediaPreviewEffect.motion(
                      enabled: ZenoraMediaPreviewPolicy.shouldBlurImage(
                        previewUrl: _thumbnailUrl,
                        // This bubble always renders a static poster; the full
                        // video is opened in the viewer, not inline here.
                        fullMediaVisible: false,
                      ),
                      child: ZenoraCachedMediaPreview(
                        url: _thumbnailUrl,
                        cacheKey: '${_cacheKey}-viewer-poster',
                        fit: BoxFit.contain,
                        errorPlaceholder:
                            const ColoredBox(color: Color(0xFF24262C)),
                      ),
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
                            child: ZenoraTelegramMediaActionIcon(
                              icon: widget.content.isUploading || _downloading
                                  ? ZenoraTelegramMediaActionType.cancel
                                  : widget.content.uploadFailed || _failed
                                      ? ZenoraTelegramMediaActionType.retry
                                      : local
                                          ? ZenoraTelegramMediaActionType.play
                                          : ZenoraTelegramMediaActionType.download,
                              size: 58,
                              glyphSize: 32,
                              showProgress: widget.content.isUploading || _downloading,
                              progress: widget.content.isUploading
                                  ? (widget.content.uploadProgress > 0 ? widget.content.uploadProgress : null)
                                  : _progress,
                              strokeWidth: 2.8,
                              trackColor: Colors.white24,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (durationText.isNotEmpty)
                    Positioned(left: 9, bottom: 9, child: _VideoBadge(text: durationText)),
                  if (sizeText.isNotEmpty)
                    Positioned(left: 9, top: 9, child: _VideoBadge(text: sizeText)),
                  if (_failed)
                    const Positioned(
                      right: 9,
                      top: 9,
                      child: Icon(Icons.error_outline, color: Colors.white, size: 19),
                    ),
                ],
              ),
            ),
          ),
        ),
        if ((widget.content.caption ?? '').trim().isNotEmpty)
          SizedBox(
            width: mediaSize.width,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
              child: Text(
                widget.content.caption!,
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
            ),
          ),
      ],
    );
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
