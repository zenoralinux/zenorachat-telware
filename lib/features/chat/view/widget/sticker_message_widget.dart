import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:telware_cross_platform/core/services/zenora_animated_media_playback_manager.dart';
import 'package:lottie/lottie.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:telware_cross_platform/features/chat/utils/sticker_media_utils.dart';
import 'package:telware_cross_platform/features/chat/view/widget/download_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_picker_media_preview.dart';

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
  bool _visible = false;
  bool _appActive = true;
  bool _animationLease = false;
  bool _requestingAnimationLease = false;
  Timer? _visibilityDwellTimer;
  int _downloadRetryAttempt = 0;
  static const int _maxDownloadRetries = 3;
  late final Key _visibilityKey = UniqueKey();

  ZenoraAnimatedMediaPlaybackManager get _playbackManager =>
      ZenoraAnimatedMediaPlaybackManager.instance;

  bool get _canRenderAnimation => _visible && _appActive && _filePath != null;

  String? _existingPath(String? path) {
    if (path == null || path.isEmpty) return null;
    return File(path).existsSync() ? path : null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appActive = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _filePath = _existingPath(widget.filePath);
    _syncAnimationLease();
  }

  @override
  void didUpdateWidget(covariant StickerMessageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath || oldWidget.url != widget.url) {
      _downloadRetryAttempt = 0;
      _visibilityDwellTimer?.cancel();
      _filePath = _existingPath(widget.filePath);
      if (_visible && _filePath == null && widget.url?.isNotEmpty == true) {
        _scheduleAutomaticDownload();
      }
      _syncAnimationLease();
    }
  }

  void _scheduleAutomaticDownload({
    Duration delay = const Duration(milliseconds: 300),
  }) {
    if (!_visible || !_appActive || _filePath != null || _isDownloading) return;
    _visibilityDwellTimer?.cancel();
    _visibilityDwellTimer = Timer(delay, () {
      if (mounted && _visible && _appActive &&
          _filePath == null && !_isDownloading) {
        unawaited(_downloadSticker());
      }
    });
  }

  void _scheduleDownloadRetry() {
    if (!_visible || !_appActive || _downloadRetryAttempt >= _maxDownloadRetries) {
      return;
    }
    final delay = Duration(milliseconds: 800 * (1 << _downloadRetryAttempt));
    _downloadRetryAttempt++;
    _scheduleAutomaticDownload(delay: delay);
  }

  void _handleVisibility(double fraction) {
    final nextVisible = _visible ? fraction >= .02 : fraction >= .12;
    if (nextVisible == _visible) return;
    _visible = nextVisible;
    if (_visible) {
      _downloadRetryAttempt = 0;
      if (_appActive && _filePath == null) _scheduleAutomaticDownload();
    } else {
      _visibilityDwellTimer?.cancel();
      _downloadRetryAttempt = 0;
    }
    _syncAnimationLease();
  }

  void _syncAnimationLease() {
    final extension = stickerExtensionFromPath(_filePath);
    final needsImageTicker = extension == 'tgs' ||
        extension == 'json' ||
        extension == 'webp' ||
        extension == 'gif';
    if (!_canRenderAnimation || !needsImageTicker) {
      _playbackManager.cancelImageAnimation(this);
      if (_animationLease) {
        _animationLease = false;
        _playbackManager.releaseImageAnimation(this);
      }
      return;
    }
    if (_animationLease || _requestingAnimationLease) return;
    _requestingAnimationLease = true;
    unawaited(_playbackManager.acquireImageAnimation(
      this,
      priority: 100,
      onPreempt: () {
        _animationLease = false;
        _requestingAnimationLease = false;
        _playbackManager.releaseImageAnimation(this);
        if (mounted) setState(() {});
        Future<void>.delayed(const Duration(milliseconds: 40), _syncAnimationLease);
      },
    ).then((granted) {
      _requestingAnimationLease = false;
      if (!mounted || !_canRenderAnimation) {
        if (granted) _playbackManager.releaseImageAnimation(this);
        return;
      }
      if (granted) {
        setState(() => _animationLease = true);
      } else {
        _syncAnimationLease();
      }
    }));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appActive = state == AppLifecycleState.resumed;
    if (_appActive && _visible && _filePath == null) {
      _downloadRetryAttempt = 0;
      _scheduleAutomaticDownload();
    } else {
      _visibilityDwellTimer?.cancel();
    }
    _syncAnimationLease();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _visibilityDwellTimer?.cancel();
    _playbackManager.cancelImageAnimation(this);
    if (_animationLease) _playbackManager.releaseImageAnimation(this);
    super.dispose();
  }

  Future<void> _downloadSticker() async {
    if (_isDownloading || widget.url?.trim().isNotEmpty != true) return;

    setState(() {
      _isDownloading = true;
    });

    try {
      final url = widget.url!.trim();
      final path = await ZenoraMediaDownloadScheduler.instance
          .scheduleStickerDownload(
        cacheKey: url + '|' + widget.stickerName,
        shouldStart: () => mounted && _visible && _appActive,
        download: () => downloadAndSaveStickerFile(
          url,
          widget.stickerName,
        ),
      );
      if (!mounted) return;

      if (path != null && File(path).existsSync()) {
        _downloadRetryAttempt = 0;
        setState(() {
          _filePath = path;
          _isDownloading = false;
        });
        _syncAnimationLease();
        widget.onDownloadTap(path);
      } else {
        setState(() {
          _isDownloading = false;
        });
        _scheduleDownloadRetry();
      }
    } catch (error) {
      debugPrint('Automatic sticker download failed: $error');
      if (mounted) {
        setState(() {
          _isDownloading = false;
        });
        _scheduleDownloadRetry();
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
                    _syncAnimationLease();
                  }
                  widget.onDownloadTap(path);
                },
                url: widget.url,
                fileName: widget.stickerName,
                color: Colors.white,
                downloadOverride: (url, fileName) =>
                    ZenoraMediaDownloadScheduler.instance.scheduleStickerDownload(
                      cacheKey: (url ?? '') + '|' + (fileName ?? ''),
                      shouldStart: () => mounted && _visible && _appActive,
                      download: () => downloadAndSaveStickerFile(url, fileName),
                    ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSticker(String path) {
    final extension = stickerExtensionFromPath(path);

    if (extension == 'webm') {
      return ZenoraPickerVideoPreview(
        url: widget.url ?? '',
        filePath: path,
        previewUrl: widget.previewUrl,
        cacheKey: 'chat-sticker:' + widget.stickerName,
        isActive: _visible && _appActive,
        maxTexturePixels: 256,
        priority: 100,
        fit: BoxFit.contain,
        showPreviewWhileLoading: false,
        placeholder: const SizedBox.expand(),
      );
    }

    if (extension == 'tgs') {
      return SizedBox(
        width: 200,
        height: 200,
        child: TickerMode(
          enabled: _animationLease,
          child: Lottie.file(
            File(path),
            width: 200,
            height: 200,
            fit: BoxFit.contain,
            decoder: LottieComposition.decodeGZip,
          ),
        ),
      );
    }

    if (extension == 'json') {
      return SizedBox(
        width: 200,
        height: 200,
        child: TickerMode(
          enabled: _animationLease,
          child: Lottie.file(
            File(path),
            width: 200,
            height: 200,
            fit: BoxFit.contain,
          ),
        ),
      );
    }

    // Flutter's image codec renders static raster stickers and animates
    // supported GIF/WebP payloads without routing them through Lottie.
    final animatedImage = extension == 'webp' || extension == 'gif';
    final decodePixelDimension = (200 * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(1, 256)
        .toInt();
    return TickerMode(
      enabled: !animatedImage || _animationLease,
      child: Image.file(
        File(path),
        width: 200,
        height: 200,
        cacheWidth: decodePixelDimension,
        cacheHeight: decodePixelDimension,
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final path = _existingPath(_filePath ?? widget.filePath);

    return VisibilityDetector(
      key: _visibilityKey,
      onVisibilityChanged: (info) => _handleVisibility(info.visibleFraction),
      child: SizedBox(
        width: 200,
        height: 200,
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
      ),
    );
  }
}


