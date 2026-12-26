import 'package:flutter/material.dart';

/// Lightweight placeholder that reserves the sticker cell's real dimensions.
/// It intentionally does not download a preview or animate a second asset.
class StickerAlphaSkeleton extends StatelessWidget {
  const StickerAlphaSkeleton({
    super.key,
    required this.previewUrl,
    this.width = 200,
    this.height = 200,
  });

  final String previewUrl;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.055),
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }
}
