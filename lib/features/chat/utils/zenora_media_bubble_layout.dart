import 'package:flutter/widgets.dart';

/// Shared geometry for in-chat photo, video and GIF bubbles.
///
/// The caller chooses the established width policy for its media kind. This
/// helper never reduces that width to satisfy an arbitrary height cap: the
/// rendered height follows the source aspect ratio instead.
class ZenoraMediaBubbleLayout {
  const ZenoraMediaBubbleLayout._();

  static double ratioForDimensions({
    required num width,
    required num height,
    double fallback = 1,
  }) {
    if (width <= 0 || height <= 0) return fallback;
    final ratio = width.toDouble() / height.toDouble();
    if (!ratio.isFinite || ratio <= 0) return fallback;
    return ratio;
  }

  static Size fromViewport({
    required double viewportWidth,
    required double widthFraction,
    required double minWidth,
    required double maxWidth,
    required double aspectRatio,
  }) {
    final safeViewportWidth =
        viewportWidth.isFinite && viewportWidth > 0 ? viewportWidth : maxWidth;
    final width = (safeViewportWidth * widthFraction)
        .clamp(minWidth, maxWidth)
        .toDouble();
    return fit(width: width, aspectRatio: aspectRatio);
  }

  static Size fit({
    required double width,
    required double aspectRatio,
  }) {
    final safeWidth = width.isFinite && width > 0 ? width : 0.0;
    final safeRatio =
        aspectRatio.isFinite && aspectRatio > 0 ? aspectRatio : 1.0;
    return Size(safeWidth, safeWidth / safeRatio);
  }
}
