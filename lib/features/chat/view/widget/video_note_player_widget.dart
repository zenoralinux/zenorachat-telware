import 'dart:async';
import 'dart:io';
import 'dart:ui' show FontFeature;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:video_player/video_player.dart';

/// Native circular playback surface for Zenora Video Notes only.
/// Other video/GIF/sticker widgets are deliberately untouched.
class VideoNotePlayerWidget extends StatefulWidget {
  final String? filePath;
  final String? fileName;
  final String? downloadUrl;
  final String? thumbnailUrl;
  final int? duration;
  final String? caption;
  final void Function(String?) onDownloadTap;

  const VideoNotePlayerWidget({
    super.key,
    this.filePath,
    this.fileName,
    this.downloadUrl,
    this.thumbnailUrl,
    this.duration,
    this.caption,
    required this.onDownloadTap,
  });

  @override
  State<VideoNotePlayerWidget> createState() => _VideoNotePlayerWidgetState();
}

class _VideoNotePlayerWidgetState extends State<VideoNotePlayerWidget> {
  static const double _diameter = 192;
  VideoPlayerController? _controller;
  CancelToken? _downloadCancelToken;
  bool _isDownloading = false;
  bool _isInitializing = false;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _errorMessage;
  bool _handledEnd = false;

  @override
  void initState() {
    super.initState();
    unawaited(_initializeLocalFile(widget.filePath));
  }

  @override
  void didUpdateWidget(covariant VideoNotePlayerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      unawaited(_initializeLocalFile(widget.filePath));
    }
  }

  Future<void> _initializeLocalFile(String? filePath) async {
    final previous = _controller;
    _controller = null;
    previous?.removeListener(_handlePlayerChanged);
    await previous?.dispose();

    if (filePath == null || filePath.trim().isEmpty) {
      if (mounted) {
        setState(() {
          _isInitializing = false;
          _errorMessage = null;
        });
      }
      return;
    }
    final file = File(filePath);
    if (!await file.exists() || await file.length() <= 0) {
      if (mounted) {
        setState(() {
          _isInitializing = false;
          _errorMessage = null;
        });
      }
      return;
    }

    if (mounted) setState(() => _isInitializing = true);
    final controller = VideoPlayerController.file(file);
    try {
      await controller.initialize();
      await controller.setLooping(false);
      await controller.setVolume(1);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      _controller = controller;
      controller.addListener(_handlePlayerChanged);
      setState(() {
        _isInitializing = false;
        _errorMessage = null;
        _handledEnd = false;
      });
    } catch (_) {
      await controller.dispose();
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _errorMessage = 'ویدیو قابل پخش نیست';
      });
    }
  }

  void _handlePlayerChanged() {
    final controller = _controller;
    if (!mounted || controller == null) return;
    final value = controller.value;
    if (value.hasError) {
      setState(() => _errorMessage = 'خطا در پخش ویدیو');
      return;
    }
    if (value.isCompleted && !_handledEnd) {
      _handledEnd = true;
      unawaited(controller.seekTo(Duration.zero));
    } else if (!value.isCompleted) {
      _handledEnd = false;
    }
    setState(() {});
  }

  Future<void> _downloadVideoNote() async {
    final url = (widget.downloadUrl ?? '').trim();
    if (url.isEmpty) {
      setState(() => _errorMessage = 'مسیر دانلود ویدیو موجود نیست');
      return;
    }
    final token = CancelToken();
    setState(() {
      _isDownloading = true;
      _receivedBytes = 0;
      _totalBytes = 0;
      _errorMessage = null;
    });
    _downloadCancelToken = token;

    try {
      final savedPath = await downloadAndCacheVideoNote(
        url: url,
        originalFileName: widget.fileName,
        cancelToken: token,
        onReceiveProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _receivedBytes = received;
            _totalBytes = total;
          });
        },
      );
      if (!mounted || token.isCancelled) return;
      if (savedPath == null || savedPath.isEmpty) {
        throw StateError('The video message was not saved.');
      }
      widget.onDownloadTap(savedPath);
      await _initializeLocalFile(savedPath);
    } on DioException catch (error) {
      if (!token.isCancelled && mounted) {
        setState(() {
          _errorMessage = error.response?.statusCode == 404
              ? 'فایل ویدیو پیدا نشد'
              : 'دانلود ناموفق بود؛ دوباره تلاش کنید';
        });
      }
    } catch (_) {
      if (!token.isCancelled && mounted) {
        setState(() => _errorMessage = 'دانلود ناموفق بود؛ دوباره تلاش کنید');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _downloadCancelToken = null;
          _receivedBytes = 0;
          _totalBytes = 0;
        });
      }
    }
  }

  void _cancelDownload() {
    _downloadCancelToken?.cancel('Video Note download cancelled by user.');
  }

  Future<void> _handleSurfaceTap() async {
    if (_isDownloading) {
      _cancelDownload();
      return;
    }
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      await _downloadVideoNote();
      return;
    }
    if (controller.value.isPlaying) {
      await controller.pause();
    } else {
      if (controller.value.isCompleted) {
        await controller.seekTo(Duration.zero);
      }
      await controller.play();
    }
  }

  String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds =
        duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) {
      return hours.toString().padLeft(2, '0') + ':' + minutes + ':' + seconds;
    }
    return minutes + ':' + seconds;
  }

  double get _downloadProgress {
    if (_totalBytes <= 0) return 0;
    return (_receivedBytes / _totalBytes).clamp(0.0, 1.0).toDouble();
  }

  double get _playbackProgress {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return 0;
    final total = controller.value.duration.inMilliseconds;
    if (total <= 0) return 0;
    return (controller.value.position.inMilliseconds / total).clamp(0.0, 1.0).toDouble();
  }

  Duration get _visibleDuration {
    final controller = _controller;
    if (controller != null && controller.value.isInitialized) {
      return controller.value.isPlaying
          ? controller.value.position
          : controller.value.duration;
    }
    return Duration(seconds: widget.duration ?? 0);
  }

  @override
  void dispose() {
    _downloadCancelToken?.cancel('Video Note widget disposed.');
    _controller?.removeListener(_handlePlayerChanged);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final isReady = controller != null && controller.value.isInitialized;
    final isPlaying = isReady && controller.value.isPlaying;
    final durationText = _formatDuration(_visibleDuration);
    final progress = _isDownloading ? _downloadProgress : _playbackProgress;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          onTap: _handleSurfaceTap,
          child: SizedBox(
            width: _diameter,
            height: _diameter,
            child: ClipOval(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (isReady)
                    FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(
                        width: controller.value.size.width,
                        height: controller.value.size.height,
                        child: VideoPlayer(controller),
                      ),
                    )
                  else if ((widget.thumbnailUrl ?? '').isNotEmpty)
                    Image.network(
                      widget.thumbnailUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const _VideoNoteBackdrop(),
                    )
                  else
                    const _VideoNoteBackdrop(),
                  if (_isDownloading || _isInitializing)
                    Container(color: Colors.black.withOpacity(0.28)),
                  if (_isDownloading)
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 66,
                            height: 66,
                            child: CircularProgressIndicator(
                              value: _totalBytes > 0 ? _downloadProgress : null,
                              strokeWidth: 3.5,
                              color: Colors.white,
                              backgroundColor: Colors.white24,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'در حال دانلود',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          const Text(
                            'برای لغو لمس کنید',
                            style: TextStyle(color: Colors.white70, fontSize: 9),
                          ),
                        ],
                      ),
                    )
                  else if (_isInitializing)
                    const Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    )
                  else if (!isReady)
                    _CenterActionIcon(
                      icon: _errorMessage == null
                          ? Icons.download_rounded
                          : Icons.refresh_rounded,
                    )
                  else if (!isPlaying)
                    const _CenterActionIcon(icon: Icons.play_arrow_rounded),
                  if (_errorMessage != null && !_isDownloading)
                    Positioned(
                      top: 0,
                      left: 12,
                      right: 12,
                      child: Text(
                        _errorMessage!,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          shadows: [Shadow(blurRadius: 5, color: Colors.black)],
                        ),
                      ),
                    ),
                  if (isReady || _isDownloading)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: _VideoNoteRingPainter(
                            progress: progress,
                            isIndeterminate: _isDownloading && _totalBytes <= 0,
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 11,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.58),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          child: Text(
                            durationText,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if ((widget.caption ?? '').trim().isNotEmpty) ...[
          const SizedBox(height: 7),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _diameter),
            child: Text(
              widget.caption!,
              style: const TextStyle(fontSize: 13, color: Colors.white),
            ),
          ),
        ],
      ],
    );
  }
}

