import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

/// Small lazy media renderer shared by the composer and sticker-pack sheet.
class StickerMediaPreview extends StatefulWidget {
  const StickerMediaPreview({
    super.key,
    required this.url,
    this.animated = false,
    this.fit = BoxFit.contain,
  });

  final String url;
  final bool animated;
  final BoxFit fit;

  @override
  State<StickerMediaPreview> createState() => _StickerMediaPreviewState();
}

class _StickerMediaPreviewState extends State<StickerMediaPreview> {
  VideoPlayerController? _controller;
  bool _ready = false;
  bool _failed = false;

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
      if (mounted) setState(() => _ready = true);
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

  @override
  Widget build(BuildContext context) {
    if (widget.url.isEmpty || _failed) {
      return const Center(
        child: Icon(Icons.broken_image_outlined, color: Palette.accentText),
      );
    }
    if (widget.animated) {
      final controller = _controller;
      if (!_ready || controller == null || !controller.value.isInitialized) {
        return const Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 1.8),
          ),
        );
      }
      return FittedBox(
        fit: widget.fit,
        child: SizedBox(
          width: controller.value.size.width,
          height: controller.value.size.height,
          child: VideoPlayer(controller),
        ),
      );
    }
    return Image.network(
      widget.url,
      fit: widget.fit,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return const Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 1.8),
          ),
        );
      },
      errorBuilder: (_, __, ___) => const Center(
        child: Icon(Icons.broken_image_outlined, color: Palette.accentText),
      ),
    );
  }
}
