import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:telware_cross_platform/features/chat/utils/sticker_media_utils.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_alpha_skeleton.dart';

/// Shared sticker renderer for chat bubbles, Sticker Picker, pack tabs and
/// pack details. Downloads are delegated to the process-wide cache scheduler
/// in chat_utils.dart; animated playback is bounded by one app-wide coordinator.
class StickerMediaPreview extends StatefulWidget {
  const StickerMediaPreview({
    super.key,
    required this.url,
    this.filePath,
    this.animated = false,
    this.fit = BoxFit.contain,
    this.placeholderUrl,
    this.cacheIdentity = '',
    this.enabled = true,
    this.onFileReady,
  });

  final String url;
  final String? filePath;
  final bool animated;
  final BoxFit fit;
  final String? placeholderUrl;
  final String cacheIdentity;
  final bool enabled;
  final ValueChanged<String>? onFileReady;

  @override
  State<StickerMediaPreview> createState() => _StickerMediaPreviewState();
}

class _StickerMediaPreviewState extends State<StickerMediaPreview>
    with WidgetsBindingObserver {
  static const double _minimumVisibleFraction = .08;

  VideoPlayerController? _controller;
  final Key _visibilityKey = UniqueKey();
  Future<String?>? _assetFuture;
  Future<String?>? _posterFuture;
  Future<void>? _controllerInitialization;
  String? _cachedPath;
  String? _cachedPosterPath;
  double _viewportTop = double.infinity;
  bool _visible = false;
  bool _ready = false;
  bool _mediaFailed = false;
  int _retryCount = 0;
  Timer? _retryTimer;

  bool get _appIsActive =>
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  bool get _canPrepare =>
      mounted && widget.enabled && _visible && _appIsActive;

  String get _identity {
    final supplied = widget.cacheIdentity.trim();
    if (supplied.isNotEmpty) return supplied;
    final url = widget.url.trim();
    if (url.isNotEmpty) return url;
    return (widget.filePath ?? '').trim();
  }

  String get _mediaUrl => widget.url.trim();

  String get _posterUrl {
    final supplied = (widget.placeholderUrl ?? '').trim();
    if (supplied.isNotEmpty) return supplied;
    if (widget.animated) return stickerPreviewUrlFromMediaUrl(_mediaUrl);
    return _mediaUrl;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_restoreCachedFiles());
  }

  @override
  void didUpdateWidget(covariant StickerMediaPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    final providedPath = (widget.filePath ?? '').trim();
    final providedPathIsCurrent =
        providedPath.isNotEmpty && providedPath == _cachedPath;
    final sourceChanged = oldWidget.url != widget.url ||
        oldWidget.animated != widget.animated ||
        oldWidget.cacheIdentity != widget.cacheIdentity ||
        (oldWidget.filePath != widget.filePath && !providedPathIsCurrent);

    if (sourceChanged) {
      _resetMedia();
      unawaited(_restoreCachedFiles());
      _syncEligibility();
      return;
    }

    if (oldWidget.placeholderUrl != widget.placeholderUrl) {
      _posterFuture = null;
      _cachedPosterPath = null;
      unawaited(_restoreCachedFiles());
      if (_canPrepare &&
          _posterUrl.isNotEmpty &&
          _posterUrl != _mediaUrl) {
        unawaited(_ensurePosterCached());
      }
    }
    if (oldWidget.enabled != widget.enabled) {
      _syncEligibility();
    }
  }

  void _resetMedia() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _assetFuture = null;
    _posterFuture = null;
    _cachedPath = null;
    _cachedPosterPath = null;
    _ready = false;
    _mediaFailed = false;
    _retryCount = 0;
    _controllerInitialization = null;
    final oldController = _controller;
    _controller = null;
    if (oldController != null) unawaited(oldController.dispose());
    _StickerMediaPlaybackCoordinator.unregister(this);
  }

  void _handleVisibilityChanged(VisibilityInfo info) {
    final previousTop = _viewportTop;
    _viewportTop = info.visibleBounds.top;
    updateStickerDownloadPriority(_mediaUrl, _identity, _viewportTop);
    if (_posterUrl != _mediaUrl) {
      updateStickerDownloadPriority(_posterUrl, _identity, _viewportTop);
    }

    final nextVisible = info.visibleFraction >= _minimumVisibleFraction;
    if (nextVisible == _visible) {
      if (widget.animated && nextVisible) {
        _StickerMediaPlaybackCoordinator.updatePriority(this, _viewportTop);
      }
      return;
    }

    setState(() => _visible = nextVisible);
    if (!nextVisible && previousTop != double.infinity) {
      _retryTimer?.cancel();
      _retryTimer = null;
    }
    _syncEligibility();
  }

  void _syncEligibility() {
    if (!_canPrepare) {
      _StickerMediaPlaybackCoordinator.unregister(this);
      if (widget.animated) unawaited(_pauseController());
      return;
    }

    if (_posterUrl.isNotEmpty && _posterUrl != _mediaUrl) {
      unawaited(_ensurePosterCached());
    }

    if (widget.animated) {
      _StickerMediaPlaybackCoordinator.register(this, _viewportTop);
    } else {
      unawaited(_ensureCached());
    }
  }

  void _notifyFileReady(String path) {
    if (!mounted || path.isEmpty) return;
    widget.onFileReady?.call(path);
  }

  Future<String?> _ensureCached() {
    final currentPath = (_cachedPath ?? '').trim();
    if (currentPath.isNotEmpty && File(currentPath).existsSync()) {
      return Future<String?>.value(currentPath);
    }

    final providedPath = (widget.filePath ?? '').trim();
    if (providedPath.isNotEmpty && File(providedPath).existsSync()) {
      _cachedPath = providedPath;
      _notifyFileReady(providedPath);
      return Future<String?>.value(providedPath);
    }

    if (_mediaUrl.isEmpty) return Future<String?>.value(null);

    final existing = _assetFuture;
    if (existing != null) return existing;

    late final Future<String?> resolvedTask;
    resolvedTask = downloadAndSaveStickerFile(
      _mediaUrl,
      _identity,
      priority: _viewportTop,
    ).then((path) {
      if (path == null ||
          path.isEmpty ||
          !File(path).existsSync() ||
          !mounted) {
        if (_canPrepare) _scheduleRetry();
        return null;
      }
      if (path != _cachedPath) {
        setState(() => _cachedPath = path);
        _retryCount = 0;
        _mediaFailed = false;
        _notifyFileReady(path);
      }
      return path;
    }).whenComplete(() {
      if (identical(_assetFuture, resolvedTask)) _assetFuture = null;
    });
    _assetFuture = resolvedTask;
    return resolvedTask;
  }

  Future<void> _restoreCachedFiles() async {
    final mediaUrl = _mediaUrl;
    final identity = _identity;
    final posterUrl = _posterUrl;
    final providedPath = (widget.filePath ?? '').trim();

    try {
      final suppliedPath = providedPath.isNotEmpty &&
              await File(providedPath).exists()
          ? providedPath
          : null;
      final mediaPath = suppliedPath ??
          (mediaUrl.isEmpty
              ? null
              : await findCachedStickerFile(mediaUrl, identity));
      String? posterPath;
      if (posterUrl.isNotEmpty) {
        posterPath = posterUrl == mediaUrl
            ? mediaPath
            : await findCachedStickerFile(posterUrl, identity);
      }

      if (!mounted ||
          mediaUrl != _mediaUrl ||
          identity != _identity ||
          posterUrl != _posterUrl) {
        return;
      }

      if (mediaPath != _cachedPath ||
          posterPath != _cachedPosterPath) {
        setState(() {
          _cachedPath = mediaPath;
          _cachedPosterPath = posterPath;
        });
      }
      if (mediaPath != null) _notifyFileReady(mediaPath);
      if (_canPrepare && widget.animated && mediaPath != null) {
        _StickerMediaPlaybackCoordinator.register(this, _viewportTop);
      } else if (_canPrepare && !widget.animated && mediaPath == null) {
        unawaited(_ensureCached());
      }
    } catch (error) {
      debugPrint('Sticker media cache restore failed: $error');
    }
  }

  Future<String?> _ensurePosterCached() {
    final posterUrl = _posterUrl;
    if (posterUrl.isEmpty) return Future<String?>.value(null);
    if (posterUrl == _mediaUrl) return _ensureCached();

    final existingPath = (_cachedPosterPath ?? '').trim();
    if (existingPath.isNotEmpty && File(existingPath).existsSync()) {
      return Future<String?>.value(existingPath);
    }
    final existing = _posterFuture;
    if (existing != null) return existing;

    late final Future<String?> resolvedTask;
    resolvedTask = downloadAndSaveStickerFile(
      posterUrl,
      _identity,
      priority: _viewportTop,
    ).then((path) {
      if (path == null ||
          path.isEmpty ||
          !File(path).existsSync() ||
          !mounted) {
        return null;
      }
      if (path != _cachedPosterPath) {
        setState(() => _cachedPosterPath = path);
      }
      return path;
    }).whenComplete(() {
      if (identical(_posterFuture, resolvedTask)) _posterFuture = null;
    });
    _posterFuture = resolvedTask;
    return resolvedTask;
  }

  void _scheduleRetry() {
    if (!_canPrepare || _retryTimer != null || _retryCount >= 1) {
      if (_retryCount >= 1 && mounted && !_mediaFailed) {
        setState(() => _mediaFailed = true);
      }
      return;
    }
    _retryCount++;
    _retryTimer = Timer(const Duration(seconds: 3), () {
      _retryTimer = null;
      if (!_canPrepare || !mounted) return;
      _assetFuture = null;
      if (widget.animated) {
        _StickerMediaPlaybackCoordinator.refresh();
      } else {
        unawaited(_ensureCached());
      }
    });
  }

  Future<void> _prepareForSynchronizedPlayback() async {
    if (!_canPrepare || !widget.animated || _mediaFailed) return;

    try {
      final path = await _ensureCached();
      if (path == null || !_canPrepare) return;

      final controller = _controller;
      if (controller != null && controller.value.isInitialized) return;

      final pendingInitialization = _controllerInitialization;
      if (pendingInitialization != null) {
        await pendingInitialization;
        return;
      }

      final task = _initializeController(path);
      _controllerInitialization = task;
      try {
        await task;
      } finally {
        if (identical(_controllerInitialization, task)) {
          _controllerInitialization = null;
        }
      }
    } catch (error) {
      debugPrint('Animated sticker preparation failed: $error');
      await _handleCorruptMedia();
    }
  }

  Future<void> _initializeController(String path) async {
    if (!await File(path).exists()) {
      throw const FormatException('Cached WebM sticker is missing');
    }

    final next = VideoPlayerController.file(File(path));
    _controller = next;
    try {
      await next.initialize();
      if (!mounted || !identical(_controller, next)) {
        await next.dispose();
        return;
      }

      await next.setLooping(true);
      await next.setVolume(0);
      await next.pause();

      if (!mounted || !identical(_controller, next)) {
        await next.dispose();
        return;
      }
      setState(() => _ready = true);
    } catch (_) {
      if (identical(_controller, next)) {
        _controller = null;
        _ready = false;
      }
      await next.dispose();
      rethrow;
    }
  }

  Future<void> _handleCorruptMedia() async {
    final failedPath = _cachedPath;
    _controller = null;
    _ready = false;
    if (failedPath != null && _mediaUrl.isNotEmpty) {
      await invalidateCachedStickerFile(_mediaUrl, _identity);
    }
    if (!mounted) return;
    setState(() {
      _cachedPath = null;
      _mediaFailed = false;
    });
    _assetFuture = null;
    _scheduleRetry();
  }

  Future<void> _playPreparedController() async {
    if (!_canPrepare || !_ready) return;
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      if (!controller.value.isPlaying) await controller.play();
    } catch (error) {
      debugPrint('Animated sticker playback failed: $error');
      await _handleCorruptMedia();
    }
  }

  Future<void> _pauseController() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      if (controller.value.isPlaying) await controller.pause();
    } catch (error) {
      debugPrint('Animated sticker pause failed: $error');
    }
  }

  Future<void> _releaseController() async {
    final controller = _controller;
    _controller = null;
    _ready = false;
    if (mounted && controller != null) setState(() {});
    if (controller != null) {
      try {
        await controller.dispose();
      } catch (_) {}
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    _StickerMediaPlaybackCoordinator.setAppActive(active);
    if (!active) {
      unawaited(_pauseController());
    } else {
      _syncEligibility();
    }
  }

  Widget _placeholder() {
    final posterPath = _cachedPosterPath ??
        (_posterUrl == _mediaUrl ? _cachedPath : null);
    return StickerAlphaSkeleton(
      previewUrl: _posterUrl,
      previewPath: posterPath,
      fit: widget.fit,
    );
  }

  void _handleStaticDecodeError(Object error) {
    debugPrint('Sticker image decode failed: $error');
    if (_mediaFailed) return;
    final path = _cachedPath;
    _mediaFailed = true;
    unawaited(() async {
      if (path != null && _mediaUrl.isNotEmpty) {
        await invalidateCachedStickerFile(_mediaUrl, _identity);
      }
      if (!mounted) return;
      setState(() {
        _cachedPath = null;
        _mediaFailed = false;
      });
      _assetFuture = null;
      _retryCount = 0;
      _scheduleRetry();
    }());
    if (mounted) setState(() {});
  }

  Widget _buildStaticSticker() {
    final path = (_cachedPath ?? '').trim();
    if (path.isNotEmpty && File(path).existsSync()) {
      return Image.file(
        File(path),
        fit: widget.fit,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (frame == null && !wasSynchronouslyLoaded) return _placeholder();
          return child;
        },
        errorBuilder: (_, error, __) {
          _handleStaticDecodeError(error);
          return _placeholder();
        },
      );
    }
    return _placeholder();
  }

  Widget _buildAnimatedSticker() {
    final controller = _controller;
    if (_ready &&
        controller != null &&
        controller.value.isInitialized) {
      final width = controller.value.size.width;
      final height = controller.value.size.height;
      return FittedBox(
        fit: widget.fit,
        child: SizedBox(
          width: width > 0 ? width : 1,
          height: height > 0 ? height : 1,
          child: VideoPlayer(controller),
        ),
      );
    }
    return _placeholder();
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _StickerMediaPlaybackCoordinator.unregister(this);
    final controller = _controller;
    _controller = null;
    if (controller != null) unawaited(controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Widget media;
    if (_mediaFailed) {
      media = const SizedBox(
        width: 200,
        height: 200,
        child: Center(child: Icon(Icons.broken_image_outlined)),
      );
    } else if (widget.animated) {
      media = _buildAnimatedSticker();
    } else {
      media = _buildStaticSticker();
    }

    return VisibilityDetector(
      key: _visibilityKey,
      onVisibilityChanged: _handleVisibilityChanged,
      child: media,
    );
  }
}

