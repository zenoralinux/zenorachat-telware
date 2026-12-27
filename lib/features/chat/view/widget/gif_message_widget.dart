import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/view/widget/gif_media_preview.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_bubble_layout.dart';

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
    this.sizeBytes = 0,
    this.autoDownload = false,
    this.chatType = 'private',
    this.policyManaged = false,
    this.cacheKey,
    this.onDownloaded,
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
  final int sizeBytes;
  final bool autoDownload;
  final String chatType;
  final bool policyManaged;
  final String? cacheKey;
  final void Function(String path)? onDownloaded;

  @override
  Widget build(BuildContext context) {
    final ratio = ZenoraMediaBubbleLayout.ratioForDimensions(
      width: gifWidth,
      height: gifHeight,
      fallback: 1.18,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final screen = MediaQuery.sizeOf(context);
        final availableWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : screen.width * .72;
        final width = math
            .min(340.0, math.min(availableWidth, screen.width * .82))
            .toDouble();
        final mediaSize = ZenoraMediaBubbleLayout.fit(
          width: width,
          aspectRatio: ratio,
        );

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
              width: mediaSize.width,
              height: mediaSize.height,
              child: GifMediaPreview(
                url: url,
                fileName: fileName,
                mime: mime,
                filePath: filePath,
                downloadUrl: downloadUrl,
                previewUrl: thumbnailUrl,
                uploadId: uploadId,
                sizeBytes: sizeBytes,
                fit: BoxFit.cover,
                enableTapToPause: false,
                autoDownload: autoDownload,
                manualDownload: !autoDownload,
                chatType: chatType,
                policyManaged: policyManaged,
                cacheKey: cacheKey,
                onDownloaded: onDownloaded,
              ),
            ),
          ),
        );
      },
    );
  }
}
