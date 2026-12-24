import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_local_media_variant_service.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:video_player/video_player.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// Bounds concurrent decoders so long conversations cannot exhaust Android codecs.
class _GifVideoPlaybackPool {
  static const int _maxActive = 3;
  static final Set<Object> _active = <Object>{};
  static final List<_GifVideoPlaybackWaiter> _waiting =
      <_GifVideoPlaybackWaiter>[];

  static Future<bool> acquire(Object owner) {
    if (_active.contains(owner)) return Future<bool>.value(true);
    if (_active.length < _maxActive) {
      _active.add(owner);
      return Future<bool>.value(true);
    }
    final completer = Completer<bool>();
    _waiting.add(_GifVideoPlaybackWaiter(owner, completer));
    return completer.future;
  }

  static void cancel(Object owner) {
    final index = _waiting.indexWhere((item) => identical(item.owner, owner));
    if (index < 0) return;
    final waiter = _waiting.removeAt(index);
    if (!waiter.completer.isCompleted) waiter.completer.complete(false);
  }

  static void release(Object owner) {
    if (!_active.remove(owner)) return;
    while (_active.length < _maxActive && _waiting.isNotEmpty) {
      final waiter = _waiting.removeAt(0);
      if (waiter.completer.isCompleted) continue;
      _active.add(waiter.owner);
      waiter.completer.complete(true);
    }
  }
}

