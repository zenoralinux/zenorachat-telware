import 'dart:io';

import 'package:flutter/material.dart';

/// Alpha-masked shimmer for a locally generated sticker frame.
///
/// There is deliberately no network fallback and no generic silhouette. Until
/// a real local frame exists, this widget keeps its transparent layout space.
class StickerAlphaSkeleton extends StatefulWidget {
  const StickerAlphaSkeleton({
    super.key,
    required this.previewPath,
    this.width = 200,
    this.height = 200,
  });

  final String? previewPath;
  final double width;
  final double height;

  @override
  State<StickerAlphaSkeleton> createState() => _StickerAlphaSkeletonState();
}

class _StickerAlphaSkeletonState extends State<StickerAlphaSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation;
  bool _hasLocalPreview = false;

  bool _previewExists(String? rawPath) {
    final path = rawPath?.trim() ?? '';
    return path.isNotEmpty && File(path).existsSync();
  }

  @override
  void initState() {
    super.initState();
    _hasLocalPreview = _previewExists(widget.previewPath);
    _animation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1250),
    );
    if (_hasLocalPreview) _animation.repeat();
  }

  @override
  void didUpdateWidget(covariant StickerAlphaSkeleton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextHasPreview = _previewExists(widget.previewPath);
    if (nextHasPreview == _hasLocalPreview) return;

    _hasLocalPreview = nextHasPreview;
    if (_hasLocalPreview) {
      _animation.repeat();
    } else {
      _animation.stop();
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  LinearGradient _gradient() {
    final start = -1.6 + (_animation.value * 3.2);
    return LinearGradient(
      begin: Alignment(start, -0.35),
      end: Alignment(start + 1.4, 0.35),
      colors: <Color>[
        Colors.white.withOpacity(0.10),
        Colors.white.withOpacity(0.48),
        Colors.white.withOpacity(0.16),
      ],
      stops: const <double>[0, 0.48, 1],
    );
  }

  @override
  Widget build(BuildContext context) {
    final path = widget.previewPath?.trim() ?? '';
    if (!_hasLocalPreview || path.isEmpty) {
      return SizedBox(width: widget.width, height: widget.height);
    }

    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: Image.file(
        File(path),
        width: widget.width,
        height: widget.height,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.low,
        gaplessPlayback: true,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (frame == null && !wasSynchronouslyLoaded) {
            return SizedBox(width: widget.width, height: widget.height);
          }
          return AnimatedBuilder(
            animation: _animation,
            child: child,
            builder: (context, image) => ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (bounds) => _gradient().createShader(bounds),
              child: image,
            ),
          );
        },
        errorBuilder: (_, __, ___) =>
            SizedBox(width: widget.width, height: widget.height),
      ),
    );
  }
}
