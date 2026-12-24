import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Applies the same preview-only treatment used by ZenoraChat Web.
///
/// This widget wraps only the media pixels. Download/progress/play controls
/// should remain outside it so they stay crisp and fully interactive.
/// Motion previews use a deliberately visible 11px Gaussian blur; the previous
/// 1.4px value was too subtle at normal chat-bubble sizes.
class ZenoraMediaPreviewEffect extends StatelessWidget {
  const ZenoraMediaPreviewEffect({
    super.key,
    required this.child,
    this.blurSigma = 11,
    this.saturation = 0.86,
    this.scale = 1.03,
    this.enabled = true,
  });

  factory ZenoraMediaPreviewEffect.photo({
    Key? key,
    required Widget child,
    bool enabled = true,
  }) {
    return ZenoraMediaPreviewEffect(
      key: key,
      child: child,
      blurSigma: 14,
      saturation: 1,
      scale: 1.08,
      enabled: enabled,
    );
  }

  factory ZenoraMediaPreviewEffect.motion({
    Key? key,
    required Widget child,
    bool enabled = true,
  }) {
    return ZenoraMediaPreviewEffect(
      key: key,
      child: child,
      blurSigma: 11,
      saturation: 0.86,
      scale: 1.03,
      enabled: enabled,
    );
  }

  final Widget child;
  final double blurSigma;
  final double saturation;
  final double scale;
  final bool enabled;

  List<double> _saturationMatrix(double amount) {
    final inverse = 1 - amount;
    final red = 0.299 * inverse;
    final green = 0.587 * inverse;
    final blue = 0.114 * inverse;
    return <double>[
      red + amount, green, blue, 0, 0,
      red, green + amount, blue, 0, 0,
      red, green, blue + amount, 0, 0,
      0, 0, 0, 1, 0,
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;

    Widget result = ImageFiltered(
      imageFilter: ui.ImageFilter.blur(
        sigmaX: blurSigma,
        sigmaY: blurSigma,
        tileMode: ui.TileMode.clamp,
      ),
      child: child,
    );
    if (saturation != 1) {
      result = ColorFiltered(
        colorFilter: ColorFilter.matrix(_saturationMatrix(saturation)),
        child: result,
      );
    }

    return ClipRect(
      child: Transform.scale(
        scale: scale,
        alignment: Alignment.center,
        child: result,
      ),
    );
  }
}
