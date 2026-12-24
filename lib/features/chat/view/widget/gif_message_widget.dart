import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/view/widget/gif_media_preview.dart';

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
    this.autoDownload = false,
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
  final bool autoDownload;

  @override
  Widget build(BuildContext context) {
    final sourceRatio = gifWidth > 0 && gifHeight > 0
        ? gifWidth / gifHeight
        : 1.18;
    final ratio =
        sourceRatio.isFinite && sourceRatio > 0 ? sourceRatio : 1.18;

    return LayoutBuilder(
      builder: (context, constraints) {
        final screen = MediaQuery.sizeOf(context);
        final availableWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : screen.width * .72;
        final maxWidth =
            math.min(340.0, math.min(availableWidth, screen.width * .82))
                .toDouble();
        final maxHeight = math.min(320.0, screen.height * .44).toDouble();
        var width = maxWidth;
        var height = width / ratio;
        if (height > maxHeight) {
          height = maxHeight;
          width = height * ratio;
        }
        return GestureDetector(
          // Inline GIF taps are inert: unlike ordinary videos they never open
          // the media viewer or the generic message action menu.
          behavior: HitTestBehavior.opaque,
          onTap: () {},
          child: Material(
            color: const Color(0xFF202127),
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: width,
              height: height,
              child: GifMediaPreview(
                url: url,
                fileName: fileName,
                mime: mime,
                filePath: filePath,
                downloadUrl: downloadUrl,
                previewUrl: thumbnailUrl,
                uploadId: uploadId,
                fit: BoxFit.contain,
                enableTapToPause: false,
                autoDownload: autoDownload,
                manualDownload: !autoDownload,
              ),
            ),
          ),
        );
      },
    );
  }
}
