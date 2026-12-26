import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:video_player/video_player.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:telware_cross_platform/features/chat/utils/sticker_media_utils.dart';
import 'package:telware_cross_platform/features/chat/view/widget/download_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_alpha_skeleton.dart';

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
  bool _stickerCompositionReady = false;
  String? _previewPath;
  int _previewGeneration = 0;

  String get _effectivePreviewUrl {
    final supplied = (widget.previewUrl ?? '').trim();
    if (supplied.isNotEmpty) return supplied;
    final rawUrl = (widget.url ?? '').trim();
    if (rawUrl.toLowerCase().split('?').first.endsWith('.webp')) {
      return rawUrl;
    }
    return stickerPreviewUrlFromMediaUrl(rawUrl);
  }

  Widget _skeleton() => StickerAlphaSkeleton(
        previewUrl: _effectivePreviewUrl,
        previewPath: _previewPath,
      );

  Future<void> _restoreCachedPreview() async {
    final generation = ++_previewGeneration;
    final url = _effectivePreviewUrl;
    if (url.isEmpty) return;
    try {
      var path = await findCachedStickerFile(url, widget.stickerName);
      if (path == null) {
        // Persist the alpha poster too; a future bubble can then render its
        // real silhouette even when the network is unavailable.
        path = await downloadAndSaveStickerFile(url, widget.stickerName);
      }
      if (!mounted || generation != _previewGeneration || path == _previewPath) return;
      if (path != null && File(path).existsSync()) {
        setState(() => _previewPath = path);
      }
    } catch (error) {
      debugPrint('Sticker bubble preview cache lookup failed: $error');
    }
  }

  String? _existingPath(String? path) {
    if (path == null || path.isEmpty) return null;
    return File(path).existsSync() ? path : null;
  }

  @override
  void initState() {
    super.initState();
    _filePath = _existingPath(widget.filePath);
    unawaited(_restoreCachedPreview());
    if (_filePath == null && widget.url?.isNotEmpty == true) {
      _scheduleAutomaticDownload();
    }
  }

  @override
  void didUpdateWidget(covariant StickerMessageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath ||
        oldWidget.url != widget.url ||
        oldWidget.previewUrl != widget.previewUrl ||
        oldWidget.stickerName != widget.stickerName) {
      _filePath = _existingPath(widget.filePath);
      _previewPath = null;
      _stickerCompositionReady = false;
      unawaited(_restoreCachedPreview());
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
          Positioned.fill(
            child: _skeleton(),
          ),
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
      return _StickerWebmPlayer(
        filePath: path,
        previewUrl: _effectivePreviewUrl,
        previewPath: _previewPath,
      );
    }

    if (extension == 'tgs') {
      return Stack(
        alignment: Alignment.center,
        children: [
          if (!_stickerCompositionReady)
            _skeleton(),
          Lottie.file(
            File(path),
            width: 200,
            height: 200,
            fit: BoxFit.contain,
            decoder: LottieComposition.decodeGZip,
            onLoaded: (_) {
              if (mounted && !_stickerCompositionReady) {
                setState(() => _stickerCompositionReady = true);
              }
            },
          ),
        ],
      );
    }

    if (extension == 'json') {
      return Stack(
        alignment: Alignment.center,
        children: [
          if (!_stickerCompositionReady)
            _skeleton(),
          Lottie.file(
            File(path),
            width: 200,
            height: 200,
            fit: BoxFit.contain,
            onLoaded: (_) {
              if (mounted && !_stickerCompositionReady) {
                setState(() => _stickerCompositionReady = true);
              }
            },
          ),
        ],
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
          return _skeleton();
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
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onOpenPack,
              child: _buildSticker(path),
            ),
    );
  }
}


/// A silent, looping WebM renderer for Telegram-style animated stickers.
/// FVP is registered as the Android video_player backend in main.dart; it
/// preserves the VP8/VP9 alpha channel that Android's standard ExoPlayer
/// texture path drops.
class _StickerWebmPlayer extends StatefulWidget {
  final String filePath;
  final String previewUrl;
  final String? previewPath;

  const _StickerWebmPlayer({
    required this.filePath,
    required this.previewUrl,
    this.previewPath,
  });

  @override
  State<_StickerWebmPlayer> createState() => _StickerWebmPlayerState();
}

class _StickerWebmPlayerState extends State<_StickerWebmPlayer> {
  VideoPlayerController? _controller;
  bool _isReady = false;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  @override
  void didUpdateWidget(covariant _StickerWebmPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      _initialize();
    }
  }

  Future<void> _initialize() async {
    final previous = _controller;
    _controller = null;
    _isReady = false;
    _hasError = false;
    await previous?.dispose();

    if (!mounted) return;

    final next = VideoPlayerController.file(File(widget.filePath));
    _controller = next;

    try {
      await next.initialize();
      if (!mounted || !identical(_controller, next)) {
        await next.dispose();
        return;
      }

      await next.setLooping(true);
      await next.setVolume(0);
      await next.play();

      if (!mounted || !identical(_controller, next)) {
        await next.dispose();
        return;
      }

      setState(() {
        _isReady = true;
      });
    } catch (error) {
      debugPrint('Animated WebM sticker initialization failed: $error');
      if (mounted && identical(_controller, next)) {
        setState(() {
          _hasError = true;
        });
      }
      await next.dispose();
      if (identical(_controller, next)) {
        _controller = null;
      }
    }
  }

  @override
  void dispose() {
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      unawaited(controller.dispose());
    }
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
      return StickerAlphaSkeleton(
        previewUrl: widget.previewUrl,
        previewPath: widget.previewPath,
      );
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
