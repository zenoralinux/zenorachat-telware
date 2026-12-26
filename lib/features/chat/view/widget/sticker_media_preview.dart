import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_local_media_renderer.dart';

/// Prefer the immutable server-side poster for pack tiles. The original source
/// is downloaded only as a backwards-compatible fallback when no poster exists.
class StickerMediaPreview extends StatefulWidget {
  const StickerMediaPreview({
    super.key,
    required this.url,
    required this.stickerName,
    this.previewUrl = '',
    this.width = 80,
    this.height = 80,
    this.fit = BoxFit.contain,
  });

  final String url;
  final String stickerName;
  final String previewUrl;
  final double width;
  final double height;
  final BoxFit fit;

  @override
  State<StickerMediaPreview> createState() => _StickerMediaPreviewState();
}

class _StickerMediaPreviewState extends State<StickerMediaPreview> {
  String? _filePath;
  bool _failed = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    if (widget.previewUrl.isEmpty) unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant StickerMediaPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.stickerName != widget.stickerName ||
        oldWidget.previewUrl != widget.previewUrl) {
      if (widget.previewUrl.isNotEmpty) {
        setState(() {
          _filePath = null;
          _failed = false;
        });
      } else {
        unawaited(_load());
      }
    }
  }

  Future<void> _load() async {
    if (widget.previewUrl.isNotEmpty) return;
    final generation = ++_generation;
    setState(() {
      _filePath = null;
      _failed = false;
    });

    try {
      final path = await downloadAndSaveStickerFile(
        widget.url,
        widget.stickerName,
      );
      if (!mounted || generation != _generation) return;
      if (path == null || !await File(path).exists()) {
        setState(() => _failed = true);
        return;
      }
      setState(() => _filePath = path);
    } catch (error) {
      debugPrint('Sticker pack local download failed: $error');
      if (mounted && generation == _generation) {
        setState(() => _failed = true);
      }
    }
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final path = _filePath;
    if (widget.previewUrl.isNotEmpty) {
      return Image.network(
        widget.previewUrl,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, error, stackTrace) => const Center(
          child: Icon(Icons.broken_image_outlined),
        ),
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          return SizedBox(width: widget.width, height: widget.height);
        },
      );
    }
    if (_failed) {
      return SizedBox(
        width: widget.width,
        height: widget.height,
        child: const Center(child: Icon(Icons.broken_image_outlined)),
      );
    }
    if (path == null) {
      // No fabricated fixed silhouette while the original is not on-device.
      return SizedBox(width: widget.width, height: widget.height);
    }
    return StickerLocalMediaRenderer(
      filePath: path,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
    );
  }
}
