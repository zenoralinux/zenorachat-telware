import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/core/services/zenora_animated_media_playback_manager.dart';
import 'package:telware_cross_platform/core/services/zenora_auto_download_coordinator.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_preview_effect.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_cached_media_preview.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_telegram_media_action.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_preview_policy.dart';
import 'package:video_player/video_player.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// Silent, looping GIF/video renderer with protected downloads and disk caching.
class GifMediaPreview extends StatefulWidget {
  const GifMediaPreview({
    super.key,
    required this.url,
    required this.mime,
    this.fileName = '',
    this.filePath,
    this.downloadUrl,
    this.previewUrl,
    this.uploadId = 0,
    this.sizeBytes = 0,
    this.fit = BoxFit.contain,
    this.enableTapToPause = false,
    this.autoDownload = false,
    this.autoDownloadEligible = false,
    this.manualDownload = false,
    this.playbackPriority = 100,
    this.onDownloaded,
  });

  final String url;
  final String mime;
  final String fileName;
  final String? filePath;
  final String? downloadUrl;
  final String? previewUrl;
  final int uploadId;
  final int sizeBytes;
  final BoxFit fit;
  final bool enableTapToPause;
  final bool autoDownload;
  final bool autoDownloadEligible;
  final bool manualDownload;
  final int playbackPriority;
  final void Function(String path)? onDownloaded;

  @override
  State<GifMediaPreview> createState() => _GifMediaPreviewState();
}

