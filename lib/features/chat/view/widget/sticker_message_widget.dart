import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:telware_cross_platform/features/chat/utils/sticker_media_utils.dart';
import 'package:telware_cross_platform/features/chat/view/widget/download_widget.dart';

class StickerMessageWidget extends StatefulWidget {
  final String? filePath;
  final String stickerName;
  final String? url;
  final String? previewUrl;
  final void Function(String?) onDownloadTap;
  final VoidCallback? onOpenPack;

  const StickerMessageWidget({
    super.key,
    this.filePath,
    required this.onDownloadTap,
    this.url,
    this.previewUrl,
    required this.stickerName,
    this.onOpenPack,
  });

  @override
  State<StickerMessageWidget> createState() => _StickerMessageWidgetState();
}

class _StickerMessageWidgetState extends State<StickerMessageWidget> {
  String? _filePath;
  bool _isDownloading = false;
  bool _isVisible = false;

  String? _existingPath(String? path) {
    if (path == null || path.isEmpty) return null;
    return File(path).existsSync() ? path : null;
  }

  @override
  void initState() {
    super.initState();
    _filePath = _existingPath(widget.filePath);
    if (_filePath == null && widget.url?.isNotEmpty == true) {
      _scheduleAutomaticDownload();
    }
  }

  @override
  void didUpdateWidget(covariant StickerMessageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath || oldWidget.url != widget.url) {
      _filePath = _existingPath(widget.filePath);
      _stickerCompositionReady = false;
      if (_filePath == null && widget.url?.isNotEmpty == true) {
        _scheduleAutomaticDownload();
      }
    }
  }

  void _scheduleAutomaticDownload() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _filePath == null && !_isDownloading) {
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

  Widget _buildSticker(String path) {
    final extension = stickerExtensionFromPath(path);

    if (extension == 'webm') {
      return _StickerWebmPlayer(filePath: path, isVisible: _isVisible);
    }

    if (extension == 'tgs') {
      return Lottie.file(
        File(path),
        width: 200,
        height: 200,
        fit: BoxFit.contain,
        decoder: LottieComposition.decodeGZip,
        animate: _isVisible,
      );
    }

    if (extension == 'json') {
      return Lottie.file(
        File(path),
        width: 200,
        height: 200,
        fit: BoxFit.contain,
        animate: _isVisible,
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

    return ClipRRect(
      borderRadius: BorderRadius.circular(15),
      child: path == null
          ? _buildDownloadControl()
          : VisibilityDetector(
              key: ValueKey<String>(
                'zenora-sticker-visibility-${widget.key ?? widget.stickerName}',
              ),
              onVisibilityChanged: (info) {
                final visible = info.visibleFraction >= 0.5;
                if (mounted && visible != _isVisible) {
                  setState(() => _isVisible = visible);
                }
              },
              child: TickerMode(
                enabled: _isVisible,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onOpenPack,
                  child: _buildSticker(path),
                ),
              ),
            ),
    );
  }
}


/// A silent, looping WebM renderer for Telegram-style animated stickers.
/// A native decoder is created only while the sticker is actually visible.
class _StickerWebmPlayer extends StatefulWidget {
  final String filePath;
  final bool isVisible;

  const _StickerWebmPlayer({
    required this.filePath,
    required this.isVisible,
  });

  @override
  State<_StickerWebmPlayer> createState() => _StickerWebmPlayerState();
}

class _StickerWebmPlayerState extends State<_StickerWebmPlayer> {
  VideoPlayerController? _controller;
  bool _isReady = false;
  bool _hasError = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    if (widget.isVisible) unawaited(_initialize());
  }

  @override
  void didUpdateWidget(covariant _StickerWebmPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      if (widget.isVisible) {
        unawaited(_initialize());
      } else {
        unawaited(_deactivate());
      }
      return;
    }
    if (!oldWidget.isVisible && widget.isVisible) {
      unawaited(_initialize());
    } else if (oldWidget.isVisible && !widget.isVisible) {
      unawaited(_deactivate());
    }
  }

  Future<void> _initialize() async {
    final generation = ++_generation;
    final previous = _controller;
    _controller = null;
    if (mounted) {
      setState(() {
        _isReady = false;
        _hasError = false;
      });
    }
    await previous?.dispose();
    if (!mounted || !widget.isVisible || generation != _generation) return;

    final next = VideoPlayerController.file(File(widget.filePath));
    _controller = next;
    try {
      await next.initialize();
      if (!mounted ||
          !widget.isVisible ||
          generation != _generation ||
          !identical(_controller, next)) {
        await next.dispose();
        return;
      }
      await next.setLooping(true);
      await next.setVolume(0);
      await next.play();
      if (!mounted ||
          !widget.isVisible ||
          generation != _generation ||
          !identical(_controller, next)) {
        await next.dispose();
        return;
      }
      setState(() => _isReady = true);
    } catch (error) {
      debugPrint('Animated WebM sticker initialization failed: $error');
      if (mounted && generation == _generation && identical(_controller, next)) {
        setState(() {
          _controller = null;
          _hasError = true;
          _isReady = false;
        });
      }
      await next.dispose();
    }
  }

  Future<void> _deactivate() async {
    ++_generation;
    final previous = _controller;
    _controller = null;
    if (mounted) {
      setState(() {
        _isReady = false;
        _hasError = false;
      });
    }
    if (previous != null) {
      try {
        await previous.pause();
      } catch (_) {}
      await previous.dispose();
    }
  }

  @override
  void dispose() {
    ++_generation;
    final controller = _controller;
    _controller = null;
    if (controller != null) unawaited(controller.dispose());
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
