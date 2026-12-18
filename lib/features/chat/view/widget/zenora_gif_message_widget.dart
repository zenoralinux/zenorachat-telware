import 'dart:io';

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_media_preview.dart';

/// Animated GIF message renderer. Tenor imports are MP4-backed and loop
/// silently; legacy image/gif assets continue to use Flutter's image decoder.
class ZenoraGifMessageWidget extends StatelessWidget {
  const ZenoraGifMessageWidget({
    super.key,
    this.filePath,
    this.url,
    this.fileName,
  });

  final String? filePath;
  final String? url;
  final String? fileName;

  @override
  Widget build(BuildContext context) {
    final path = (filePath ?? '').trim();
    final source = (url ?? '').trim();
    final name = (fileName ?? '').trim().toLowerCase();
    final isVideo = name.endsWith('.mp4') || name.endsWith('.webm') ||
        source.toLowerCase().contains('.mp4') ||
        source.toLowerCase().contains('.webm');
    final hasLocal = path.isNotEmpty && File(path).existsSync();
    final width = (MediaQuery.sizeOf(context).width * .62)
        .clamp(170.0, 280.0).toDouble();

    if (isVideo && source.isNotEmpty) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280, maxHeight: 300),
        child: SizedBox(
          width: width,
          child: AspectRatio(
            aspectRatio: 1,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(13),
              child: StickerMediaPreview(
                url: source,
                animated: true,
                fit: BoxFit.cover,
              ),
            ),
          ),
        ),
      );
    }

    if (hasLocal) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: Image.file(File(path), width: width, fit: BoxFit.cover),
      );
    }

    if (source.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: Image.network(
          source,
          width: width,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => const SizedBox(
            width: 200, height: 150,
            child: Center(child: Icon(Icons.broken_image_outlined)),
          ),
        ),
      );
    }

    return const SizedBox(
      width: 200, height: 150,
      child: Center(child: Icon(Icons.gif_box_outlined)),
    );
  }
}