/// One playback budget for the entire app, including chat, Picker and pack
/// sheets. Only the three nearest visible WebM stickers own active decoders.
class _StickerMediaPlaybackCoordinator {
  static const int _maxActivePlayers = 3;

  static final Map<_StickerMediaPreviewState, double> _visible =
      <_StickerMediaPreviewState, double>{};
  static Timer? _settleTimer;
  static int _revision = 0;
  static bool _processing = false;
  static bool _appActive = true;

  static void register(_StickerMediaPreviewState state, double viewportTop) {
    final wasVisible = _visible.containsKey(state);
    _visible[state] = viewportTop;
    if (!wasVisible) _scheduleBatch(pauseVisible: false);
  }

  static void updatePriority(
    _StickerMediaPreviewState state,
    double viewportTop,
  ) {
    final previous = _visible[state];
    if (previous == null) return;
    _visible[state] = viewportTop;
    if ((previous - viewportTop).abs() >= 48) {
      _scheduleBatch(pauseVisible: false);
    }
  }

  static void unregister(_StickerMediaPreviewState state) {
    final wasVisible = _visible.remove(state) != null;
    if (wasVisible) {
      unawaited(state._releaseController());
      _scheduleBatch(pauseVisible: false);
    }
  }

  static void refresh() {
    if (!_appActive) return;
    _scheduleBatch(pauseVisible: false);
  }

