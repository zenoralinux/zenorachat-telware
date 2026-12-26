import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_alpha_skeleton.dart';

/// Sticker preview that resolves once to the durable shared cache. Grid cells
/// can be recycled freely without starting another transfer for the same item.
class StickerMediaPreview extends StatefulWidget {
  const StickerMediaPreview({
    super.key,
    required this.url,
    this.animated = false,
    this.fit = BoxFit.contain,
    this.placeholderUrl,
    this.fileName = '',
    this.cacheIdentity,
    this.aspectRatio = 1,
  });

  final String url;
  final bool animated;
  final BoxFit fit;
  final String? placeholderUrl;
  final String fileName;
  final String? cacheIdentity;
  final double aspectRatio;

  @override
  State<StickerMediaPreview> createState() => _StickerMediaPreviewState();
}

class _StickerMediaPreviewState extends State<StickerMediaPreview> {
  static const int _maxActiveVideoDecoders = 2;
  static int _activeVideoDecoders = 0;
  static final List<Completer<void>> _videoWaiters = <Completer<void>>[];

  String? _localPath;
  VideoPlayerController? _controller;
  bool _loading = true;
  bool _ready = false;
  bool _failed = false;
  bool _hasDecoderSlot = false;

  static Future<void> _acquireDecoder() async {
    if (_activeVideoDecoders < _maxActiveVideoDecoders) {
      _activeVideoDecoders++;
      return;
    }
    final waiter = Completer<void>();
    _videoWaiters.add(waiter);
    await waiter.future;
  }

  static void _releaseDecoder() {
    if (_videoWaiters.isNotEmpty) {
      final waiter = _videoWaiters.removeAt(0);
      if (!waiter.isCompleted) {
        waiter.complete();
        return;
      }
    }
    _activeVideoDecoders = (_activeVideoDecoders - 1).clamp(0, _maxActiveVideoDecoders).toInt();
  }

  String get _resolvedFileName {
    final provided = widget.fileName.trim();
    if (provided.isNotEmpty) return provided;
    final uri = Uri.tryParse(widget.url);
    return uri?.pathSegments.isNotEmpty == true
        ? uri!.pathSegments.last
        : 'sticker';
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant StickerMediaPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.fileName != widget.fileName ||
        oldWidget.cacheIdentity != widget.cacheIdentity ||
        oldWidget.animated != widget.animated) {
      unawaited(_resetAndLoad());
    }
  }

  Future<void> _resetAndLoad() async {
    await _disposeController();
    if (!mounted) return;
    setState(() {
      _localPath = null;
      _loading = true;
      _ready = false;
      _failed = false;
    });
    await _load();
  }

  Future<void> _load() async {
    if (widget.url.trim().isEmpty) {
      if (mounted) setState(() { _loading = false; _failed = true; });
      return;
    }
    try {
      final path = await downloadAndSaveStickerFile(
        widget.url,
        _resolvedFileName,
        cacheIdentity: widget.cacheIdentity ?? _resolvedFileName,
      );
      if (!mounted) return;
      if (path == null || !await File(path).exists()) {
        setState(() { _loading = false; _failed = true; });
        return;
      }
      setState(() {
        _localPath = path;
        _loading = false;
        _failed = false;
      });
      if (widget.animated) await _initializeVideo(path);
    } catch (error) {
      debugPrint('Sticker preview load failed: $error');
      if (mounted) setState(() { _loading = false; _failed = true; });
    }
  }

  Future<void> _initializeVideo(String path) async {
    VideoPlayerController? next;
    try {
      await _acquireDecoder();
      _hasDecoderSlot = true;
      if (!mounted) {
        _releaseDecoderSlot();
        return;
      }
      next = VideoPlayerController.file(File(path));
      _controller = next;
      await next.initialize();
      if (!mounted || !identical(_controller, next)) {
        await next.dispose();
        _releaseDecoderSlot();
        return;
      }
      await next.setLooping(true);
      await next.setVolume(0);
      await next.play();
      if (mounted && identical(_controller, next)) {
        setState(() => _ready = true);
      }
    } catch (error) {
      debugPrint('Sticker WebM preview initialization failed: $error');
      await next?.dispose();
      if (identical(_controller, next)) _controller = null;
      _releaseDecoderSlot();
      if (mounted) setState(() => _failed = true);
    }
  }

  void _releaseDecoderSlot() {
    if (!_hasDecoderSlot) return;
    _hasDecoderSlot = false;
    _releaseDecoder();
  }

  Future<void> _disposeController() async {
    final current = _controller;
    _controller = null;
    _ready = false;
    _releaseDecoderSlot();
    if (current != null) await current.dispose();
  }

  @override
  void dispose() {
    unawaited(_disposeController());
    super.dispose();
  }

  Widget _placeholder() {
    final ratio = widget.aspectRatio.isFinite && widget.aspectRatio > 0
        ? widget.aspectRatio
        : 1.0;
    return AspectRatio(
      aspectRatio: ratio,
      child: const StickerAlphaSkeleton(previewUrl: ''),
    );
  }

  @override
  Widget build(BuildContext context) {
    final path = _localPath;
    if (_failed) {
      return const Center(
        child: Icon(Icons.broken_image_outlined, color: Palette.accentText),
      );
    }
    if (_loading || path == null) return _placeholder();
    if (widget.animated) {
      final controller = _controller;
      if (!_ready || controller == null || !controller.value.isInitialized) {
        return _placeholder();
      }
      final size = controller.value.size;
      return FittedBox(
        fit: widget.fit,
        child: SizedBox(
          width: size.width > 0 ? size.width : 128,
          height: size.height > 0 ? size.height : 128,
          child: VideoPlayer(controller),
        ),
      );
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