class _GifVideoPlaybackWaiter {
  const _GifVideoPlaybackWaiter(this.owner, this.completer);
  final Object owner;
  final Completer<bool> completer;
}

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
    this.fit = BoxFit.contain,
    this.enableTapToPause = false,
    this.autoDownload = false,
    this.manualDownload = false,
    this.onDownloaded,
  });

  final String url;
  final String mime;
  final String fileName;
  final String? filePath;
  final String? downloadUrl;
  final String? previewUrl;
  final int uploadId;
  final BoxFit fit;
  final bool enableTapToPause;
  final bool autoDownload;
  final bool manualDownload;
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
  bool _downloading = false;
  double? _downloadProgress;
  String? _downloadedPath;
  String? _localPosterPath;
  int _posterGeneration = 0;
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

  bool get _canAnimate => _visible && _appIsActive && !_paused;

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
    final local = (widget.filePath ?? '').trim();
    if (local.isNotEmpty && File(local).existsSync()) {
      unawaited(_prepareLocalPoster(local));
    }
    unawaited(_restoreCachedMedia());
  }

  Future<void> _prepareLocalPoster(String sourcePath) async {
    if (_isVideo) return;
    final extension = sourcePath.toLowerCase().split('?').first;
    final isAnimatedRaster = extension.endsWith('.gif') ||
        extension.endsWith('.webp') ||
        extension.endsWith('.png') ||
        widget.mime.toLowerCase() == 'image/gif' ||
        widget.mime.toLowerCase() == 'image/webp' ||
        widget.mime.toLowerCase() == 'image/apng';
    if (!isAnimatedRaster || !File(sourcePath).existsSync()) return;

    final generation = ++_posterGeneration;
    final poster = await ZenoraLocalMediaVariantService.instance
        .createPosterVariantFromFile(
      sourcePath: sourcePath,
      cacheKey: 'gif-first-frame-${widget.uploadId}-${widget.fileName}',
      maxWidth: 480,
      maxHeight: 480,
      quality: 82,
    );
    if (!mounted || generation != _posterGeneration || poster == null) return;
    if (_localPosterPath != poster.path) {
      setState(() => _localPosterPath = poster.path);
    }
  }

  Future<void> _restoreCachedMedia() async {
    if (_downloadSource.isEmpty) return;
    final local = (widget.filePath ?? '').trim();
    if (local.isNotEmpty && await File(local).exists()) {
      unawaited(_prepareLocalPoster(local));
      return;
    }
    try {
      final path = await ZenoraApiClient.instance.cachedProtectedMediaPath(
        url: _downloadSource,
        cacheKey: _cacheKey.isNotEmpty ? _cacheKey : 'gif-' + widget.uploadId.toString(),
        fileName: widget.fileName,
      );
      if (!mounted || path == null) return;
      setState(() => _downloadedPath = path);
      unawaited(_prepareLocalPoster(path));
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
      _localPosterPath = null;
      _posterGeneration++;
      _downloadFuture = null;
      unawaited(_disposeController());
      final local = (widget.filePath ?? '').trim();
      if (local.isNotEmpty && File(local).existsSync()) {
        unawaited(_prepareLocalPoster(local));
      }
      _scheduleVisibilityCheck();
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
    setState(() => _visible = visible);
    _syncPlayback();
  }

  void _syncPlayback() {
    if (!_isVideo) {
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
        unawaited(_prepareLocalPoster(path));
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
      // Finish the media transfer before reserving a hardware video decoder.
      // The shared transfer manager owns the download independently of this
      // widget, so scrolling the message off-screen does not cancel the file.
      final localPath = await _ensureDownloadedMedia();
      if (localPath != null) widget.onDownloaded?.call(localPath);
      if (!mounted || !_canAnimate) return;

      if (localPath != null && await File(localPath).exists()) {
        next = VideoPlayerController.file(File(localPath));
      } else {
        final uri = Uri.tryParse(widget.url);
        if (uri == null || !uri.hasScheme) {
          throw const FormatException('Invalid GIF media URL');
        }
        next = VideoPlayerController.networkUrl(uri);
      }

      _hasDecoderSlot = await _GifVideoPlaybackPool.acquire(this);
      if (!_hasDecoderSlot || !mounted || !_canAnimate) {
        _releaseDecoderSlot();
        return;
      }

      if (!mounted || !_canAnimate) {
        await next.dispose();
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
    _GifVideoPlaybackPool.release(this);
  }

  Future<void> _disposeController() async {
    // Only the decoder belongs to this widget. The shared download continues
    // even when a message scrolls outside the viewport or its tile is disposed.
    _GifVideoPlaybackPool.cancel(this);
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
      unawaited(_prepareLocalPoster(path));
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

  void _togglePlayback() {    if (!widget.enableTapToPause) return;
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
    }
  }

  Widget _placeholder({
    bool showPlay = false,
    bool showDownload = false,
  }) {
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
        child: showPlay
            ? const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 38)
            : showDownload
                ? const Icon(Icons.download_rounded, color: Colors.white, size: 30)
                : _failed
                    ? const Icon(Icons.refresh_rounded, color: Colors.white, size: 30)
                    : const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 1.8),
                      ),
      ),
    );
  }

  Widget _buildPoster() {
    final preview = (widget.previewUrl ?? '').trim();
    if (preview.isEmpty) return _placeholder(
      showDownload: !widget.autoDownload && !widget.manualDownload && !_downloading,
    );
    return Image.network(
      preview,
      fit: widget.fit,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : _placeholder(
            showDownload: !widget.autoDownload && !widget.manualDownload && !_downloading,
          ),
      errorBuilder: (_, __, ___) => _placeholder(
        showDownload: !widget.autoDownload && !widget.manualDownload && !_downloading,
      ),
    );
  }

  Widget _buildImage() {
    final providedPath = widget.filePath?.trim() ?? '';
    final cachedPath = (_downloadedPath ?? '').trim();
    final providedFileExists =
        providedPath.isNotEmpty && File(providedPath).existsSync();
    final localPath = providedFileExists ? providedPath : cachedPath;
    if (localPath.isNotEmpty && File(localPath).existsSync()) {
      final posterPath = (_localPosterPath ?? '').trim();
      return Image.file(
        File(localPath),
        fit: widget.fit,
        cacheWidth: 720,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (frame != null) return child;
          if (posterPath.isNotEmpty && File(posterPath).existsSync()) {
            return Image.file(
              File(posterPath),
              fit: widget.fit,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
            );
          }
          return child;
        },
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
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    _posterGeneration++;
    WidgetsBinding.instance.removeObserver(this);
    _scrollPosition?.removeListener(_scheduleVisibilityCheck);
    _scrollPosition = null;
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
      media = _buildImage();
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.enableTapToPause ? _togglePlayback : null,
      child: Stack(
        fit: StackFit.expand,
        children: [
          media,
          if (widget.manualDownload && !hasLocalFile && !_ready && _visible && _appIsActive)
            Center(
              child: Material(
                color: Colors.black.withOpacity(.55),
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _downloading
                      ? () => ZenoraMediaTransferManager.instance.cancel(
                            _cacheKey.isNotEmpty ? _cacheKey : 'gif-' + widget.uploadId.toString(),
                          )
                      : _startManualDownload,
                  child: SizedBox(
                    width: 58, height: 58,
                    child: Center(
                      child: _downloading
                          ? SizedBox(
                              width: 35, height: 35,
                              child: CircularProgressIndicator(
                                value: _downloadProgress, strokeWidth: 2.8,
                                color: Colors.white, backgroundColor: Colors.white24,
                              ),
                            )
                          : Icon(_failed ? Icons.refresh_rounded : Icons.download_rounded,
                              color: Colors.white, size: 31),
                    ),
                  ),
                ),
              ),
            ),
          if (!widget.manualDownload && !widget.autoDownload && _isVideo && !_ready && !_downloading && !_failed && !_paused)
            Center(
              child: Container(
                width: 42, height: 42,
                decoration: BoxDecoration(color: Colors.black.withOpacity(.48), shape: BoxShape.circle),
                child: const Icon(Icons.download_rounded, color: Colors.white, size: 23),
              ),
            ),
          if (_downloading && !widget.manualDownload && !widget.autoDownload)
            Positioned(
              left: 0, right: 0, bottom: 0,
              child: LinearProgressIndicator(
                minHeight: 2, value: _downloadProgress,
                backgroundColor: Colors.black26,
                valueColor: AlwaysStoppedAnimation<Color>(Palette.accent),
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