  static void setAppActive(bool active) {
    if (_appActive == active) return;
    _appActive = active;
    _revision++;
    _settleTimer?.cancel();
    _settleTimer = null;
    if (!active) {
      for (final state in _visible.keys.toList(growable: false)) {
        unawaited(state._pauseController());
      }
    } else {
      _scheduleBatch();
    }
  }

  static void _scheduleBatch({bool pauseVisible = true}) {
    _revision++;
    _settleTimer?.cancel();
    if (pauseVisible) {
      for (final state in _visible.keys.toList(growable: false)) {
        unawaited(state._pauseController());
      }
    }
    _settleTimer = Timer(const Duration(milliseconds: 120), () {
      _settleTimer = null;
      unawaited(_prepareAndStartVisibleBatch());
    });
  }

  static Future<void> _prepareAndStartVisibleBatch() async {
    if (_processing || !_appActive) return;
    _processing = true;
    try {
      while (_appActive) {
        final batchRevision = _revision;
        final ordered = _visible.entries.toList(growable: false)
          ..sort((a, b) => a.value.compareTo(b.value));

        for (var index = 0; index < ordered.length; index++) {
          if (batchRevision != _revision) break;
          final state = ordered[index].key;
          if (index >= _maxActivePlayers || !state._canPrepare) {
            await state._releaseController();
            continue;
          }
          await state._prepareForSynchronizedPlayback();
        }

        if (!_appActive) break;
        if (batchRevision != _revision) continue;

        final readyStates = ordered
            .take(_maxActivePlayers)
            .map((entry) => entry.key)
            .where((state) => state._canPrepare)
            .toList(growable: false);
        await Future.wait(
          readyStates.map((state) => state._playPreparedController()),
        );
        if (batchRevision == _revision) break;
      }
    } finally {
      // Every visibility change increments _revision. The loop above consumes
      // those changes before exiting, so an unconditional follow-up timer here
      // would create a permanent playback scheduling loop on tall grids.
      _processing = false;
    }
  }
}