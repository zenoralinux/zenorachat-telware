import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/view/widget/gif_media_preview.dart';

/// Inline GIF layout follows the source media aspect ratio instead of forcing
/// every message into a fixed rectangle.
class GifMessageWidget extends StatelessWidget {
  const GifMessageWidget({
    super.key,
    required this.url,
    required this.fileName,
    required this.mime,
    this.filePath,
    this.gifWidth = 0,
    this.gifHeight = 0,
  });

  final String url;
  final String fileName;
  final String mime;
  final String? filePath;
  final int gifWidth;
  final int gifHeight;

  @override
  Widget build(BuildContext context) {
    final sourceRatio = gifWidth > 0 && gifHeight > 0
        ? gifWidth / gifHeight
        : 1.0;
    final ratio = sourceRatio.clamp(.45, 2.4).toDouble();

    return LayoutBuilder(
      builder: (context, constraints) {
        final screenWidth = MediaQuery.sizeOf(context).width;
        final availableWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : screenWidth * .72;
        final maxWidth = math.min(320.0, math.min(availableWidth, screenWidth * .78)).toDouble();
        final maxHeight = math.min(300.0, MediaQuery.sizeOf(context).height * .42).toDouble();
        var width = maxWidth;
        var height = width / ratio;
        if (height > maxHeight) {
          height = maxHeight;
          width = height * ratio;
        }

        return ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            width: width,
            height: height,
            child: GifMediaPreview(
              url: url,
              fileName: fileName,
              mime: mime,
              filePath: filePath,
              fit: BoxFit.contain,
              enableTapToPause: true,
            ),
          ),
        );
      },
    );
  }
}
