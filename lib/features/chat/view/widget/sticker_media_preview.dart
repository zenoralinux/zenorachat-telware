import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:video_player/video_player.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';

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
  });

  final String url;
  final bool animated;
  final BoxFit fit;
  final String? placeholderUrl;

  /// Use the exact sticker token passed to StickerMessageWidget (for example
  /// "pack-name/sticker.webp") so every surface resolves to the same cache key.
  final String cacheIdentity;

  @override
  State<StickerMediaPreview> createState() => _StickerMediaPreviewState();
}

class _StickerMediaPreviewState extends State<StickerMediaPreview>
    with WidgetsBindingObserver {
  static const double _minimumVisibleFraction = .08;

  VideoPlayerController? _controller;
  ScrollPosition? _scrollPosition;
  Future<String?>? _cacheFuture;
  String? _cachedPath;
  bool _visible = false;
  bool _ready = false;
  bool _failed = false;
  bool _loading = false;
  bool _initializing = false;
  bool _visibilityCheckScheduled = false;
  bool _hasDecoderSlot = false;
  int _requestGeneration = 0;

  bool get _appIsActive =>
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  bool get _canRender => _visible && _appIsActive;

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
  void didUpdateWidget(covariant StickerMediaPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.animated != widget.animated ||
        oldWidget.cacheIdentity != widget.cacheIdentity) {
      _resetMedia();
      _scheduleVisibilityCheck();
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
    final scrollable = Scrollable.maybeOf(context);
    final object = context.findRenderObject();

    if (scrollable != null && object is RenderBox && object.hasSize) {
      try {
        final viewport = RenderAbstractViewport.of(object);
        if (viewport is RenderBox && viewport.hasSize) {
          final topLeft = object.localToGlobal(
            Offset.zero,
            ancestor: viewport,
          );
          final itemRect = topLeft & object.size;
          final visibleRect = itemRect.intersect(Offset.zero & viewport.size);
          final itemArea = itemRect.width * itemRect.height;
          final visibleArea = visibleRect.isEmpty
              ? 0.0
              : visibleRect.width * visibleRect.height;
          visible = itemArea <= 0 ||
              visibleArea / itemArea >= _minimumVisibleFraction;
        }
      } catch (_) {
        // If a non-standard scrollable cannot expose its viewport, keep the
        // sticker usable rather than permanently suppressing its preview.
        visible = true;
      }
    }

    if (visible != _visible) {
      setState(() => _visible = visible);
    }
    _syncMedia();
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
    if (!_canRender || widget.url.trim().isEmpty || _failed) {
      _StickerVideoPlaybackPool.cancel(this);
      if (!_visible || !_appIsActive || !widget.animated) {
        unawaited(_disposeController());
      }
      return;
    }

    final localPath = (_cachedPath ?? '').trim();
    if (localPath.isNotEmpty && File(localPath).existsSync()) {
      if (widget.animated) {
        if (_controller == null && !_initializing) {
          unawaited(_initializeVideo(localPath));
        } else if (_ready &&
            _controller != null &&
            !_controller!.value.isPlaying) {
          unawaited(_controller!.play());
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
    try {
      final path = await _ensureCached();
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
      debugPrint('Sticker preview cache load failed: $error');
      if (mounted && generation == _requestGeneration && _canRender) {
        setState(() => _failed = true);
      }
    } finally {
      _loading = false;
      if (mounted && generation != _requestGeneration) {
        _scheduleVisibilityCheck();
      }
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
      final granted = await _StickerVideoPlaybackPool.acquire(this);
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
      await next.play();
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
    } catch (error) {
      debugPrint('Animated sticker preview initialization failed: $error');
      if (mounted && generation == _requestGeneration && _canRender) {
        setState(() => _failed = true);
      }
      await next?.dispose();
      if (identical(_controller, next)) _controller = null;
    } finally {
      _initializing = false;
      if (_controller == null) _releaseDecoderSlot();
      if (mounted && ((generation != _requestGeneration) ||
          (_canRender && widget.animated && _controller == null && !_failed))) {
        _scheduleVisibilityCheck();
      }
    }
  }

  void _releaseDecoderSlot() {
    if (!_hasDecoderSlot) return;
    _hasDecoderSlot = false;
    _StickerVideoPlaybackPool.release(this);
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
      _scheduleVisibilityCheck();
      _syncMedia();
    } else {
      _StickerVideoPlaybackPool.cancel(this);
      unawaited(_disposeController());
      if (mounted) setState(() {});
    }
  }

  Widget _placeholder() {
    final preview = (widget.placeholderUrl ?? '').trim();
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
    if (!_visible ||
        !_appIsActive ||
        !_ready ||
        controller == null ||
        !controller.value.isInitialized) {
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
    _scrollPosition?.removeListener(_scheduleVisibilityCheck);
    _scrollPosition = null;
    _StickerVideoPlaybackPool.cancel(this);
    unawaited(_disposeController());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.url.trim().isEmpty) return _placeholder();
    if (!_visible || !_appIsActive) return _placeholder();
    return widget.animated
        ? _buildAnimatedSticker()
        : _buildStaticSticker();
  }
}

/// One bounded decoder queue shared by every sticker preview in the app.
/// Network transfers are intentionally not tied to this pool: an off-screen
/// widget releases its decoder but the completed file remains in disk cache.
class _StickerVideoPlaybackPool {
  static const int _maxActive = 3;
  static final Set<Object> _active = <Object>{};
  static final List<_StickerVideoPlaybackWaiter> _waiting =
      <_StickerVideoPlaybackWaiter>[];

  static Future<bool> acquire(Object owner) {
    if (_active.contains(owner)) return Future<bool>.value(true);
    if (_active.length < _maxActive) {
      _active.add(owner);
      return Future<bool>.value(true);
    }
    final completer = Completer<bool>();
    _waiting.add(_StickerVideoPlaybackWaiter(owner, completer));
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

class _StickerVideoPlaybackWaiter {
  const _StickerVideoPlaybackWaiter(this.owner, this.completer);

  final Object owner;
  final Completer<bool> completer;
}
