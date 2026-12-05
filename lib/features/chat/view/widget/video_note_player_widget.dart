import 'dart:async';
import 'dart:io';
import 'dart:ui' show FontFeature;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:video_player/video_player.dart';

/// Native circular playback surface for Zenora Video Notes only.
/// Regular videos, GIFs and stickers deliberately keep their own widgets.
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
  static const Duration _seekStep = Duration(seconds: 5);

  VideoPlayerController? _controller;
  CancelToken? _downloadCancelToken;
  bool _isDownloading = false;
  bool _isInitializing = false;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _errorMessage;
  String? _loadedFilePath;
  int _initializationGeneration = 0;
  bool _handledEnd = false;
  Offset? _lastDoubleTapPosition;

  @override
  void initState() {
    super.initState();
    unawaited(_initializeLocalFile(widget.filePath));
  }

  @override
  void didUpdateWidget(covariant VideoNotePlayerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath &&
        widget.filePath != _loadedFilePath) {
      unawaited(_initializeLocalFile(widget.filePath));
    }
  }

  Future<bool> _initializeLocalFile(
    String? filePath, {
    bool autoPlay = false,
  }) async {
    final generation = ++_initializationGeneration;
    final previous = _controller;
    _controller = null;
    _loadedFilePath = null;
    previous?.removeListener(_handlePlayerChanged);
    await previous?.dispose();

    final normalizedPath = (filePath ?? '').trim();
    if (normalizedPath.isEmpty) {
      if (mounted && generation == _initializationGeneration) {
        setState(() {
          _isInitializing = false;
          _errorMessage = null;
        });
      }
      return false;
    }

    final file = File(normalizedPath);
    if (!await file.exists() || await file.length() <= 0) {
      if (mounted && generation == _initializationGeneration) {
        setState(() {
          _isInitializing = false;
          _errorMessage = null;
        });
      }
      return false;
    }

    if (mounted) {
      setState(() {
        _isInitializing = true;
        _errorMessage = null;
      });
    }

    final controller = VideoPlayerController.file(file);
    try {
      await controller.initialize();
      await controller.setLooping(false);
      await controller.setVolume(1);

      if (!mounted || generation != _initializationGeneration) {
        await controller.dispose();
        return false;
      }

      _controller = controller;
      _loadedFilePath = file.path;
      controller.addListener(_handlePlayerChanged);
      setState(() {
        _isInitializing = false;
        _errorMessage = null;
        _handledEnd = false;
      });

      if (autoPlay) {
        await controller.play();
      }
      return true;
    } catch (error) {
      await controller.dispose();
      if (!mounted || generation != _initializationGeneration) return false;
      setState(() {
        _isInitializing = false;
        _errorMessage = 'ویدیو قابل پخش نیست';
      });
      return false;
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
      unawaited(_rewindCompletedVideo(controller));
    } else if (!value.isCompleted) {
      _handledEnd = false;
    }
    setState(() {});
  }

  Future<void> _rewindCompletedVideo(VideoPlayerController controller) async {
    try {
      await controller.seekTo(Duration.zero);
    } catch (_) {
      // The completed frame can disappear while a message is being recycled.
    }
    if (mounted && identical(controller, _controller)) {
      setState(() => _handledEnd = false);
    }
  }

  Future<void> _downloadVideoNote({bool playAfterDownload = true}) async {
    final url = (widget.downloadUrl ?? '').trim();
    if (url.isEmpty) {
      if (mounted) {
        setState(() => _errorMessage = 'مسیر دانلود ویدیو موجود نیست');
      }
      return;
    }
    if (_isDownloading || _isInitializing) return;

    final token = CancelToken();
    _downloadCancelToken = token;
    setState(() {
      _isDownloading = true;
      _receivedBytes = 0;
      _totalBytes = 0;
      _errorMessage = null;
    });

    try {
      final savedPath = await downloadAndCacheVideoNote(
        url: url,
        originalFileName: widget.fileName,
        cancelToken: token,
        onReceiveProgress: (received, total) {
          if (!mounted || token.isCancelled) return;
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

      // Download and playback are one user action: start playback as soon as
      // the verified file has been initialized, without requiring a second tap.
      final initialized = await _initializeLocalFile(
        savedPath,
        autoPlay: playAfterDownload,
      );
      if (!initialized) {
        throw StateError('The downloaded video could not be initialized.');
      }
      widget.onDownloadTap(savedPath);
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
      if (mounted && identical(_downloadCancelToken, token)) {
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
    if (_isInitializing) return;

    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      final localPath = (widget.filePath ?? '').trim();
      if (localPath.isNotEmpty) {
        final initialized = await _initializeLocalFile(
          localPath,
          autoPlay: true,
        );
        if (!initialized && mounted) {
          await _downloadVideoNote();
        }
      } else {
        await _downloadVideoNote();
      }
      return;
    }

    if (controller.value.isPlaying) {
      await controller.pause();
    } else {
      if (controller.value.isCompleted) {
        await controller.seekTo(Duration.zero);
      }
      _handledEnd = false;
      await controller.play();
    }
  }

  void _handleDoubleTapDown(TapDownDetails details) {
    _lastDoubleTapPosition = details.localPosition;
  }

  Future<void> _handleDoubleTap() async {
    final controller = _controller;
    final position = _lastDoubleTapPosition;
    if (controller == null ||
        !controller.value.isInitialized ||
        position == null ||
        _isDownloading) {
      return;
    }

    final direction = position.dx < _diameter / 2 ? -1 : 1;
    final target = controller.value.position + _seekStep * direction;
    final duration = controller.value.duration;
    final clamped = target < Duration.zero
        ? Duration.zero
        : target > duration
            ? duration
            : target;
    await controller.seekTo(clamped);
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
    return (controller.value.position.inMilliseconds / total)
        .clamp(0.0, 1.0)
        .toDouble();
  }

  Duration get _visibleDuration {
    final controller = _controller;
    if (controller != null && controller.value.isInitialized) {
      final position = controller.value.position;
      return position > Duration.zero ? position : controller.value.duration;
    }
    return Duration(seconds: widget.duration ?? 0);
  }

  @override
  void dispose() {
    _initializationGeneration++;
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
    final isBuffering = isReady && controller.value.isBuffering;
    final durationText = _formatDuration(_visibleDuration);

    final IconData centerIcon = _errorMessage != null
        ? Icons.refresh_rounded
        : isReady
            ? Icons.play_arrow_rounded
            : Icons.download_rounded;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          onTap: _handleSurfaceTap,
          onDoubleTapDown: _handleDoubleTapDown,
          onDoubleTap: _handleDoubleTap,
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
                  if (_isDownloading || _isInitializing || isBuffering)
                    Container(color: Colors.black.withOpacity(0.24)),
                  if (_isDownloading)
                    _CenterActionIcon(
                      icon: Icons.close_rounded,
                      showDownloadProgress: true,
                      progress: _downloadProgress,
                      indeterminate: _totalBytes <= 0,
                    )
                  else if (_isInitializing || isBuffering)
                    const _CenterActionIcon(
                      icon: Icons.play_arrow_rounded,
                      showBusyIndicator: true,
                    )
                  else if (!isReady)
                    _CenterActionIcon(icon: centerIcon)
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
                  if (isReady && !_isDownloading)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: _VideoNoteRingPainter(
                            progress: _playbackProgress,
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
  const _CenterActionIcon({
    required this.icon,
    this.showDownloadProgress = false,
    this.progress = 0,
    this.indeterminate = false,
    this.showBusyIndicator = false,
  });

  final IconData icon;
  final bool showDownloadProgress;
  final double progress;
  final bool indeterminate;
  final bool showBusyIndicator;

  @override
  Widget build(BuildContext context) {
    final button = Container(
      key: const ValueKey<String>('video-note-center-action'),
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.black.withOpacity(0.48),
        border: Border.all(color: Colors.white54, width: 1),
      ),
      child: Center(
        child: showBusyIndicator
            ? const SizedBox(
                width: 25,
                height: 25,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Colors.white,
                ),
              )
            : Icon(icon, size: 31, color: Colors.white),
      ),
    );

    if (!showDownloadProgress) {
      return Center(child: button);
    }

    // One shared center and one fixed 64px box keep the download ring aligned
    // around the exact same 56px action button in determinate and busy states.
    return Center(
      child: SizedBox(
        width: 64,
        height: 64,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox(
              width: 64,
              height: 64,
              child: CircularProgressIndicator(
                value: indeterminate ? null : progress,
                strokeWidth: 3.2,
                color: Colors.white,
                backgroundColor: Colors.white24,
              ),
            ),
            button,
          ],
        ),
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
  const _VideoNoteRingPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2 - 3;
    final bounds = Rect.fromCircle(center: center, radius: radius);
    final track = Paint()
      ..color = Colors.white.withOpacity(0.32)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8;
    final foreground = Paint()
      ..color = const Color(0xFF9BE2FF)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.2;

    canvas.drawCircle(center, radius, track);
    canvas.drawArc(
      bounds,
      -1.57079632679,
      6.28318530718 * progress.clamp(0.0, 1.0).toDouble(),
      false,
      foreground,
    );
  }

  @override
  bool shouldRepaint(covariant _VideoNoteRingPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
