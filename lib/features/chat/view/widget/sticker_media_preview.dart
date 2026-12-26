import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:telware_cross_platform/features/chat/utils/sticker_media_utils.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_alpha_skeleton.dart';

/// Shared sticker renderer for the picker and pack sheet.
///
/// Asset loading is coordinated independently from widget visibility. A
/// completed file remains in the durable sticker cache even if its grid cell
/// is recycled by a lazy sliver. WebM decoders are prepared in viewport order
/// and started as one batch after every currently visible WebM is ready.
class StickerMediaPreview extends StatefulWidget {
  const StickerMediaPreview({
    super.key,
    required this.url,
    this.animated = false,
    this.fit = BoxFit.contain,
    this.placeholderUrl,
    this.cacheIdentity = '',
    this.enabled = true,
  });

  final String url;
  final bool animated;
  final BoxFit fit;
  final String? placeholderUrl;
  final String cacheIdentity;
  final bool enabled;

  @override
  State<StickerMediaPreview> createState() => _StickerMediaPreviewState();
}

class _StickerMediaPreviewState extends State<StickerMediaPreview>
    with WidgetsBindingObserver {
  static const double _minimumVisibleFraction = .08;

  VideoPlayerController? _controller;
  final Key _visibilityKey = UniqueKey();
  Object _loadOwner = Object();
  Object _posterLoadOwner = Object();
  Future<String?>? _assetFuture;
  Future<String?>? _posterFuture;
  Future<void>? _controllerInitialization;
  String? _cachedPath;
  String? _cachedPosterPath;
  double _viewportTop = double.infinity;
  bool _visible = false;
  bool _ready = false;

  bool get _appIsActive =>
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  bool get _canPrepare =>
      mounted && widget.enabled && _visible && _appIsActive;

  String get _identity => widget.cacheIdentity.trim().isNotEmpty
      ? widget.cacheIdentity.trim()
      : widget.url.trim();

  String get _assetKey => '$_identity::${widget.url.trim()}';

  String get _posterUrl {
    final supplied = (widget.placeholderUrl ?? '').trim();
    if (supplied.isNotEmpty) return supplied;
    return widget.animated
        ? stickerPreviewUrlFromMediaUrl(widget.url)
        : widget.url.trim();
  }

  String get _posterCacheKey => 'poster::$_identity::$_posterUrl';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_restoreCachedFiles());
  }

  @override
  void didUpdateWidget(covariant StickerMediaPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.animated != widget.animated ||
        oldWidget.cacheIdentity != widget.cacheIdentity) {
      _resetMedia();
      unawaited(_restoreCachedFiles());
      _syncEligibility();
      return;
    }
    if (oldWidget.placeholderUrl != widget.placeholderUrl) {
      _StickerMediaAssetLoadQueue.cancelPending(_posterLoadOwner);
      _posterLoadOwner = Object();
      _posterFuture = null;
      _cachedPosterPath = null;
      unawaited(_restoreCachedFiles());
      if (_canPrepare && _posterUrl.isNotEmpty && _posterUrl != widget.url.trim()) {
        unawaited(_ensurePosterCached());
      }
    }
    if (oldWidget.enabled != widget.enabled) {
      _syncEligibility();
    }
  }

  void _resetMedia() {
    _StickerMediaAssetLoadQueue.cancelPending(_loadOwner);
    _StickerMediaAssetLoadQueue.cancelPending(_posterLoadOwner);
    _StickerMediaPlaybackCoordinator.unregister(this);
    _loadOwner = Object();
    _posterLoadOwner = Object();
    _assetFuture = null;
    _posterFuture = null;
    _cachedPath = null;
    _cachedPosterPath = null;
    _ready = false;
    _controllerInitialization = null;
    final oldController = _controller;
    _controller = null;
    if (oldController != null) unawaited(oldController.dispose());
  }

  void _handleVisibilityChanged(VisibilityInfo info) {
    _viewportTop = info.visibleBounds.top;
    _StickerMediaAssetLoadQueue.updatePriority(_loadOwner, _viewportTop);
    _StickerMediaAssetLoadQueue.updatePriority(_posterLoadOwner, _viewportTop);

    final nextVisible = info.visibleFraction >= _minimumVisibleFraction;
    if (nextVisible == _visible) {
      if (widget.animated && nextVisible) {
        _StickerMediaPlaybackCoordinator.updatePriority(this, _viewportTop);
      }
      return;
    }

    setState(() => _visible = nextVisible);
    _syncEligibility();
  }

  void _syncEligibility() {
    if (!_canPrepare) {
      _StickerMediaAssetLoadQueue.cancelPending(_loadOwner);
      _StickerMediaAssetLoadQueue.cancelPending(_posterLoadOwner);
      _StickerMediaPlaybackCoordinator.unregister(this);
      if (widget.animated) unawaited(_pauseController());
      return;
    }
    if (_posterUrl.isNotEmpty && _posterUrl != widget.url.trim()) {
      unawaited(_ensurePosterCached().then<void>((_) {}).catchError((Object error) {
        debugPrint('Sticker poster cache load failed: $error');
      }));
    }
    if (widget.animated) {
      _StickerMediaPlaybackCoordinator.register(this, _viewportTop);
    } else {
      unawaited(_ensureCached().then<void>((_) {}).catchError((Object error) {
        debugPrint('Static sticker cache load failed: $error');
      }));
    }
  }

  Future<String?> _ensureCached() {
    final currentPath = (_cachedPath ?? '').trim();
    if (currentPath.isNotEmpty && File(currentPath).existsSync()) {
      return Future<String?>.value(currentPath);
    }

    final existing = _assetFuture;
    if (existing != null) return existing;

    final requestOwner = _loadOwner;
    final task = _StickerMediaAssetLoadQueue.load(
      owner: requestOwner,
      url: widget.url,
      identity: _identity,
      cacheKey: _assetKey,
      priority: _viewportTop,
    );
    late final Future<String?> resolvedTask;
    resolvedTask = task.then((path) {
      if (path == null || !File(path).existsSync() || !identical(_loadOwner, requestOwner)) return null;
      if (mounted && path != _cachedPath) {
        setState(() {
          _cachedPath = path;
        });
      } else {
        _cachedPath = path;
      }
      return path;
    }).whenComplete(() {
      if (identical(_assetFuture, resolvedTask)) _assetFuture = null;
    });
    _assetFuture = resolvedTask;
    return resolvedTask;
  }

  Future<void> _restoreCachedFiles() async {
    final mediaOwner = _loadOwner;
    final posterOwner = _posterLoadOwner;
    final mediaUrl = widget.url.trim();
    final identity = _identity;
    final posterUrl = _posterUrl;

    try {
      final mediaPath = await findCachedStickerFile(mediaUrl, identity);
      String? posterPath;
      if (posterUrl.isNotEmpty) {
        posterPath = posterUrl == mediaUrl
            ? mediaPath
            : await findCachedStickerFile(posterUrl, identity);
      }

      if (!mounted ||
          !identical(_loadOwner, mediaOwner) ||
          !identical(_posterLoadOwner, posterOwner)) return;

      if (mediaPath != _cachedPath || posterPath != _cachedPosterPath) {
        setState(() {
          _cachedPath = mediaPath;
          _cachedPosterPath = posterPath;
        });
      }
    } catch (error) {
      debugPrint('Sticker media cache restore failed: $error');
    }
  }

  Future<String?> _ensurePosterCached() {
    final posterUrl = _posterUrl;
    if (posterUrl.isEmpty) return Future<String?>.value(null);
    if (posterUrl == widget.url.trim()) return _ensureCached();

    final existingPath = (_cachedPosterPath ?? '').trim();
    if (existingPath.isNotEmpty && File(existingPath).existsSync()) {
      return Future<String?>.value(existingPath);
    }
    final existing = _posterFuture;
    if (existing != null) return existing;

    final requestOwner = _posterLoadOwner;
    final task = _StickerMediaAssetLoadQueue.load(
      owner: requestOwner,
      url: posterUrl,
      identity: _identity,
      cacheKey: _posterCacheKey,
      priority: _viewportTop,
    );
    late final Future<String?> resolvedTask;
    resolvedTask = task.then((path) {
      if (path == null ||
          !File(path).existsSync() ||
          !identical(_posterLoadOwner, requestOwner)) return null;
      if (mounted && path != _cachedPosterPath) {
        setState(() => _cachedPosterPath = path);
      } else {
        _cachedPosterPath = path;
      }
      return path;
    }).whenComplete(() {
      if (identical(_posterFuture, resolvedTask)) _posterFuture = null;
    });
    _posterFuture = resolvedTask;
    return resolvedTask;
  }

  Future<void> _prepareForSynchronizedPlayback() async {
    if (!_canPrepare || !widget.animated) return;

    try {
      final path = await _ensureCached();
      if (path == null || !_canPrepare) {
        return;
      }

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
      setState(() {
        _ready = true;
      });
    } catch (_) {
      if (identical(_controller, next)) {
        _controller = null;
        _ready = false;
      }
      await next.dispose();
      rethrow;
    }
  }

  Future<void> _playPreparedController() async {
    if (!_canPrepare || !_ready) return;
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      if (!controller.value.isPlaying) await controller.play();
    } catch (error) {
      debugPrint('Animated sticker playback failed: $error');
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
        (_posterUrl == widget.url.trim() ? _cachedPath : null);
    return StickerAlphaSkeleton(
      previewUrl: _posterUrl,
      previewPath: posterPath,
      fit: widget.fit,
    );
  }

  Widget _buildStaticSticker() {
    final path = (_cachedPath ??
            _StickerMediaAssetLoadQueue.cachedPathFor(_assetKey) ??
            '')
        .trim();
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
        errorBuilder: (_, __, ___) => _placeholder(),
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
    WidgetsBinding.instance.removeObserver(this);
    _StickerMediaAssetLoadQueue.cancelPending(_loadOwner);
    _StickerMediaAssetLoadQueue.cancelPending(_posterLoadOwner);
    _StickerMediaPlaybackCoordinator.unregister(this);
    final controller = _controller;
    _controller = null;
    if (controller != null) unawaited(controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Widget media;
    if (widget.url.trim().isEmpty) {
      media = _placeholder();
    } else if (widget.animated) {
      // A paused decoder keeps its last frame visible when a cell leaves the
      // viewport; visibility affects playback, never the rendered content.
      media = _buildAnimatedSticker();
    } else {
      // Keep loaded raster stickers rendered while their cells are off-screen.
      media = _buildStaticSticker();
    }

    return VisibilityDetector(
      key: _visibilityKey,
      onVisibilityChanged: _handleVisibilityChanged,
      child: media,
    );
  }
}

