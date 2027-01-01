import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:telware_cross_platform/core/services/zenora_animated_media_playback_pool.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_cached_media_preview.dart';

/// Visibility-gated, disk-cached sticker preview.
///
/// Animated stickers do not create a native decoder until they are actually
/// visible. All sticker and GIF players share the same process-wide decoder
/// budget. Loading keeps the tile's geometry but intentionally paints no
/// per-cell skeleton.
class StickerMediaPreview extends StatefulWidget {
  const StickerMediaPreview({
    super.key,
    required this.url,
    this.animated = false,
    this.fit = BoxFit.contain,
    this.placeholderUrl,
  });

  final String url;
  final bool animated;
  final BoxFit fit;
  final String? placeholderUrl;

  @override
  State<StickerMediaPreview> createState() => _StickerMediaPreviewState();
}

class _StickerMediaPreviewState extends State<StickerMediaPreview> {
  VideoPlayerController? _controller;
  Timer? _visibilityTimer;
  double _visibleFraction = 0;
  bool _visible = false;
  bool _ready = false;
  bool _failed = false;
  bool _initializing = false;
  bool _restartAfterInitialization = false;
  bool _hasDecoderSlot = false;

  void _handleVisibilityChanged(VisibilityInfo info) {
    _visibleFraction = info.visibleFraction;
    if (_visibleFraction >= 0.45) {
      if (_visible || _visibilityTimer != null) return;
      _visibilityTimer = Timer(const Duration(milliseconds: 140), () {
        _visibilityTimer = null;
        if (!mounted || _visibleFraction < 0.45 || _visible) return;
        setState(() => _visible = true);
        if (widget.animated) {
          if (_initializing) {
            _restartAfterInitialization = true;
          } else {
            unawaited(_initialize());
          }
        }
      });
      return;
    }

    _visibilityTimer?.cancel();
    _visibilityTimer = null;
    if (!_visible) {
      ZenoraAnimatedMediaPlaybackPool.cancel(this);
      return;
    }
    setState(() => _visible = false);
    unawaited(_disposeController());
  }

  @override
  void didUpdateWidget(covariant StickerMediaPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.animated != widget.animated ||
        oldWidget.placeholderUrl != widget.placeholderUrl) {
      _failed = false;
      _ready = false;
      if (_initializing) _restartAfterInitialization = true;
      unawaited(_disposeController());
      if (_visible && widget.animated && !_initializing) unawaited(_initialize());
    }
  }

  Future<void> _initialize() async {
    if (_initializing || !mounted || !_visible || !widget.animated ||
        widget.url.trim().isEmpty) {
      return;
    }
    _initializing = true;
    VideoPlayerController? next;
    try {
      final acquired = await ZenoraAnimatedMediaPlaybackPool.acquire(this);
      if (!acquired) return;
      _hasDecoderSlot = true;
      if (!mounted || !_visible) {
        _releaseDecoderSlot();
        return;
      }

      final uri = Uri.tryParse(widget.url);
      if (uri == null || !uri.hasScheme) {
        throw const FormatException('Invalid animated sticker URL');
      }
      next = VideoPlayerController.networkUrl(uri);
      _controller = next;
      await next.initialize();
      if (!mounted || !_visible || !identical(_controller, next)) {
        await next.dispose();
        if (identical(_controller, next)) _controller = null;
        return;
      }

      await next.setLooping(true);
      await next.setVolume(0);
      if (!mounted || !_visible || !identical(_controller, next)) {
        await next.dispose();
        if (identical(_controller, next)) _controller = null;
        return;
      }
      await next.play();
      if (mounted && _visible && identical(_controller, next)) {
        setState(() {
          _ready = true;
          _failed = false;
        });
      }
    } catch (error) {
      debugPrint('Animated sticker preview failed: $error');
      if (mounted && _visible) setState(() => _failed = true);
      await next?.dispose();
      if (identical(_controller, next)) _controller = null;
    } finally {
      _initializing = false;
      if (_controller == null) _releaseDecoderSlot();
      if (_restartAfterInitialization) {
        _restartAfterInitialization = false;
        if (mounted && _visible && widget.animated) unawaited(_initialize());
      }
    }
  }

  void _releaseDecoderSlot() {
    if (!_hasDecoderSlot) return;
    _hasDecoderSlot = false;
    ZenoraAnimatedMediaPlaybackPool.release(this);
  }

  Future<void> _disposeController() async {
    ZenoraAnimatedMediaPlaybackPool.cancel(this);
    final current = _controller;
    _controller = null;
    _ready = false;
    _releaseDecoderSlot();
    if (current != null) await current.dispose();
  }

  Widget _emptyTile() => const SizedBox.expand();

  Widget _staticPoster(String source, String key) {
    if (source.trim().isEmpty) return _emptyTile();
    return ZenoraCachedMediaPreview(
      url: source,
      cacheKey: key,
      width: double.infinity,
      height: double.infinity,
      fit: widget.fit,
      cacheWidth: 192,
      placeholder: _emptyTile(),
      errorPlaceholder: _emptyTile(),
    );
  }

  Widget _visibleContent() {
    if (!_visible || widget.url.trim().isEmpty) return _emptyTile();

    if (!widget.animated) {
      return _staticPoster(widget.url, 'sticker-preview:${widget.url}');
    }

    final controller = _controller;
    if (!_failed && _ready && controller != null &&
        controller.value.isInitialized) {
      final size = controller.value.size;
      return FittedBox(
        fit: widget.fit,
        child: SizedBox(
          width: size.width > 0 ? size.width : 1,
          height: size.height > 0 ? size.height : 1,
          child: VideoPlayer(controller),
        ),
      );
    }

    return _staticPoster(
      widget.placeholderUrl ?? '',
      'sticker-poster:${widget.url}',
    );
  }

  @override
  void dispose() {
    _visibilityTimer?.cancel();
    _visibilityTimer = null;
    unawaited(_disposeController());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return VisibilityDetector(
      key: Key('sticker-preview-${identityHashCode(this)}'),
      onVisibilityChanged: _handleVisibilityChanged,
      child: _visibleContent(),
    );
  }
}
