import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:video_player/video_player.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:telware_cross_platform/features/chat/utils/sticker_media_utils.dart';

/// Small lazy local-first renderer shared by the composer and sticker-pack sheet.
/// A visible preview is persisted once and subsequently rendered from disk.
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
  String? _filePath;
  bool _ready = false;
  bool _loading = true;
  bool _failed = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_loadLocalFirst());
  }

  @override
  void didUpdateWidget(covariant StickerMediaPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.animated != widget.animated) {
      unawaited(_loadLocalFirst());
    }
  }

  String _fileNameFromUrl() {
    final uri = Uri.tryParse(widget.url);
    final name = uri?.pathSegments.isNotEmpty == true
        ? uri!.pathSegments.last
        : 'sticker';
    return name.isEmpty ? 'sticker' : name;
  }

  Future<void> _loadLocalFirst() async {
    final generation = ++_generation;
    await _disposeController();
    if (!mounted || generation != _generation) return;
    setState(() {
      _filePath = null;
      _ready = false;
      _loading = true;
      _failed = false;
    });

    try {
      // downloadAndSaveStickerFile checks the durable app-support cache before
      // issuing a network request. This also handles first-time pack previews.
      final path = await downloadAndSaveStickerFile(
        widget.url,
        _fileNameFromUrl(),
      );
      if (!mounted || generation != _generation) return;
      if (path == null || !await File(path).exists()) {
        setState(() {
          _loading = false;
          _failed = true;
        });
        return;
      }

      final extension = stickerExtensionFromPath(path);
      if (extension == 'webm') {
        final next = VideoPlayerController.file(File(path));
        _controller = next;
        await next.initialize();
        if (!mounted || generation != _generation ||
            !identical(_controller, next)) {
          await next.dispose();
          return;
        }
        await next.setLooping(true);
        await next.setVolume(0);
        await next.play();
        if (!mounted || generation != _generation ||
            !identical(_controller, next)) {
          await next.dispose();
          return;
        }
        setState(() {
          _filePath = path;
          _ready = true;
          _loading = false;
        });
        return;
      }

      setState(() {
        _filePath = path;
        _ready = true;
        _loading = false;
      });
    } catch (error) {
      debugPrint('Sticker preview local cache load failed: $error');
      if (mounted && generation == _generation) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
      await _disposeController();
    }
  }

  Future<void> _disposeController() async {
    final current = _controller;
    _controller = null;
    if (current != null) {
      try {
        await current.dispose();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    _generation++;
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
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 1.8),
        ),
      );
    }

    final path = _filePath;
    if (path == null || !_ready) {
      return const Center(
        child: Icon(Icons.broken_image_outlined, color: Palette.accentText),
      );
    }

    final extension = stickerExtensionFromPath(path);
    if (extension == 'webm') {
      final controller = _controller;
      if (controller == null || !controller.value.isInitialized) {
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
    if (extension == 'tgs') {
      return Lottie.file(
        File(path),
        fit: widget.fit,
        decoder: LottieComposition.decodeGZip,
      );
    }
    if (extension == 'json') {
      return Lottie.file(File(path), fit: widget.fit);
    }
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
}