/// Bounded, viewport-prioritized asset loading. A transfer that has already
/// started is allowed to finish and populate the durable cache after its cell
/// scrolls away; only requests that have not started can be withdrawn.
class _StickerMediaAssetLoadQueue {
  static const int _maxConcurrentLoads = 3;
  static const List<Duration> _retryDelays = <Duration>[
    Duration(milliseconds: 350),
    Duration(milliseconds: 900),
  ];

  static final Map<Object, _StickerAssetLoadRequest> _requests =
      <Object, _StickerAssetLoadRequest>{};
  static final List<_StickerAssetLoadRequest> _pending =
      <_StickerAssetLoadRequest>[];
  static const int _knownPathCapacity = 384;
  static final LinkedHashMap<String, String> _knownPaths = LinkedHashMap<String, String>();
  static int _activeLoads = 0;
  static int _sequence = 0;

  static String? cachedPathFor(String cacheKey) {
    final path = _knownPaths.remove(cacheKey);
    if (path == null || !File(path).existsSync()) return null;
    _knownPaths[cacheKey] = path;
    return path;
  }

  static Future<String?> load({
    required Object owner,
    required String url,
    required String identity,
    required String cacheKey,
    required double priority,
  }) {
    final knownPath = _knownPaths.remove(cacheKey);
    if (knownPath != null && File(knownPath).existsSync()) {
      _knownPaths[cacheKey] = knownPath;
      return Future<String?>.value(knownPath);
    }

    final existing = _requests[owner];
    if (existing != null) {
      existing.priority = priority;
      return existing.completer.future;
    }

    final request = _StickerAssetLoadRequest(
      owner: owner,
      url: url,
      identity: identity,
      cacheKey: cacheKey,
      priority: priority,
      sequence: _sequence++,
    );
    _requests[owner] = request;
    _pending.add(request);
    _pump();
    return request.completer.future;
  }