class _GifMediaPreviewState extends State<GifMediaPreview>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  ScrollPosition? _scrollPosition;
  bool _visible = true;
  bool _ready = false;
  bool _failed = false;
  bool _paused = false;
  bool _initializing = false;
  bool _visibilityCheckScheduled = false;
  bool _hasDecoderSlot = false;
  bool _hasImageAnimationSlot = false;
  bool _requestingImageAnimationSlot = false;
  bool _downloading = false;
  double? _downloadProgress;
  String? _downloadedPath;
  Future<String>? _downloadFuture;

  bool get _isVideo {
    final mime = widget.mime.toLowerCase();
    final name = widget.fileName.toLowerCase();
    final url = widget.url.toLowerCase().split('?').first;
    final path = (widget.filePath ?? '').toLowerCase();
    return mime.startsWith('video/') ||
        name.endsWith('.mp4') ||
        url.endsWith('.mp4') ||
        path.endsWith('.mp4');
  }

  bool get _appIsActive =>
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  String _formatFileSize(int bytes) {
    if (bytes <= 0) return '';
    const units = <String>['B', 'KB', 'MB', 'GB'];
    var value = bytes.toDouble();
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    return '${value.toStringAsFixed(unit == 0 ? 0 : 1)} ${units[unit]}';
  }

  bool get _canAnimate => _visible && _appIsActive && !_paused;

  ZenoraAnimatedMediaPlaybackManager get _playbackManager =>
      ZenoraAnimatedMediaPlaybackManager.instance;

  String get _downloadSource {
    final protected = (widget.downloadUrl ?? '').trim();
    return protected.isNotEmpty ? protected : widget.url.trim();
  }

  String get _cacheKey {
    if (widget.uploadId > 0) return 'gif-' + widget.uploadId.toString();
    final path = Uri.tryParse(widget.downloadUrl ?? '')
            ?.queryParameters['path'] ??
        '';
    final safePath = path.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    return safePath.isEmpty ? '' : 'gif-' + safePath;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_restoreCachedMedia().then((_) => _scheduleAutoDownload()));
  }

  void _scheduleAutoDownload() {
    final key = _cacheKey.isNotEmpty ? _cacheKey : 'gif-' + widget.uploadId.toString();
    final local = (widget.filePath ?? '').trim();
    final cached = (_downloadedPath ?? '').trim();
    if (!widget.autoDownloadEligible ||
        (local.isNotEmpty && File(local).existsSync()) ||
        (cached.isNotEmpty && File(cached).existsSync()) ||
        _downloadSource.isEmpty || _failed) return;
    var downloadStarted = false;
    unawaited(ZenoraAutoDownloadCoordinator.instance.schedule(
      cacheKey: key,
      mediaType: 'gif',
      sizeBytes: widget.sizeBytes,
      isMounted: () => downloadStarted || (mounted && widget.autoDownloadEligible),
      // The central scanner and this bubble share one transfer key. Do not
      // attach a second downloader to the same in-flight queue item.
      attachToExisting: false,
      download: () async {
        downloadStarted = true;
        await _downloadAutomatically();
      },
      cancel: () => ZenoraMediaTransferManager.instance.cancel(key),
    ));
  }

  Future<void> _downloadAutomatically() async {
    final path = await _ensureDownloadedMedia();
    if (path == null || !await File(path).exists()) {
      throw StateError('Automatic GIF download did not complete.');
    }
    if (!mounted) return;
    setState(() {
      _downloadedPath = path;
      _failed = false;
    });
    widget.onDownloaded?.call(path);
    _syncPlayback();
  }

  Future<void> _restoreCachedMedia() async {
    if (_downloadSource.isEmpty) return;
    final local = (widget.filePath ?? '').trim();
    if (local.isNotEmpty && await File(local).exists()) return;
    try {
      final path = await ZenoraApiClient.instance.cachedProtectedMediaPath(
        url: _downloadSource,
        cacheKey: _cacheKey.isNotEmpty ? _cacheKey : 'gif-' + widget.uploadId.toString(),
        fileName: widget.fileName,
      );
      if (!mounted || path == null) return;
      setState(() => _downloadedPath = path);
      widget.onDownloaded?.call(path);
      _syncPlayback();
    } catch (error) {
      debugPrint('GIF cache restore failed: $error');
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bindScrollPosition();
    _scheduleVisibilityCheck();
  }

  @override
  void didUpdateWidget(covariant GifMediaPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed = oldWidget.url != widget.url ||
        oldWidget.mime != widget.mime ||
        oldWidget.fileName != widget.fileName ||
        oldWidget.filePath != widget.filePath ||
        oldWidget.downloadUrl != widget.downloadUrl ||
        oldWidget.previewUrl != widget.previewUrl ||
        oldWidget.uploadId != widget.uploadId;
    if (changed) {
      _paused = false;
      _failed = false;
      _ready = false;
      _downloading = false;
      _downloadProgress = null;
      _downloadedPath = null;
      _downloadFuture = null;
      unawaited(_disposeController());
      unawaited(_restoreCachedMedia().then((_) => _scheduleAutoDownload()));
      _scheduleVisibilityCheck();
    }
    if (!oldWidget.autoDownloadEligible && widget.autoDownloadEligible) {
      _scheduleAutoDownload();
    }
  }

  void _bindScrollPosition() {
    final next = Scrollable.maybeOf(context)?.position;
    if (identical(next, _scrollPosition)) return;
    _scrollPosition?.removeListener(_scheduleVisibilityCheck);
    _scrollPosition = next;
    _scrollPosition?.addListener(_scheduleVisibilityCheck);
  }

  void _scheduleVisibilityCheck() {
    if (_visibilityCheckScheduled || !mounted) return;
    _visibilityCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibilityCheckScheduled = false;
      if (mounted) _updateVisibility();
    });
  }

  void _updateVisibility() {
    var visible = true;
    final object = context.findRenderObject();
    if (object is RenderBox && object.hasSize) {
      try {
        final viewport = RenderAbstractViewport.of(object) as RenderBox;
        if (viewport.hasSize) {
          final topLeft = object.localToGlobal(Offset.zero, ancestor: viewport);
          final itemRect = topLeft & object.size;
          final intersection = itemRect.intersect(Offset.zero & viewport.size);
          final itemArea = itemRect.width * itemRect.height;
          final visibleArea = intersection.isEmpty
              ? 0.0
              : intersection.width * intersection.height;
          visible = itemArea <= 0 || visibleArea / itemArea >= .08;
        }
      } catch (_) {
        visible = true;
      }
    }
    if (visible == _visible) {
      _syncPlayback();
      return;
    }
    if (visible && !_visible) {
      _failed = false;
      _downloadProgress = null;
    }
    setState(() => _visible = visible);
    _syncPlayback();
  }

  void _syncPlayback() {
    if (!_isVideo) {
      if (_canAnimate && _isAnimatedImage) {
        _requestImageAnimationSlot();
      } else {
        _releaseImageAnimationSlot();
      }
      if ((widget.autoDownload || widget.enableTapToPause) &&
          _canAnimate &&
          _downloadSource.isNotEmpty &&
          _downloadedPath == null &&
          !_initializing &&
          !_failed) {
        unawaited(_downloadImageMedia());
      }
      return;
    }
    if (_canAnimate) {
      final providedPath = widget.filePath?.trim() ?? '';
      final hasLocalFile =
          (providedPath.isNotEmpty && File(providedPath).existsSync()) ||
          ((_downloadedPath ?? '').isNotEmpty && File(_downloadedPath!).existsSync());
      final shouldInitialize = widget.autoDownload || !widget.manualDownload || hasLocalFile;
      if (shouldInitialize && _controller == null && !_initializing && !_failed) {
        unawaited(_initialize());
      } else if (_ready && _controller != null && !_controller!.value.isPlaying) {
        unawaited(_controller!.play());
      }
    } else if (!_visible || !_appIsActive) {
      unawaited(_disposeController());
    } else if (_controller != null) {
      unawaited(_controller!.pause());
    }
  }

  bool get _isAnimatedImage {
    final mime = widget.mime.toLowerCase();
    final name = widget.fileName.toLowerCase();
    final path = (widget.filePath ?? '').toLowerCase();
    final url = widget.url.toLowerCase().split('?').first;
    return mime == 'image/gif' ||
        name.endsWith('.gif') ||
        name.endsWith('.webp') ||
        path.endsWith('.gif') ||
        path.endsWith('.webp') ||
        url.endsWith('.gif') ||
        url.endsWith('.webp');
  }

  void _requestImageAnimationSlot() {
    if (_hasImageAnimationSlot || _requestingImageAnimationSlot) return;
    _requestingImageAnimationSlot = true;
    unawaited(_playbackManager.acquireImageAnimation(
      this,
      priority: widget.playbackPriority,
      onPreempt: () {
        _hasImageAnimationSlot = false;
        _requestingImageAnimationSlot = false;
        _playbackManager.releaseImageAnimation(this);
        if (mounted) setState(() {});
        Future<void>.delayed(const Duration(milliseconds: 40), _syncPlayback);
      },
    ).then((granted) {
      _requestingImageAnimationSlot = false;
      if (!mounted || !_canAnimate || !_isAnimatedImage) {
        if (granted) _playbackManager.releaseImageAnimation(this);
        return;
      }
      setState(() => _hasImageAnimationSlot = granted);
    }));
  }

  void _releaseImageAnimationSlot() {
    _playbackManager.cancelImageAnimation(this);
    if (!_hasImageAnimationSlot) return;
    _hasImageAnimationSlot = false;
    _playbackManager.releaseImageAnimation(this);
  }

  Future<String?> _ensureDownloadedMedia() async {
    final localPath = widget.filePath?.trim() ?? '';
    if (localPath.isNotEmpty && await File(localPath).exists()) {
      return localPath;
    }

    final completedPath = (_downloadedPath ?? '').trim();
    if (completedPath.isNotEmpty && await File(completedPath).exists()) {
      return completedPath;
    }

    final protectedUrl = _downloadSource;
    if (protectedUrl.isEmpty) return null;

    final cacheKey = _cacheKey.isNotEmpty
        ? _cacheKey
        : 'gif-' + widget.uploadId.toString();
    final cachedPath = await ZenoraApiClient.instance.cachedProtectedMediaPath(
      url: protectedUrl,
      cacheKey: cacheKey,
      fileName: widget.fileName,
    );
    if (cachedPath != null) {
      _downloadedPath = cachedPath;
      return cachedPath;
    }

    final existingTransfer = _downloadFuture;
    if (existingTransfer != null) return existingTransfer;

    if (mounted) {
      setState(() {
        _downloading = true;
        _downloadProgress = null;
      });
    }

    final transfer = ZenoraMediaTransferManager.instance.download(
      url: protectedUrl,
      fileName: widget.fileName,
      cacheKey: cacheKey,
      onProgress: (received, total) {
        if (!mounted) return;
        setState(() {
          _downloadProgress = total > 0
              ? (received / total).clamp(0.0, 1.0).toDouble()
              : null;
        });
      },
    );
    _downloadFuture = transfer;

    try {
      final path = await transfer;
      final file = File(path);
      if (!await file.exists() || await file.length() <= 0) {
        throw const FormatException('Downloaded GIF is empty');
      }
      _downloadedPath = path;
      return path;
    } finally {
      if (identical(_downloadFuture, transfer)) _downloadFuture = null;
      if (mounted) {
        setState(() {
          _downloading = false;
        });
      }
    }
  }

  Future<void> _downloadImageMedia() async {
    if (_initializing || !_canAnimate) return;
    _initializing = true;
    try {
      final path = await _ensureDownloadedMedia();
      if (mounted && path != null) {
        setState(() {
          _downloadedPath = path;
          _failed = false;
        });
        widget.onDownloaded?.call(path);
      }
    } catch (error) {
      debugPrint('GIF image download failed: ' + error.toString());
      if (mounted && _canAnimate) setState(() => _failed = true);
    } finally {
      _initializing = false;
    }
  }

  Future<void> _initialize() async {
    if (_initializing || !_canAnimate || !_isVideo) return;
    _initializing = true;
    VideoPlayerController? next;
    try {
      // Reserve a shared decoder lease before starting a full-media transfer.
      // This also bounds visible GIF downloads while preserving the existing
      // disk cache and in-flight transfer deduplication.
      _hasDecoderSlot = await _playbackManager.acquireVideoDecoder(
        this,
        priority: widget.playbackPriority,
        onPreempt: _onDecoderPreempted,
      );
      if (!_hasDecoderSlot || !mounted || !_canAnimate) {
        _releaseDecoderSlot();
        return;
      }

      final localPath = await _ensureDownloadedMedia();
      if (localPath != null) widget.onDownloaded?.call(localPath);
      if (!mounted || !_canAnimate) return;

      // A visibility change or higher-priority chat renderer may have released
      // this lease while the transfer was in flight. Reacquire before creating
      // a platform controller; never initialize an unbudgeted decoder.
      if (!_playbackManager.ownsVideoDecoder(this)) {
        _hasDecoderSlot = await _playbackManager.acquireVideoDecoder(
          this,
          priority: widget.playbackPriority,
          onPreempt: _onDecoderPreempted,
        );
        if (!_hasDecoderSlot || !mounted || !_canAnimate) {
          _releaseDecoderSlot();
          return;
        }
      }

      if (localPath != null && await File(localPath).exists()) {
        next = VideoPlayerController.file(File(localPath));
      } else {
        final uri = Uri.tryParse(widget.url);
        if (uri == null || !uri.hasScheme) {
          throw const FormatException('Invalid GIF media URL');
        }
        next = VideoPlayerController.networkUrl(uri);
      }

      if (!mounted || !_canAnimate) {
        _releaseDecoderSlot();
        return;
      }
      _controller = next;
      await next.initialize();
      if (!mounted || !identical(_controller, next) || !_canAnimate) {
        await next.dispose();
        if (identical(_controller, next)) _controller = null;
        return;
      }
      await next.setLooping(true);
      await next.setVolume(0);
      await next.play();
      if (mounted && identical(_controller, next)) {
        setState(() {
          _ready = true;
          _failed = false;
          _downloadProgress = 1;
        });
      }
    } catch (error) {
      debugPrint('GIF media initialization failed: ' + error.toString());
      if (mounted && _canAnimate) {
        setState(() {
          _failed = true;
          _downloading = false;
        });
      }
      await next?.dispose();
      if (identical(_controller, next)) _controller = null;
    } finally {
      _initializing = false;
      if (_controller == null) _releaseDecoderSlot();
      if (mounted && _canAnimate && _isVideo && _controller == null && !_failed) {
        _scheduleVisibilityCheck();
      }
    }
  }

  void _releaseDecoderSlot() {
    if (!_hasDecoderSlot) return;
    _hasDecoderSlot = false;
    _playbackManager.releaseVideoDecoder(this);
  }

  void _onDecoderPreempted() {
    if (!_hasDecoderSlot) return;
    unawaited(_disposeController().then((_) {
      if (mounted && _canAnimate && !_failed) {
        _syncPlayback();
      }
    }));
  }

  Future<void> _disposeController() async {
    // Only the decoder belongs to this widget. The shared download continues
    // even when a message scrolls outside the viewport or its tile is disposed.
    _playbackManager.cancelVideoDecoder(this);
    final current = _controller;
    _controller = null;
    _ready = false;
    _releaseDecoderSlot();
    if (current != null) await current.dispose();
  }

  Future<void> _startManualDownload() async {
    if (_downloading || _initializing || !_canAnimate) return;
    if (_failed && mounted) setState(() => _failed = false);
    try {
      final path = await _ensureDownloadedMedia();
      if (!mounted) return;
      if (path == null || !await File(path).exists()) {
        throw const FormatException('GIF download did not produce a local file');
      }
      setState(() {
        _downloadedPath = path;
        _failed = false;
      });
      widget.onDownloaded?.call(path);
      if (_isVideo) _syncPlayback();
    } catch (error) {
      if (!mounted) return;
      final cancelled = error is DioException && error.type == DioExceptionType.cancel;
      setState(() {
        _failed = !cancelled;
        _downloading = false;
        _downloadProgress = null;
      });
      if (!cancelled) debugPrint('GIF manual download failed: $error');
    }
  }

  void _togglePlayback() {
    if (!widget.enableTapToPause) return;
    if (_failed) {
      setState(() {
        _failed = false;
        _paused = false;
      });
      _syncPlayback();
      return;
    }
    setState(() => _paused = !_paused);
    if (_isVideo) {
      if (_paused) {
        unawaited(_disposeController());
      } else {
        _syncPlayback();
      }
    } else {
      _syncPlayback();
    }
  }

  Widget _placeholder({
    bool showPlay = false,
    bool showDownload = false,
  }) {
    // The transfer button is painted by the outer media Stack. Keep this
    // placeholder passive to avoid drawing a second, hidden cancel control.
    if (_downloading) {
      return ColoredBox(color: Palette.secondary.withOpacity(.28));
    }
    if (widget.autoDownload) {
      return Skeletonizer(
        enabled: true,
        child: ColoredBox(
          color: Palette.secondary.withOpacity(.28),
          child: const Center(child: Text('GIF')),
        ),
      );
    }
    if (widget.manualDownload) {
      return ColoredBox(color: Palette.secondary.withOpacity(.28));
    }
    return ColoredBox(
      color: Palette.secondary.withOpacity(.28),
      child: Center(
        child: _downloading
            ? GestureDetector(
                onTap: () {
                  final key = _cacheKey.isNotEmpty ? _cacheKey : 'gif-' + widget.uploadId.toString();
                  ZenoraMediaTransferManager.instance.cancel(key);
                },
                child: ZenoraTelegramMediaActionIcon(
                  icon: ZenoraTelegramMediaActionType.cancel,
                  size: 48,
                  glyphSize: 25,
                  showProgress: true,
                  progress: _downloadProgress,
                  strokeWidth: 2.6,
                  trackColor: Colors.white24,
                ),
              )
            : showPlay
                ? const ZenoraTelegramMediaActionIcon(icon: ZenoraTelegramMediaActionType.play, size: 48, glyphSize: 38)
                : showDownload
                    ? const ZenoraTelegramMediaActionIcon(icon: ZenoraTelegramMediaActionType.download, size: 48, glyphSize: 30)
                    : _failed
                        ? const ZenoraTelegramMediaActionIcon(icon: ZenoraTelegramMediaActionType.retry, size: 48, glyphSize: 30)
                        : const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 1.8)),
      ),
    );
  }

  Widget _buildPoster() {
    final preview = (widget.previewUrl ?? '').trim();
    if (preview.isEmpty) return _placeholder(
      showDownload: !widget.autoDownload && !widget.manualDownload && !_downloading,
    );
    final image = ZenoraCachedMediaPreview(
      url: preview,
      cacheKey: '${_cacheKey.isEmpty ? widget.url : _cacheKey}-gif-poster',
      fit: widget.fit,
      placeholder: _placeholder(
        showDownload: !widget.autoDownload && !widget.manualDownload && !_downloading,
      ),
      errorPlaceholder: _placeholder(
        showDownload: !widget.autoDownload && !widget.manualDownload && !_downloading,
      ),
    );
    // This method is called only while the static poster is on screen.
    // Whether the original file is cached or downloaded is irrelevant: the
    // displayed pixels are still only a preview until playback is ready.
    return ZenoraMediaPreviewEffect.motion(
      enabled: ZenoraMediaPreviewPolicy.shouldBlurImage(
        previewUrl: preview,
        fullMediaVisible: false,
      ),
      child: image,
    );
  }

  Widget _buildImage() {
    final providedPath = widget.filePath?.trim() ?? '';
    final cachedPath = (_downloadedPath ?? '').trim();
    final providedFileExists =
        providedPath.isNotEmpty && File(providedPath).existsSync();
    final localPath = providedFileExists ? providedPath : cachedPath;
    if (localPath.isNotEmpty && File(localPath).existsSync()) {
      return Image.file(
        File(localPath),
        fit: widget.fit,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => _placeholder(),
      );
    }

    final protectedUrl = _downloadSource;
    if ((widget.enableTapToPause || widget.autoDownload || widget.manualDownload) &&
        protectedUrl.isNotEmpty) {
      final preview = (widget.previewUrl ?? '').trim();
      if (preview.isNotEmpty && preview != widget.url) {
        return _buildPoster();
      }
      return _placeholder(showDownload: !_downloading);
    }

    // This is the original animated image, not a static preview poster.
    // Keep the full GIF sharp; blur is reserved for _buildPoster().
    return Image.network(
      widget.url,
      fit: widget.fit,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : _placeholder(),
      errorBuilder: (_, __, ___) => _placeholder(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (mounted) setState(() {});
      _scheduleVisibilityCheck();
      _syncPlayback();
    } else {
      if (_isVideo) unawaited(_disposeController());
      _releaseImageAnimationSlot();
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scrollPosition?.removeListener(_scheduleVisibilityCheck);
    _scrollPosition = null;
    _releaseImageAnimationSlot();
    unawaited(_disposeController());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.url.isEmpty && (widget.filePath ?? '').isEmpty && (widget.downloadUrl ?? '').isEmpty) {
      return _placeholder();
    }
    final providedPath = widget.filePath?.trim() ?? '';
    final cachedPath = (_downloadedPath ?? '').trim();
    final hasLocalFile = (providedPath.isNotEmpty && File(providedPath).existsSync()) ||
        (cachedPath.isNotEmpty && File(cachedPath).existsSync());
    Widget media;
    if (!_visible || !_appIsActive) {
      media = _placeholder();
    } else if (_paused) {
      media = _placeholder(showPlay: true);
    } else if (_isVideo) {
      final controller = _controller;
      if (_ready && controller != null && controller.value.isInitialized) {
        media = FittedBox(
          fit: widget.fit,
          child: SizedBox(
            width: controller.value.size.width,
            height: controller.value.size.height,
            child: VideoPlayer(controller),
          ),
        );
      } else {
        media = _buildPoster();
      }
    } else {
      media = TickerMode(
        enabled: !_isAnimatedImage ||
            (_canAnimate && _hasImageAnimationSlot),
        child: _buildImage(),
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.enableTapToPause ? _togglePlayback : null,
      child: Stack(
        fit: StackFit.expand,
        children: [
          media,
          if (!hasLocalFile && widget.sizeBytes > 0)
            Positioned(
              left: 8,
              top: 8,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(.58),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  child: Text(
                    'GIF  ·  ${_formatFileSize(widget.sizeBytes)}',
                    style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          if ((widget.manualDownload || widget.autoDownload) &&
              !hasLocalFile && !_ready && _visible && _appIsActive)
            Center(
              child: Material(
                color: Colors.black.withOpacity(.55),
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _downloading
                      ? () => ZenoraMediaTransferManager.instance.cancel(
                            _cacheKey.isNotEmpty
                                ? _cacheKey
                                : 'gif-' + widget.uploadId.toString(),
                          )
                      : _startManualDownload,
                  child: SizedBox(
                    width: 58,
                    height: 58,
                    child: ZenoraTelegramMediaActionIcon(
                      icon: _downloading
                          ? ZenoraTelegramMediaActionType.cancel
                          : _failed
                              ? ZenoraTelegramMediaActionType.retry
                              : ZenoraTelegramMediaActionType.download,
                      size: 58,
                      glyphSize: 30,
                      showProgress: _downloading,
                      progress: _downloadProgress,
                      strokeWidth: 2.8,
                      trackColor: Colors.white24,
                    ),
                  ),
                ),
              ),
            ),
          if (!widget.manualDownload &&
              !widget.autoDownload &&
              _isVideo &&
              !_ready &&
              !_downloading &&
              !_failed &&
              !_paused)
            Center(
              child: ZenoraTelegramMediaActionIcon(
                icon: ZenoraTelegramMediaActionType.download,
                size: 42,
                glyphSize: 23,
              ),
            ),
          if (_failed && widget.enableTapToPause)
            Positioned(
              left: 0, right: 0, bottom: 6,
              child: Text('Tap to retry', textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white.withOpacity(.9), fontSize: 11, shadows: const [Shadow(blurRadius: 4, color: Colors.black)])),
            ),
        ],
      ),
    );
  }
}
