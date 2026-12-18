import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/view/widget/gif_media_preview.dart';

/// Dedicated Telegram-style inline renderer for GIF media in chat bubbles.
class GifMessageWidget extends StatelessWidget {
  const GifMessageWidget({
    super.key,
    required this.url,
    required this.fileName,
    required this.mime,
    this.filePath,
  });

  final String url;
  final String fileName;
  final String mime;
  final String? filePath;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        width: 248,
        height: 216,
        child: GifMediaPreview(
          url: url,
          fileName: fileName,
          mime: mime,
          filePath: filePath,
          fit: BoxFit.contain,
        ),
      ),
    );
  }
}
