import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:telware_cross_platform/features/chat/media_picker/local_media_preview_tile.dart';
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

class _StickerMessageWidgetState extends State<StickerMessageWidget>
    with WidgetsBindingObserver {
  String? _filePath;
  bool _isDownloading = false;
  bool _stickerCompositionReady = false;
  bool _visible = false;
  bool _lottieAnimationActive = false;
  bool _lottieSlotPending = false;
  final Key _visibilityKey = UniqueKey();

  String? _existingPath(String? path) {
    if (path == null || path.isEmpty) return null;
    return File(path).existsSync() ? path : null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _filePath = _existingPath(widget.filePath);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      MediaAnimationCoordinator.setAppActive(true);
      if (_visible) unawaited(_activateLottieAnimation());
    } else {
      MediaAnimationCoordinator.setAppActive(false);
      _deactivateLottieAnimation();
    }
  }

  void _onVisibilityChanged(VisibilityInfo info) {
    final nextVisible = info.visibleFraction >= 0.45;
    if (nextVisible == _visible) return;
    setState(() => _visible = nextVisible);
    if (nextVisible) {
      if (_filePath == null && widget.url?.trim().isNotEmpty == true) {
        _scheduleAutomaticDownload();
      }
      unawaited(_activateLottieAnimation());
    } else {
      _deactivateLottieAnimation();
    }
  }

  Future<void> _activateLottieAnimation() async {
    final path = _filePath;
    if (!_visible || !MediaAnimationCoordinator.appActive || path == null) return;
    final extension = stickerExtensionFromPath(path);
    if (extension != 'tgs' && extension != 'json') return;
    if (_lottieAnimationActive || _lottieSlotPending) return;
    _lottieSlotPending = true;
    final granted = await MediaAnimationCoordinator.acquire(this);
    _lottieSlotPending = false;
    if (!mounted || !_visible || !MediaAnimationCoordinator.appActive || !granted) {
      if (granted) MediaAnimationCoordinator.release(this);
      return;
    }
    setState(() => _lottieAnimationActive = true);
  }

  void _deactivateLottieAnimation() {
    MediaAnimationCoordinator.cancel(this);
    if (!_lottieAnimationActive) return;
    _lottieAnimationActive = false;
    MediaAnimationCoordinator.release(this);
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant StickerMessageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath || oldWidget.url != widget.url) {
      _filePath = _existingPath(widget.filePath);
      _deactivateLottieAnimation();
      _stickerCompositionReady = false;
      if (_filePath == null && widget.url?.isNotEmpty == true) {
        _scheduleAutomaticDownload();
      } else if (_visible) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_activateLottieAnimation());
        });
      }
    }
  }

  void _scheduleAutomaticDownload() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _visible && _filePath == null && !_isDownloading) {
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
        unawaited(_activateLottieAnimation());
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
    if (!_visible) return const SizedBox(width: 200, height: 200);
    return SizedBox(
      width: 200,
      height: 200,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: StickerAlphaSkeleton(previewUrl: widget.previewUrl ?? ''),
          ),
          if (!_isDownloading)
            Center(
              child: DownloadWidget(
                onTap: (path) {
                  if (path != null && File(path).existsSync()) {
                    setState(() {
                      _filePath = path;
                    });
                    unawaited(_activateLottieAnimation());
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
    // Cached ListView children keep their layout footprint but do not decode
    // sticker payloads until the tile is actually visible.
    if (!_visible) return const SizedBox(width: 200, height: 200);

    if (extension == 'webm') {
      return _StickerWebmPlayer(
        filePath: path,
        previewUrl: widget.previewUrl ?? '',
        visible: _visible,
      );
    }

    if (extension == 'tgs') {
      return Stack(
        alignment: Alignment.center,
        children: [
          if (!_stickerCompositionReady)
            StickerAlphaSkeleton(previewUrl: widget.previewUrl ?? ''),
          Lottie.file(
            File(path),
            width: 200,
            height: 200,
            fit: BoxFit.contain,
            decoder: LottieComposition.decodeGZip,
            animate: _lottieAnimationActive,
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
            StickerAlphaSkeleton(previewUrl: widget.previewUrl ?? ''),
          Lottie.file(
            File(path),
            width: 200,
            height: 200,
            fit: BoxFit.contain,
            animate: _lottieAnimationActive,
            onLoaded: (_) {
              if (mounted && !_stickerCompositionReady) {
                setState(() => _stickerCompositionReady = true);
              }
            },
          ),
        ],
      );
    }

    // Animated GIF/WebP stickers share the same visible-only decoder budget
    // as picker tiles. Static formats keep the lightweight Image.file path.
    if (extension == 'gif' || extension == 'webp') {
      return SizedBox(
        width: 200,
        height: 200,
        child: LocalMediaPreviewTile(
          url: widget.url ?? '',
          mime: extension == 'gif' ? 'image/gif' : 'image/webp',
          fileName: widget.stickerName,
          localFilePath: path,
          fit: BoxFit.contain,
          animate: true,
        ),
      );
    }
    return Image.file(
      File(path),
      width: 200,
      height: 200,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (frame == null && !wasSynchronouslyLoaded) {
          return StickerAlphaSkeleton(previewUrl: widget.previewUrl ?? '');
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
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    MediaAnimationCoordinator.cancel(this);
    if (_lottieAnimationActive) MediaAnimationCoordinator.release(this);
    _lottieAnimationActive = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final path = _existingPath(_filePath ?? widget.filePath);

    return VisibilityDetector(
      key: _visibilityKey,
      onVisibilityChanged: _onVisibilityChanged,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: path == null
            ? _buildDownloadControl()
            : GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onOpenPack,
                child: _buildSticker(path),
              ),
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
  final bool visible;

  const _StickerWebmPlayer({
    required this.filePath,
    required this.previewUrl,
    required this.visible,
  });

  @override
  State<_StickerWebmPlayer> createState() => _StickerWebmPlayerState();
}

class _StickerWebmPlayerState extends State<_StickerWebmPlayer>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  bool _isReady = false;
  bool _hasError = false;
  bool _slotPending = false;
  bool _hasSlot = false;

  bool get _canPlay =>
      mounted &&
      widget.visible &&
      (WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) &&
      MediaAnimationCoordinator.appActive;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.visible) unawaited(_initialize());
  }

  @override
  void didUpdateWidget(covariant _StickerWebmPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      unawaited(_disposePlayer());
      _hasError = false;
      if (widget.visible) unawaited(_initialize());
    } else if (oldWidget.visible != widget.visible) {
      if (widget.visible) {
        unawaited(_initialize());
      } else {
        unawaited(_disposePlayer());
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      MediaAnimationCoordinator.setAppActive(true);
      if (widget.visible) unawaited(_initialize());
    } else {
      unawaited(_disposePlayer());
    }
  }

  Future<void> _initialize() async {
    if (!_canPlay || _controller != null || _slotPending || _hasError) return;
    _slotPending = true;
    final granted = await MediaAnimationCoordinator.acquire(this);
    _slotPending = false;
    if (!_canPlay || !granted) {
      if (granted) MediaAnimationCoordinator.release(this);
      return;
    }
    _hasSlot = true;
    final next = VideoPlayerController.file(File(widget.filePath));
    _controller = next;
    _isReady = false;
    try {
      await next.initialize();
      if (!_canPlay || !identical(_controller, next)) {
        await next.dispose();
        return;
      }
      await next.setLooping(true);
      await next.setVolume(0);
      await next.play();
      if (!_canPlay || !identical(_controller, next)) {
        await next.dispose();
        return;
      }
      setState(() => _isReady = true);
    } catch (error) {
      debugPrint('Animated WebM sticker initialization failed: $error');
      if (mounted && identical(_controller, next)) {
        setState(() => _hasError = true);
      }
      await next.dispose();
      if (identical(_controller, next)) _controller = null;
      _releaseSlot();
    }
  }

  void _releaseSlot() {
    if (!_hasSlot) return;
    _hasSlot = false;
    MediaAnimationCoordinator.release(this);
  }

  Future<void> _disposePlayer() async {
    MediaAnimationCoordinator.cancel(this);
    final current = _controller;
    _controller = null;
    _isReady = false;
    _releaseSlot();
    if (current != null) await current.dispose();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    MediaAnimationCoordinator.cancel(this);
    _releaseSlot();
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
      return StickerAlphaSkeleton(previewUrl: widget.previewUrl);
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
