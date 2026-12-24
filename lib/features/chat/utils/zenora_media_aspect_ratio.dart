/// Aspect-ratio helpers for media whose display orientation may differ from
/// the encoded track orientation.
class ZenoraMediaAspectRatio {
  const ZenoraMediaAspectRatio._();

  static bool hasValidDimensions({
    required num width,
    required num height,
  }) {
    final w = width.toDouble();
    final h = height.toDouble();
    if (!w.isFinite || !h.isFinite || w <= 0 || h <= 0) return false;
    final ratio = w / h;
    return ratio.isFinite && ratio >= 0.05 && ratio <= 20;
  }

  /// Tiny legacy room-list thumbnails are often square/cropped and must not
  /// replace a video's real aspect ratio.
  static bool hasUsefulPosterDimensions({
    required num width,
    required num height,
    int minEdge = 64,
  }) {
    if (!hasValidDimensions(width: width, height: height)) return false;
    return width >= minEdge && height >= minEdge;
  }

  static double fromDimensions({
    required num width,
    required num height,
    double fallback = 16 / 9,
  }) {
    if (!hasValidDimensions(width: width, height: height)) return fallback;
    return width.toDouble() / height.toDouble();
  }

  /// Returns dimensions after applying the same clockwise rotation correction
  /// exposed by video_player when it renders a track.
  static ({int width, int height}) orientedDimensions({
    required num width,
    required num height,
    required int rotationCorrection,
  }) {
    var resolvedWidth = width.round();
    var resolvedHeight = height.round();
    final rotation = ((rotationCorrection % 360) + 360) % 360;
    if (rotation == 90 || rotation == 270) {
      final previousWidth = resolvedWidth;
      resolvedWidth = resolvedHeight;
      resolvedHeight = previousWidth;
    }
    return (width: resolvedWidth, height: resolvedHeight);
  }
}
