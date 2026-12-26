import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:telware_cross_platform/features/chat/utils/sticker_media_utils.dart';

/// Sticker renderer shared by the picker and pack sheet.
///
/// Both raster and WebM files go through downloadAndSaveStickerFile. That is
/// the same durable cache used by StickerMessageWidget, so opening a sticker
/// from the picker and later viewing it in chat does not create another copy
/// or another transfer.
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

  /// Use the exact sticker token passed to StickerMessageWidget (for example
  /// "pack-name/sticker.webp") so every surface resolves to the same cache key.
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
  Future<String?>? _cacheFuture;
  String? _cachedPath;
  bool _visible = false;
  double _visibleFraction = 0;
  bool _ready = false;
  bool _failed = false;
  bool _loading = false;
  bool _initializing = false;
  bool _hasDecoderSlot = false;
  int _requestGeneration = 0;

  bool get _appIsActive =>
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  bool get _canRender => widget.enabled && _visible && _appIsActive;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(covariant StickerMediaPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.animated != widget.animated ||
        oldWidget.cacheIdentity != widget.cacheIdentity) {
      _resetMedia();
      _StickerVideoPlaybackPool.updateVisibility(
        this, _visible && widget.animated && widget.enabled && _appIsActive, _visibleFraction,
      );
      _syncMedia();
    } else if (oldWidget.enabled != widget.enabled) {
      _StickerVideoPlaybackPool.updateVisibility(
        this, _visible && widget.enabled && widget.animated && _appIsActive, _visibleFraction,
      );
      _syncMedia();
    }
  }

  void _resetMedia() {
    _requestGeneration++;
    _StickerVideoPlaybackPool.cancel(this);
    unawaited(_disposeController());
    _cachedPath = null;
    _cacheFuture = null;
    _ready = false;
    _failed = false;
  }

  void _handleVisibilityChanged(VisibilityInfo info) {
    final visible = info.visibleFraction >= _minimumVisibleFraction;
    _visibleFraction = info.visibleFraction;
    if (visible == _visible) {
      _StickerVideoPlaybackPool.updateVisibility(
        this, visible && widget.animated && widget.enabled && _appIsActive, _visibleFraction,
      );
      return;
    }
    setState(() => _visible = visible);
    _StickerVideoPlaybackPool.updateVisibility(
      this, visible && widget.animated && widget.enabled && _appIsActive, _visibleFraction,
    );
    if (visible) {
      _syncMedia();
    } else {
      // Pause without destroying the prepared controller or its last frame.
      final controller = _controller;
      if (controller != null && controller.value.isInitialized) {
        unawaited(controller.pause());
      }
    }
  }

  Future<String?> _ensureCached() {
    final localPath = (_cachedPath ?? '').trim();
    if (localPath.isNotEmpty && File(localPath).existsSync()) {
      return Future<String?>.value(localPath);
    }

    final existing = _cacheFuture;
    if (existing != null) return existing;

    final identity = widget.cacheIdentity.trim().isNotEmpty
        ? widget.cacheIdentity.trim()
        : widget.url;
    final task = downloadAndSaveStickerFile(widget.url, identity);
    _cacheFuture = task;
    return task.whenComplete(() {
      if (identical(_cacheFuture, task)) _cacheFuture = null;
    });
  }

  void _syncMedia() {
    if (!widget.enabled || !_visible || !_appIsActive || widget.url.trim().isEmpty) {
      if (widget.animated && _controller != null) unawaited(_controller!.pause());
      return;
    }
    if (_failed) _failed = false;

    final localPath = (_cachedPath ?? '').trim();
    if (localPath.isNotEmpty && File(localPath).existsSync()) {
      if (widget.animated) {
        if (_controller == null && !_initializing) {
          unawaited(_initializeVideo(localPath));
        } else if (_ready && _controller != null) {
          _StickerVideoPlaybackPool.requestSynchronizedStart(this);
        }
      }
      return;
    }

    if (!_loading) unawaited(_loadIntoSharedCache());
  }

  Future<void> _loadIntoSharedCache() async {
    if (_loading || !_canRender || widget.url.trim().isEmpty) return;
    _loading = true;
    final generation = _requestGeneration;
    var downloadSlot = false;
    try {
      await _StickerMediaDownloadQueue.acquire(this, _visibleFraction);
      downloadSlot = true;
      String? path;
      Object? lastError;
      for (var attempt = 0; attempt < 3 && path == null; attempt++) {
        try {
          path = await _ensureCached();
          if (path == null) lastError = const FormatException('Sticker download returned no file');
        } catch (error) {
          lastError = error;
          if (attempt < 2) await Future<void>.delayed(Duration(milliseconds: 350 * (attempt + 1)));
        }
      }
      if (path == null && lastError != null) throw lastError;
      if (path == null || !await File(path).exists()) {
        throw const FormatException('Sticker cache did not produce a local file');
      }
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _cachedPath = path;
        _failed = false;
      });
      if (widget.animated && _canRender) {
        await _initializeVideo(path);
      }
    } catch (error) {
      if (widget.animated) _StickerVideoPlaybackPool.markUnavailable(this);
      debugPrint('Sticker preview cache load failed: $error');
      if (mounted && generation == _requestGeneration && _canRender) {
        setState(() => _failed = true);
      }
    } finally {
      if (downloadSlot) _StickerMediaDownloadQueue.release(this);
      _loading = false;
      if (mounted && generation != _requestGeneration) _syncMedia();
    }
  }

  Future<void> _initializeVideo(String path) async {
    if (_initializing ||
        !_canRender ||
        !widget.animated ||
        _failed ||
        _controller != null) {
      return;
    }

    _initializing = true;
    final generation = _requestGeneration;
    VideoPlayerController? next;
    try {
      final granted = await _StickerVideoPlaybackPool.acquire(this, _visibleFraction);
      if (!granted) return;
      _hasDecoderSlot = true;

      if (!mounted || !_canRender || generation != _requestGeneration) {
        _releaseDecoderSlot();
        return;
      }

      if (!await File(path).exists()) {
        throw const FormatException('Cached WebM sticker is missing');
      }

      next = VideoPlayerController.file(File(path));
      _controller = next;
      await next.initialize();
      if (!mounted ||
          generation != _requestGeneration ||
          !identical(_controller, next) ||
          !_canRender) {
        await next.dispose();
        if (identical(_controller, next)) _controller = null;
        return;
      }

      await next.setLooping(true);
      await next.setVolume(0);
      if (!mounted || generation != _requestGeneration ||
          !identical(_controller, next) || !_canRender) {
        await next.dispose();
        if (identical(_controller, next)) _controller = null;
        return;
      }

      setState(() {
        _ready = true;
        _failed = false;
      });
      _StickerVideoPlaybackPool.markPrepared(this, () async {
        final current = _controller;
        if (!mounted || !widget.enabled || !_visible || !_appIsActive || current == null || !current.value.isInitialized) return;
        await current.play();
      });
      _StickerVideoPlaybackPool.requestSynchronizedStart(this);
    } catch (error) {
      _StickerVideoPlaybackPool.markUnavailable(this);
      debugPrint('Animated sticker preview initialization failed: $error');
      if (mounted && generation == _requestGeneration && _canRender) {
        setState(() => _failed = true);
      }
      await next?.dispose();
      if (identical(_controller, next)) _controller = null;
    } finally {
      _initializing = false;
      _StickerVideoPlaybackPool.finishPreparation(this);
      if (_controller == null) _releaseDecoderSlot();
      if (mounted && ((generation != _requestGeneration) ||
          (_canRender && widget.animated && _controller == null && !_failed))) {
        _syncMedia();
      }
    }
  }

  void _releaseDecoderSlot() {
    if (!_hasDecoderSlot) return;
    _hasDecoderSlot = false;
  }

  Future<void> _disposeController() async {
    _StickerVideoPlaybackPool.cancel(this);
    final current = _controller;
    _controller = null;
    _ready = false;
    _releaseDecoderSlot();
    if (current != null) await current.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _StickerVideoPlaybackPool.updateVisibility(
        this, _visible && widget.animated && widget.enabled, _visibleFraction,
      );
      _syncMedia();
    } else {
      _StickerVideoPlaybackPool.updateVisibility(this, false, _visibleFraction);
      if (_controller != null) unawaited(_controller!.pause());
      if (mounted) setState(() {});
    }
  }

  Widget _placeholder() {
    final suppliedPreview = (widget.placeholderUrl ?? '').trim();
    final preview = suppliedPreview.isNotEmpty
        ? suppliedPreview
        : (widget.animated ? stickerPreviewUrlFromMediaUrl(widget.url) : widget.url);
    if (preview.isNotEmpty) {
      return Image.network(
        preview,
        fit: widget.fit,
        gaplessPlayback: true,
        filterQuality: FilterQuality.low,
        errorBuilder: (_, __, ___) => ColoredBox(
          color: Palette.secondary.withOpacity(.28),
        ),
      );
    }
    return ColoredBox(
      color: Palette.secondary.withOpacity(.28),
    );
  }

  Widget _buildStaticSticker() {
    final path = (_cachedPath ?? '').trim();
    if (path.isNotEmpty && File(path).existsSync()) {
      return Image.file(
        File(path),
        fit: widget.fit,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => const Center(
          child: Icon(Icons.broken_image_outlined, color: Palette.accentText),
        ),
      );
    }
    if (_failed) {
      // Keep the existing public-image fallback for raster assets. A bad or
      // temporarily inaccessible URL must not break static stickers which
      // previously rendered correctly in the picker.
      return Image.network(
        widget.url,
        fit: widget.fit,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => const Center(
          child: Icon(Icons.broken_image_outlined, color: Palette.accentText),
        ),
      );
    }
    return _placeholder();
  }

  Widget _buildAnimatedSticker() {
    if (_failed) {
      return const Center(
        child: Icon(Icons.broken_image_outlined, color: Palette.accentText),
      );
    }
    final controller = _controller;
    if (!_ready || controller == null || !controller.value.isInitialized) {
      return _placeholder();
    }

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

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _StickerVideoPlaybackPool.cancel(this);
    unawaited(_disposeController());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Widget media;
    if (widget.url.trim().isEmpty) {
      media = _placeholder();
    } else {
      media = widget.animated
          ? _buildAnimatedSticker()
          : _buildStaticSticker();
    }
    return VisibilityDetector(
      key: _visibilityKey,
      onVisibilityChanged: _handleVisibilityChanged,
      child: media,
    );
  }
}

