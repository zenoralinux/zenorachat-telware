import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// The visual treatment used by Web for each not-yet-ready media preview.
enum ZenoraMediaPreviewKind {
  photo,
  videoPoster,
  albumPhoto,
  gifPoster,
}

class ZenoraMediaPreviewEffect extends StatelessWidget {
  const ZenoraMediaPreviewEffect({
    super.key,
    required this.kind,
    required this.child,
    this.isBlurred = true,
  });

  final ZenoraMediaPreviewKind kind;
  final Widget child;
  final bool isBlurred;

  static double blurSigmaFor(ZenoraMediaPreviewKind kind) {
    switch (kind) {
      case ZenoraMediaPreviewKind.photo:
      case ZenoraMediaPreviewKind.gifPoster:
        return 14.0;
      case ZenoraMediaPreviewKind.videoPoster:
        return 1.4;
      case ZenoraMediaPreviewKind.albumPhoto:
        return 1.2;
    }
  }

  static double saturationFor(ZenoraMediaPreviewKind kind) {
    switch (kind) {
      case ZenoraMediaPreviewKind.videoPoster:
        return 0.86;
      case ZenoraMediaPreviewKind.albumPhoto:
        return 0.85;
      case ZenoraMediaPreviewKind.photo:
      case ZenoraMediaPreviewKind.gifPoster:
        return 1.0;
    }
  }

  static List<double> saturationMatrixFor(ZenoraMediaPreviewKind kind) {
    final saturation = saturationFor(kind);
    final inverse = 1.0 - saturation;
    const red = 0.213;
    const green = 0.715;
    const blue = 0.072;
    return <double>[
      red * inverse + saturation, green * inverse, blue * inverse, 0, 0,
      red * inverse, green * inverse + saturation, blue * inverse, 0, 0,
      red * inverse, green * inverse, blue * inverse + saturation, 0, 0,
      0, 0, 0, 1, 0,
    ];
  }

  static double scaleFor(ZenoraMediaPreviewKind kind) {
    switch (kind) {
      case ZenoraMediaPreviewKind.photo:
      case ZenoraMediaPreviewKind.gifPoster:
        return 1.08;
      case ZenoraMediaPreviewKind.videoPoster:
        return 1.03;
      case ZenoraMediaPreviewKind.albumPhoto:
        return 1.035;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!isBlurred) return child;

    Widget result = child;
    final saturation = saturationFor(kind);
    if (saturation != 1.0) {
      result = ColorFiltered(
        colorFilter: ColorFilter.matrix(saturationMatrixFor(kind)),
        child: result,
      );
    }

    final sigma = blurSigmaFor(kind);
    if (sigma > 0) {
      result = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: result,
      );
    }

    final scale = scaleFor(kind);
    if (scale != 1.0) {
      result = Transform.scale(
        scale: scale,
        alignment: Alignment.center,
        child: result,
      );
    }
    return ClipRect(child: result);
  }
}

/// Preserves a media item's ratio while respecting the bubble's existing width
/// and height ceilings. Portrait media can become narrower to avoid distortion.
class ZenoraMediaBubbleLayout {
  const ZenoraMediaBubbleLayout._();

  static Size fitAspectRatio({
    required double preferredWidth,
    required double maxWidth,
    required double maxHeight,
    required double aspectRatio,
  }) {
    final safeRatio = aspectRatio.isFinite && aspectRatio > 0
        ? aspectRatio
        : 1.0;
    final safePreferredWidth =
        preferredWidth.isFinite && preferredWidth > 0 ? preferredWidth : 1.0;
    final safeMaxWidth =
        maxWidth.isFinite && maxWidth > 0 ? maxWidth : safePreferredWidth;
    final safeMaxHeight =
        maxHeight.isFinite && maxHeight > 0 ? maxHeight : safePreferredWidth;

    final width = math.min(
      math.min(safePreferredWidth, safeMaxWidth),
      safeMaxHeight * safeRatio,
    );
    return Size(width, width / safeRatio);
  }
}
