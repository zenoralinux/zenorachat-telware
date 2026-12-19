import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/view/widget/gif_media_preview.dart';
import 'package:telware_cross_platform/features/chat/utils/gif_message_layout.dart';

/// Displays animated GIFs inline, with the original media ratio.
class GifMessageWidget extends StatelessWidget {
  const GifMessageWidget({
    super.key,
    required this.url,
    required this.fileName,
    required this.mime,
    this.filePath,
    this.downloadUrl,
    this.thumbnailUrl,
    this.uploadId = 0,
    this.gifWidth = 0,
    this.gifHeight = 0,
    this.onTap,
  });

  final String url;
  final String fileName;
  final String mime;
  final String? filePath;
  final String? downloadUrl;
  final String? thumbnailUrl;
  final int uploadId;
  final int gifWidth;
  final int gifHeight;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final screen = MediaQuery.sizeOf(context);
        final size = GifMessageLayout.calculate(
          availableWidth: constraints.maxWidth,
          screenWidth: screen.width,
          screenHeight: screen.height,
          sourceWidth: gifWidth,
          sourceHeight: gifHeight,
        );
        return ClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: GifMediaPreview(
              url: url,
              fileName: fileName,
              mime: mime,
              filePath: filePath,
              downloadUrl: downloadUrl,
              previewUrl: thumbnailUrl,
              uploadId: uploadId,
              fit: BoxFit.contain,
              autoDownload: true,
              onTap: onTap,
            ),
          ),
        );
      },
    );
  }
}
