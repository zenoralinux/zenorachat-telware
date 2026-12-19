import 'dart:math' as math;

class GifMessageSize {
  const GifMessageSize({required this.width, required this.height});

  final double width;
  final double height;
}

/// Calculates a media-frame size without changing the source aspect ratio.
class GifMessageLayout {
  const GifMessageLayout._();

  static GifMessageSize calculate({
    required double availableWidth,
    required double screenWidth,
    required double screenHeight,
    required int sourceWidth,
    required int sourceHeight,
    double maximumWidth = 340,
    double maximumHeightRatio = .44,
    double minimumShortSide = 120,
  }) {
    final safeScreenWidth = math.max(1.0, screenWidth);
    final safeScreenHeight = math.max(1.0, screenHeight);
    final widthConstraint = availableWidth.isFinite && availableWidth > 0
        ? availableWidth
        : safeScreenWidth * .75;
    final maxWidth = math.max(
      1.0,
      math.min(maximumWidth, math.min(widthConstraint, safeScreenWidth * .78)),
    );
    final maxHeight = math.max(1.0, math.min(390.0, safeScreenHeight * maximumHeightRatio));
    final ratio = sourceWidth > 0 && sourceHeight > 0
        ? sourceWidth / sourceHeight
        : 1.18;
    final safeRatio = ratio.isFinite && ratio > 0 ? ratio : 1.18;

    var width = maxWidth;
    var height = width / safeRatio;
    if (height > maxHeight) {
      height = maxHeight;
      width = height * safeRatio;
    }

    // Avoid tiny landscape GIFs where possible, but never exceed the bubble
    // width or distort a source whose aspect ratio is unusually wide.
    final minimumHeight = math.min(minimumShortSide, maxHeight);
    if (height < minimumHeight) {
      final candidateWidth = minimumHeight * safeRatio;
      if (candidateWidth <= maxWidth) {
        width = candidateWidth;
        height = minimumHeight;
      }
    }

    return GifMessageSize(width: width, height: height);
  }
}
