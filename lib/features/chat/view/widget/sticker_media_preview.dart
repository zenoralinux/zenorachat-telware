import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// An alpha-preserving, sticker-shaped loading placeholder.
///
/// The companion WebP is intentionally tiny and transparent. The srcIn
/// shader leaves transparent pixels untouched and animates only visible art.
class StickerShapeSkeleton extends StatefulWidget {
  const StickerShapeSkeleton({
    super.key,
    required this.previewUrl,
    this.fit = BoxFit.contain,
  });

  final String? previewUrl;
  final BoxFit fit;

  @override
  State<StickerShapeSkeleton> createState() => _StickerShapeSkeletonState();
}

class _StickerShapeSkeletonState extends State<StickerShapeSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  )..repeat();

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.previewUrl?.trim() ?? '';
    if (url.isEmpty) return const SizedBox.shrink();

    final base = Theme.of(context).colorScheme.onSurface;
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        final offset = (_animation.value * 2.4) - 1.2;
        return ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment(-1 + offset, -0.25),
            end: Alignment(1 + offset, 0.25),
            colors: [
              base.withOpacity(0.14),
              base.withOpacity(0.34),
              base.withOpacity(0.14),
            ],
            stops: const [0.25, 0.5, 0.75],
          ).createShader(bounds),
          child: Image.network(
            url,
            fit: widget.fit,
            filterQuality: FilterQuality.low,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          ),
        );
      },
    );
  }
}

/// Shared lazy media renderer used by the composer and sticker-pack sheet.
class StickerMediaPreview extends StatefulWidget {
  const StickerMediaPreview({
    super.key,
    required this.url,
    this.previewUrl,
    this.animated = false,
    this.fit = BoxFit.contain,
  });

  final String url;
  final String? previewUrl;
  final bool animated;
  final BoxFit fit;

  @override
  State<StickerMediaPreview> createState() => _StickerMediaPreviewState();
}

class _StickerMediaPreviewState extends State<StickerMediaPreview> {
  VideoPlayerController? _controller;
  bool _ready = false;
  bool _failed = false;

  Widget _skeleton() => StickerShapeSkeleton(
        previewUrl: widget.previewUrl,
        fit: widget.fit,
      );

  @override
  void initState() {
    super.initState();
    if (widget.animated && widget.url.isNotEmpty) {
      unawaited(_initialize());
    }
  }

  @override
  void didUpdateWidget(covariant StickerMediaPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.animated != widget.animated) {
      unawaited(_disposeController());
      _ready = false;
      _failed = false;
      if (widget.animated && widget.url.isNotEmpty) {
        unawaited(_initialize());
      }
    }
  }

  Future<void> _initialize() async {
    VideoPlayerController? next;
    try {
      final uri = Uri.tryParse(widget.url);
      if (uri == null || !uri.hasScheme) {
        throw const FormatException('Invalid sticker URL');
      }
      next = VideoPlayerController.networkUrl(uri);
      _controller = next;
      await next.initialize();
      if (!mounted || !identical(_controller, next)) {
        await next.dispose();
        return;
      }
      await next.setLooping(true);
      await next.setVolume(0);
      await next.play();
      if (mounted && identical(_controller, next)) {
        setState(() => _ready = true);
      }
    } catch (error) {
      debugPrint('Sticker preview initialization failed: $error');
      if (mounted && identical(_controller, next)) {
        setState(() => _failed = true);
      }
      await next?.dispose();
      if (identical(_controller, next)) _controller = null;
    }
  }

  Future<void> _disposeController() async {
    final current = _controller;
    _controller = null;
    if (current != null) await current.dispose();
  }

  @override
  void dispose() {
    unawaited(_disposeController());
    super.dispose();
  }

  Widget _buildVideo(VideoPlayerController controller) {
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

  @override
  Widget build(BuildContext context) {
    if (widget.url.isEmpty || _failed) {
      return _failed
          ? const Center(
              child: Icon(Icons.broken_image_outlined, color: Colors.white54),
            )
          : _skeleton();
    }

    if (widget.animated) {
      final controller = _controller;
      if (!_ready || controller == null || !controller.value.isInitialized) {
        return _skeleton();
      }
      return Stack(
        fit: StackFit.expand,
        children: [
          _skeleton(),
          AnimatedOpacity(
            opacity: 1,
            duration: const Duration(milliseconds: 180),
            child: _buildVideo(controller),
          ),
        ],
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        _skeleton(),
        Image.network(
          widget.url,
          fit: widget.fit,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            return AnimatedOpacity(
              opacity: wasSynchronouslyLoaded || frame != null ? 1 : 0,
              duration: const Duration(milliseconds: 180),
              child: child,
            );
          },
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
        ),
      ],
    );
  }
}