/// Serial preparation coordinator. Visible WebM stickers are initialized one
/// by one, prioritized by visibility fraction, then started in one batch.
/// Controllers are paused, not destroyed, when their cells leave the viewport.
class _StickerVideoPlaybackPool {
  static Object? _preparing;
  static final List<_StickerVideoPlaybackWaiter> _waiting = <_StickerVideoPlaybackWaiter>[];
  static final Set<Object> _visible = <Object>{};
  static final Set<Object> _awaitingPreparation = <Object>{};
  static final Map<Object, Future<void> Function()> _prepared = <Object, Future<void> Function()>{};
  static bool _startScheduled = false;

  static Future<bool> acquire(Object owner, double priority) {
    if (identical(_preparing, owner)) return Future<bool>.value(true);
    if (_preparing == null) { _preparing = owner; return Future<bool>.value(true); }
    final index = _waiting.indexWhere((item) => identical(item.owner, owner));
    if (index >= 0) {
      _waiting[index].priority = priority;
      _waiting.sort((a, b) => b.priority.compareTo(a.priority));
      return _waiting[index].completer.future;
    }
    final completer = Completer<bool>();
    _waiting.add(_StickerVideoPlaybackWaiter(owner, completer, priority));
    _waiting.sort((a, b) => b.priority.compareTo(a.priority));
    return completer.future;
  }