  static void updatePriority(Object owner, double priority) {
    final request = _requests[owner];
    if (request == null || request.started) return;
    request.priority = priority;
  }

  static void cancelPending(Object owner) {
    final request = _requests[owner];
    if (request == null || request.started) return;
    _pending.remove(request);
    _requests.remove(owner);
    if (!request.completer.isCompleted) request.completer.complete(null);
    _pump();
  }

  static void _pump() {
    while (_activeLoads < _maxConcurrentLoads && _pending.isNotEmpty) {
      _pending.sort((a, b) {
        final byViewport = a.priority.compareTo(b.priority);
        return byViewport != 0 ? byViewport : a.sequence.compareTo(b.sequence);
      });
      final request = _pending.removeAt(0);
      if (_requests[request.owner] != request) continue;
      request.started = true;
      _activeLoads++;
      unawaited(_run(request));
    }
  }

  static Future<void> _run(_StickerAssetLoadRequest request) async {
    String? cachedPath;
    try {
      for (var attempt = 0; attempt <= _retryDelays.length; attempt++) {
        try {
          cachedPath = await downloadAndSaveStickerFile(
            request.url,
            request.identity,
          );
        } catch (error) {
          debugPrint('Sticker asset load attempt ' + (attempt + 1).toString() + ' failed: ' + error.toString());
        }

        if (cachedPath != null &&
            cachedPath!.isNotEmpty &&
            await File(cachedPath!).exists()) {
          _knownPaths.remove(request.cacheKey);
          _knownPaths[request.cacheKey] = cachedPath!;
          while (_knownPaths.length > _knownPathCapacity) {
            _knownPaths.remove(_knownPaths.keys.first);
          }
          break;
        }
        cachedPath = null;
        if (attempt < _retryDelays.length) {
          await Future<void>.delayed(_retryDelays[attempt]);
        }
      }
    } finally {
      if (_requests[request.owner] == request) {
        _requests.remove(request.owner);
      }
      if (!request.completer.isCompleted) {
        request.completer.complete(cachedPath);
      }
      _activeLoads = (_activeLoads - 1).clamp(0, _maxConcurrentLoads).toInt();
      _pump();
    }
  }
}