class _CenterActionIcon extends StatelessWidget {
  const _CenterActionIcon({required this.icon});
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.black.withOpacity(0.48),
          border: Border.all(color: Colors.white54, width: 1),
        ),
        child: Icon(icon, size: 31, color: Colors.white),
      ),
    );
  }
}

class _VideoNoteBackdrop extends StatelessWidget {
  const _VideoNoteBackdrop();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          colors: [Color(0xFF465365), Color(0xFF171B22)],
          radius: 1.1,
        ),
      ),
    );
  }
}

class _VideoNoteRingPainter extends CustomPainter {
  const _VideoNoteRingPainter({
    required this.progress,
    required this.isIndeterminate,
  });
  final double progress;
  final bool isIndeterminate;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2 - 3;
    final bounds = Rect.fromCircle(center: center, radius: radius);
    final track = Paint()
      ..color = Colors.white.withOpacity(0.44)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    final foreground = Paint()
      ..color = const Color(0xFF9BE2FF)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.2;
    canvas.drawCircle(center, radius, track);
    if (isIndeterminate) {
      canvas.drawArc(bounds, -1.3, 1.55, false, foreground);
    } else {
      canvas.drawArc(
        bounds,
        -1.57079632679,
        6.28318530718 * progress.clamp(0.0, 1.0).toDouble(),
        false,
        foreground,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _VideoNoteRingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.isIndeterminate != isIndeterminate;
  }
}