  static void updateVisibility(Object owner, bool visible, double priority) {
    if (visible) {
      _visible.add(owner);
      if (!_prepared.containsKey(owner)) _awaitingPreparation.add(owner);
      final index = _waiting.indexWhere((item) => identical(item.owner, owner));
      if (index >= 0) { _waiting[index].priority = priority; _waiting.sort((a, b) => b.priority.compareTo(a.priority)); }
      if (_prepared.containsKey(owner)) requestSynchronizedStart(owner);
    } else {
      _visible.remove(owner);
      _awaitingPreparation.remove(owner);
    }
  }

  static void markPrepared(Object owner, Future<void> Function() start) {
    _prepared[owner] = start;
    _awaitingPreparation.remove(owner);
    _scheduleBatchStart();
  }

  static void markUnavailable(Object owner) {
    _awaitingPreparation.remove(owner);
    _scheduleBatchStart();
  }

  static void requestSynchronizedStart(Object owner) {
    if (_prepared.containsKey(owner) && _visible.contains(owner)) _scheduleBatchStart();
  }

  static void finishPreparation(Object owner) {
    _awaitingPreparation.remove(owner);
    if (identical(_preparing, owner)) _preparing = null;
    _grantNext();
    _scheduleBatchStart();
  }

  static void _grantNext() {
    if (_preparing != null) return;
    while (_waiting.isNotEmpty) {
      final waiter = _waiting.removeAt(0);
      if (waiter.completer.isCompleted) continue;
      if (!_visible.contains(waiter.owner)) { waiter.completer.complete(false); continue; }
      _preparing = waiter.owner;
      waiter.completer.complete(true);
      return;
    }
  }