class _StickerAssetLoadRequest {
  _StickerAssetLoadRequest({
    required this.owner,
    required this.url,
    required this.identity,
    required this.cacheKey,
    required this.priority,
    required this.sequence,
  });

  final Object owner;
  final String url;
  final String identity;
  final String cacheKey;
  final int sequence;
  final Completer<String?> completer = Completer<String?>();
  double priority;
  bool started = false;
}

/// Coordinates all currently visible WebM cells. When visibility changes, the
/// visible batch is paused, newly visible files/controllers are prepared one
/// by one from top to bottom, and the complete ready set is started together.
class _StickerMediaPlaybackCoordinator {
  static final Map<_StickerMediaPreviewState, double> _visible =
      <_StickerMediaPreviewState, double>{};
  static Timer? _settleTimer;
  static int _revision = 0;
  static bool _processing = false;
  static bool _appActive = true;

  static void register(_StickerMediaPreviewState state, double viewportTop) {
    final wasVisible = _visible.containsKey(state);
    _visible[state] = viewportTop;
    // New tiles join the next sequential preparation pass without interrupting
    // players that are still inside the viewport. On the first open, no player
    // is active yet, so the complete initial visible set still starts together.
    if (!wasVisible) _scheduleBatch(pauseVisible: false);
  }

  static void updatePriority(
    _StickerMediaPreviewState state,
    double viewportTop,
  ) {
    if (_visible.containsKey(state)) _visible[state] = viewportTop;
  }

  static void unregister(_StickerMediaPreviewState state) {
    final wasVisible = _visible.remove(state) != null;
    if (wasVisible) {
      // Only the tile leaving the viewport is paused. Remaining visible
      // players keep running; their synchronized start is not disturbed.
      unawaited(state._pauseController());
      _scheduleBatch(pauseVisible: false);
    }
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

        for (final entry in ordered) {
          if (batchRevision != _revision) break;
          if (!entry.key._canPrepare) continue;
          await entry.key._prepareForSynchronizedPlayback();
        }

        if (!_appActive) break;
        if (batchRevision != _revision) continue;

        final readyStates = _visible.keys
            .where((state) => state._canPrepare)
            .toList(growable: false);
        await Future.wait(
          readyStates.map((state) => state._playPreparedController()),
        );
        if (batchRevision == _revision) break;
      }
    } finally {
      _processing = false;
    }
  }
}
