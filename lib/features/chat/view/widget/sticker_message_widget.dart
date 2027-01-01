import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:video_player/video_player.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:telware_cross_platform/features/chat/utils/sticker_media_utils.dart';
import 'package:telware_cross_platform/features/chat/view/widget/download_widget.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:telware_cross_platform/core/services/zenora_animated_media_playback_pool.dart';

class StickerMessageWidget extends StatefulWidget {
  final String? filePath;
  final String stickerName;
  final String? url;
  final String? previewUrl;
  final String messageKey;
  final void Function(String?) onDownloadTap;
  final VoidCallback? onOpenPack;

  const StickerMessageWidget({
    super.key,
    this.filePath,
    required this.onDownloadTap,
    this.url,
    this.previewUrl,
    this.messageKey = '',
    required this.stickerName,
    this.onOpenPack,
  });

  @override
  State<StickerMessageWidget> createState() => _StickerMessageWidgetState();
}

class _StickerMessageWidgetState extends State<StickerMessageWidget> {
  String? _filePath;
  bool _isDownloading = false;
  bool _stickerCompositionReady = false;
  bool _isVisible = false;
  double _visibleFraction = 0;
  Timer? _visibilityTimer;

  String? _existingPath(String? path) {
    if (path == null || path.isEmpty) return null;
    return File(path).existsSync() ? path : null;
  }

  @override
  void initState() {
    super.initState();
    _filePath = _existingPath(widget.filePath);
  }