  static void _scheduleBatchStart() {
    if (_startScheduled || _preparing != null || _waiting.isNotEmpty || _awaitingPreparation.isNotEmpty) return;
    _startScheduled = true;
    Future<void>.delayed(const Duration(milliseconds: 90), () async {
      _startScheduled = false;
      if (_preparing != null || _waiting.isNotEmpty || _awaitingPreparation.isNotEmpty) return;
      final batch = _visible.where(_prepared.containsKey).map((owner) => _prepared[owner]!).toList(growable: false);
      await Future.wait(batch.map((start) async { try { await start(); } catch (_) {} }));
    });
  }

  static void cancel(Object owner) {
    _visible.remove(owner);
    _awaitingPreparation.remove(owner);
    _prepared.remove(owner);
    final index = _waiting.indexWhere((item) => identical(item.owner, owner));
    if (index >= 0) { final waiter = _waiting.removeAt(index); if (!waiter.completer.isCompleted) waiter.completer.complete(false); }
    if (identical(_preparing, owner)) _preparing = null;
    _grantNext();
  }
}

class _StickerVideoPlaybackWaiter {
  _StickerVideoPlaybackWaiter(this.owner, this.completer, this.priority);
  final Object owner;
  final Completer<bool> completer;
  double priority;
}

/// Bounds sticker transfers and gives the most visible cells priority.
class _StickerMediaDownloadQueue {
  static const int _maxConcurrent = 3;
  static int _active = 0;
  static final List<_StickerDownloadWaiter> _waiting = <_StickerDownloadWaiter>[];

  static Future<void> acquire(Object owner, double priority) {
    if (_active < _maxConcurrent) { _active++; return Future<void>.value(); }
    final existing = _waiting.indexWhere((item) => identical(item.owner, owner));
    if (existing >= 0) return _waiting[existing].completer.future;
    final completer = Completer<void>();
    _waiting.add(_StickerDownloadWaiter(owner, completer, priority));
    _waiting.sort((a, b) => b.priority.compareTo(a.priority));
    return completer.future;
  }

  static void release(Object owner) {
    if (_active > 0) _active--;
    while (_active < _maxConcurrent && _waiting.isNotEmpty) {
      final next = _waiting.removeAt(0);
      if (next.completer.isCompleted) continue;
      _active++;
      next.completer.complete();
    }
  }
}

class _StickerDownloadWaiter {
  _StickerDownloadWaiter(this.owner, this.completer, this.priority);
  final Object owner;
  final Completer<void> completer;
  final double priority;
}
