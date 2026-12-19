import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:video_player/video_player.dart';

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
    this.autoDownload = false,
    this.onTap,
  });

  final String url;
  final String mime;
  final String fileName;
  final String? filePath;
  final String? downloadUrl;
  final String? previewUrl;
  final int uploadId;
  final BoxFit fit;
  final bool autoDownload;
  final VoidCallback? onTap;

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
  bool _initializing = false;
  bool _visibilityCheckScheduled = false;
  bool _hasDecoderSlot = false;
  bool _downloading = false;
  double? _downloadProgress;
  String? _downloadedPath;
  Duration _resumePosition = Duration.zero;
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

  bool get _canAnimate => _visible && _appIsActive;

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
      _failed = false;
      _ready = false;
      _downloading = false;
      _downloadProgress = null;
      _downloadedPath = null;
      _downloadFuture = null;
      unawaited(_disposeController(preservePosition: false));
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
      if (widget.autoDownload &&
          _canAnimate &&
          _downloadedPath == null &&
          !_initializing &&
          !_failed) {
        unawaited(_downloadImageMedia());
      }
      return;
    }
    if (_canAnimate) {
      if (_controller == null && !_initializing && !_failed) {
        unawaited(_initialize());
      } else if (_ready && _controller != null &&
          !_controller!.value.isPlaying) {
        unawaited(_controller!.play());
      }
    } else {
      unawaited(_disposeController());
    }
  }

  Future<String?> _ensureDownloadedMedia() async {
    final localPath = widget.filePath?.trim() ?? '';
    if (localPath.isNotEmpty &&
        await File(localPath).exists() &&
        await File(localPath).length() > 0) {
      return localPath;
    }

    final completedPath = (_downloadedPath ?? '').trim();
    if (completedPath.isNotEmpty &&
        await File(completedPath).exists() &&
        await File(completedPath).length() > 0) {
      return completedPath;
    }

    final protectedUrl = (widget.downloadUrl ?? '').trim();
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
      if (path == null) {
        throw const FormatException('Protected GIF download URL is unavailable');
      }
      if (mounted) {
        setState(() {
          _downloadedPath = path;
          _failed = false;
        });
      }
    } catch (error) {
      final cancelled = error is DioException && error.type == DioExceptionType.cancel;
      debugPrint('GIF image download failed: ' + error.toString());
      if (mounted && _canAnimate) setState(() => _failed = !cancelled);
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
      if (!mounted || !_canAnimate) return;

      if (localPath == null ||
          !await File(localPath).exists() ||
          await File(localPath).length() <= 0) {
        throw const FormatException('GIF download did not produce a complete local file');
      }
      next = VideoPlayerController.file(File(localPath));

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
      if (_resumePosition > Duration.zero &&
          (_resumePosition < next.value.duration || next.value.duration == Duration.zero)) {
        await next.seekTo(_resumePosition);
      }
      _resumePosition = Duration.zero;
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
      final cancelled = error is DioException && error.type == DioExceptionType.cancel;
      if (mounted && _canAnimate) {
        setState(() {
          _failed = !cancelled;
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

  Future<void> _disposeController({bool preservePosition = true}) async {
    // The completed file remains cached. Preserve the playback timestamp when
    // visibility or app lifecycle releases a decoder so it can resume smoothly.
    _GifVideoPlaybackPool.cancel(this);
    final current = _controller;
    _controller = null;
    _ready = false;
    if (current != null && preservePosition) {
      _resumePosition = current.value.position;
    }
    _releaseDecoderSlot();
    if (current != null) await current.dispose();
  }

  void _cancelDownload() {
    final key = _cacheKey;
    if (key.isNotEmpty) ZenoraMediaTransferManager.instance.cancel(key);
  }

  void _handleTap() {
    if (_failed && widget.autoDownload) {
      setState(() {
        _failed = false;
        _downloadProgress = null;
      });
      _syncPlayback();
      return;
    }
    widget.onTap?.call();
  }

  Widget _placeholder({
    bool showPlay = false,
    bool showDownload = false,
  }) =>
      ColoredBox(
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

  Widget _buildPoster() {
    final preview = (widget.previewUrl ?? '').trim();
    if (preview.isEmpty) return _placeholder(showDownload: !_downloading);
    return Image.network(
      preview,
      fit: widget.fit,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : _placeholder(showDownload: !_downloading),
      errorBuilder: (_, __, ___) => _placeholder(showDownload: !_downloading),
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

    if (widget.autoDownload) return _buildPoster();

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
    WidgetsBinding.instance.removeObserver(this);
    _scrollPosition?.removeListener(_scheduleVisibilityCheck);
    _scrollPosition = null;
    unawaited(_disposeController(preservePosition: false));
    super.dispose();
  }

  Widget _downloadProgressControl() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _cancelDownload,
      child: Container(
        width: 54,
        height: 54,
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(.52),
          shape: BoxShape.circle,
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox(
              width: 34,
              height: 34,
              child: CircularProgressIndicator(
                value: _downloadProgress,
                strokeWidth: 2.4,
                backgroundColor: Colors.white24,
                valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
              ),
            ),
            const Icon(Icons.close_rounded, color: Colors.white, size: 17),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.url.isEmpty &&
        (widget.filePath ?? '').isEmpty &&
        (widget.downloadUrl ?? '').isEmpty) {
      return _placeholder();
    }

    Widget media;
    if (!_visible || !_appIsActive) {
      media = _buildPoster();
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
      onTap: widget.onTap == null && !_failed ? null : _handleTap,
      child: Stack(
        fit: StackFit.expand,
        children: [
          media,
          if (_downloading)
            Center(child: _downloadProgressControl())
          else if (_failed)
            const Center(
              child: Icon(Icons.refresh_rounded, color: Colors.white, size: 34),
            )
          else if (widget.autoDownload &&
              _downloadedPath == null &&
              !_ready &&
              _visible)
            Center(
              child: Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(.48),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.download_rounded, color: Colors.white, size: 23),
              ),
            ),
        ],
      ),
    );
  }
}