  @override
  void didUpdateWidget(covariant StickerMessageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath || oldWidget.url != widget.url) {
      _filePath = _existingPath(widget.filePath);
      _stickerCompositionReady = false;
      if (_isVisible && _filePath == null && widget.url?.isNotEmpty == true) {
        _scheduleAutomaticDownload();
      }
    }
  }

  void _handleVisibilityChanged(VisibilityInfo info) {
    _visibleFraction = info.visibleFraction;
    if (_visibleFraction >= 0.5) {
      if (_isVisible || _visibilityTimer != null) return;
      _visibilityTimer = Timer(const Duration(milliseconds: 220), () {
        _visibilityTimer = null;
        if (!mounted || _visibleFraction < 0.5 || _isVisible) return;
        setState(() => _isVisible = true);
        if (_filePath == null && widget.url?.trim().isNotEmpty == true) {
          _scheduleAutomaticDownload();
        }
      });
      return;
    }
    _visibilityTimer?.cancel();
    _visibilityTimer = null;
    if (_isVisible) setState(() => _isVisible = false);
  }

  void _scheduleAutomaticDownload() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isVisible && _filePath == null && !_isDownloading) {
        unawaited(_downloadSticker());
      }
    });
  }

  Future<void> _downloadSticker() async {
    if (_isDownloading || widget.url?.trim().isNotEmpty != true) return;

    setState(() {
      _isDownloading = true;
    });

    try {
      final path = await downloadAndSaveStickerFile(
        widget.url,
        widget.stickerName,
      );
      if (!mounted) return;

      if (path != null && File(path).existsSync()) {
        setState(() {
          _filePath = path;
          _isDownloading = false;
        });
        widget.onDownloadTap(path);
      } else {
        setState(() {
          _isDownloading = false;
        });
      }
    } catch (error) {
      debugPrint('Automatic sticker download failed: $error');
      if (mounted) {
        setState(() {
          _isDownloading = false;
        });
      }
    }
  }

  Widget _buildDownloadControl() {
    return SizedBox(
      width: 200,
      height: 200,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (!_isDownloading)
            Center(
              child: DownloadWidget(
                onTap: (path) {
                  if (path != null && File(path).existsSync()) {
                    setState(() {
                      _filePath = path;
                    });
                  }
                  widget.onDownloadTap(path);
                },
                url: widget.url,
                fileName: widget.stickerName,
                color: Colors.white,
                downloadOverride: downloadAndSaveStickerFile,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSticker(BuildContext context, String path) {
    final extension = stickerExtensionFromPath(path);

    if (extension == 'webm') {
      return _StickerWebmPlayer(filePath: path, previewUrl: widget.previewUrl ?? '', isVisible: _isVisible);
    }

    if (extension == 'tgs') {
      return Lottie.file(
        File(path),
        width: 200,
        height: 200,
        fit: BoxFit.contain,
        animate: _isVisible,
        decoder: LottieComposition.decodeGZip,
        onLoaded: (_) {
          if (mounted && !_stickerCompositionReady) {
            setState(() => _stickerCompositionReady = true);
          }
        },
      );
    }

    if (extension == 'json') {
      return Lottie.file(
        File(path),
        width: 200,
        height: 200,
        fit: BoxFit.contain,
        animate: _isVisible,
        onLoaded: (_) {
          if (mounted && !_stickerCompositionReady) {
            setState(() => _stickerCompositionReady = true);
          }
        },
      );
    }

    // Flutter's image codec renders static raster stickers and animates
    // supported GIF/WebP payloads without routing them through Lottie.
    return Image.file(
      File(path),
      width: 200,
      height: 200,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      cacheWidth: (200 * MediaQuery.devicePixelRatioOf(context)).round().clamp(200, 800).toInt(),
      cacheHeight: (200 * MediaQuery.devicePixelRatioOf(context)).round().clamp(200, 800).toInt(),
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (frame == null && !wasSynchronouslyLoaded) {
          return const SizedBox(width: 200, height: 200);
        }
        return child;
      },
      errorBuilder: (context, error, stackTrace) {
        debugPrint('Sticker image decode failed: $error');
        return const SizedBox(
          width: 200,
          height: 200,
          child: Center(child: Icon(Icons.broken_image_outlined)),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final path = _existingPath(_filePath ?? widget.filePath);
    final visibilityId = widget.messageKey.trim().isNotEmpty
        ? widget.messageKey.trim()
        : '${widget.stickerName}:${widget.url ?? ''}:${widget.filePath ?? ''}';

    return VisibilityDetector(
      key: Key('sticker-message-$visibilityId'),
      onVisibilityChanged: _handleVisibilityChanged,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: path == null
            ? _buildDownloadControl()
            : GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onOpenPack,
                child: _buildSticker(context, path),
              ),
      ),
    );
  }

  @override
  void dispose() {
    _visibilityTimer?.cancel();
    _visibilityTimer = null;
    super.dispose();
  }
}


/// A silent, looping WebM renderer for Telegram-style animated stickers.
/// FVP is registered as the Android video_player backend in main.dart; it
/// preserves the VP8/VP9 alpha channel that Android's standard ExoPlayer
/// texture path drops.
class _StickerWebmPlayer extends StatefulWidget {
  final String filePath;
  final String previewUrl;
  final bool isVisible;

  const _StickerWebmPlayer({required this.filePath, required this.previewUrl, required this.isVisible});

  @override
  State<_StickerWebmPlayer> createState() => _StickerWebmPlayerState();
}

class _StickerWebmPlayerState extends State<_StickerWebmPlayer> {
  VideoPlayerController? _controller;
  bool _isReady = false;
  bool _hasError = false;
  bool _hasDecoderSlot = false;
  bool _initializing = false;
  bool _restartAfterInitialization = false;

  @override
  void initState() {
    super.initState();
    if (widget.isVisible) unawaited(_initialize());
  }

  @override
  void didUpdateWidget(covariant _StickerWebmPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath || oldWidget.isVisible != widget.isVisible) {
      if (widget.isVisible && _initializing) _restartAfterInitialization = true;
      if (!widget.isVisible || oldWidget.filePath != widget.filePath) {
        if (_initializing && widget.isVisible) _restartAfterInitialization = true;
        unawaited(_disposeController());
      }
      if (widget.isVisible && !_initializing) unawaited(_initialize());
    }
  }

  Future<void> _initialize() async {
    if (!mounted || !widget.isVisible || _controller != null) return;
    if (_initializing) {
      _restartAfterInitialization = true;
      return;
    }
    _initializing = true;
    _isReady = false;
    _hasError = false;
    VideoPlayerController? next;
    try {
      final acquired = await ZenoraAnimatedMediaPlaybackPool.acquire(this);
      if (!acquired) return;
      _hasDecoderSlot = true;
      if (!mounted || !widget.isVisible) {
        _releaseDecoderSlot();
        return;
      }

      next = VideoPlayerController.file(File(widget.filePath));
      _controller = next;
      await next.initialize();
      if (!mounted || !widget.isVisible || !identical(_controller, next)) {
        await next.dispose();
        if (identical(_controller, next)) _controller = null;
        return;
      }

      await next.setLooping(true);
      await next.setVolume(0);
      await next.play();

      if (!mounted || !widget.isVisible || !identical(_controller, next)) {
        await next.dispose();
        if (identical(_controller, next)) _controller = null;
        return;
      }
      setState(() => _isReady = true);
    } catch (error) {
      debugPrint('Animated WebM sticker initialization failed: $error');
      if (mounted && widget.isVisible) setState(() => _hasError = true);
      await next?.dispose();
      if (identical(_controller, next)) _controller = null;
    } finally {
      _initializing = false;
      if (_controller == null) _releaseDecoderSlot();
      if (_restartAfterInitialization) {
        _restartAfterInitialization = false;
        if (mounted && widget.isVisible) unawaited(_initialize());
      }
    }
  }

  void _releaseDecoderSlot() {
    if (!_hasDecoderSlot) return;
    _hasDecoderSlot = false;
    ZenoraAnimatedMediaPlaybackPool.release(this);
  }

  Future<void> _disposeController() async {
    ZenoraAnimatedMediaPlaybackPool.cancel(this);
    final current = _controller;
    _controller = null;
    _isReady = false;
    _releaseDecoderSlot();
    if (current != null) await current.dispose();
  }

  @override
  void dispose() {
    unawaited(_disposeController());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (_hasError) {
      return const SizedBox(
        width: 200,
        height: 200,
        child: Center(child: Icon(Icons.broken_image_outlined)),
      );
    }
    if (!_isReady || controller == null || !controller.value.isInitialized) {
      return const SizedBox(width: 200, height: 200);
    }

    final ratio = controller.value.aspectRatio;
    return SizedBox(
      width: 200,
      height: 200,
      child: Center(
        child: AspectRatio(
          aspectRatio: ratio.isFinite && ratio > 0 ? ratio : 1,
          child: VideoPlayer(controller),
        ),
      ),
    );
  }
}
