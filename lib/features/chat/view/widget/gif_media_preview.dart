import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

/// Lightweight GIF tile/message preview. Animated image GIFs use Flutter's
/// image codec; Tenor imports stored as MP4 use the native video player.
class GifMediaPreview extends StatefulWidget {
  const GifMediaPreview({
    super.key,
    required this.url,
    required this.mime,
    this.fileName = '',
    this.filePath,
    this.fit = BoxFit.cover,
  });

  final String url;
  final String mime;
  final String fileName;
  final String? filePath;
  final BoxFit fit;

  @override
  State<GifMediaPreview> createState() => _GifMediaPreviewState();
}

class _GifMediaPreviewState extends State<GifMediaPreview> {
  VideoPlayerController? _controller;
  bool _ready = false;
  bool _failed = false;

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

  @override
  void initState() {
    super.initState();
    if (_isVideo) unawaited(_initialize());
  }

  @override
  void didUpdateWidget(covariant GifMediaPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.mime != widget.mime ||
        oldWidget.fileName != widget.fileName ||
        oldWidget.filePath != widget.filePath) {
      unawaited(_disposeController());
      _ready = false;
      _failed = false;
      if (_isVideo) unawaited(_initialize());
    }
  }

  Future<void> _initialize() async {
    VideoPlayerController? next;
    try {
      final localPath = widget.filePath?.trim() ?? '';
      if (localPath.isNotEmpty && await File(localPath).exists()) {
        next = VideoPlayerController.file(File(localPath));
      } else {
        final uri = Uri.tryParse(widget.url);
        if (uri == null || !uri.hasScheme) {
          throw const FormatException('Invalid GIF media URL');
        }
        next = VideoPlayerController.networkUrl(uri);
      }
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
      debugPrint('GIF preview initialization failed: $error');
      if (mounted) setState(() => _failed = true);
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
    if (_failed || (widget.url.isEmpty && (widget.filePath ?? '').isEmpty)) {
      return const Center(
        child: Icon(Icons.broken_image_outlined, color: Palette.accentText),
      );
    }
    if (_isVideo) {
      final controller = _controller;
      if (!_ready || controller == null || !controller.value.isInitialized) {
        return const Center(
          child: SizedBox(
            width: 20,
            height: 20,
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

    final localPath = widget.filePath?.trim() ?? '';
    if (localPath.isNotEmpty && File(localPath).existsSync()) {
      return Image.file(
        File(localPath),
        fit: widget.fit,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => const Center(
          child: Icon(Icons.broken_image_outlined, color: Palette.accentText),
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
            width: 20,
            height: 20,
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
