import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_media_preview_policy.dart';

/// Applies the same preview-only treatment used by ZenoraChat Web.
///
/// This widget wraps only the media pixels. Download/progress/play controls
/// should remain outside it so they stay crisp and fully interactive.
class ZenoraMediaPreviewEffect extends StatelessWidget {
  const ZenoraMediaPreviewEffect({
    super.key,
    required this.child,
    this.blurSigma = 1.4,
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
      blurSigma: ZenoraMediaPreviewPolicy.photoBlurSigma,
      saturation: 1,
      scale: ZenoraMediaPreviewPolicy.photoScale,
      enabled: enabled,
    );
  }

  /// Web's album tiles use a deliberately softer blur than standalone photos.
  factory ZenoraMediaPreviewEffect.albumPhoto({
    Key? key,
    required Widget child,
    bool enabled = true,
  }) {
    return ZenoraMediaPreviewEffect(
      key: key,
      child: child,
      blurSigma: ZenoraMediaPreviewPolicy.albumPhotoBlurSigma,
      saturation: 0.85,
      scale: ZenoraMediaPreviewPolicy.albumPhotoScale,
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
      blurSigma: ZenoraMediaPreviewPolicy.motionBlurSigma,
      saturation: ZenoraMediaPreviewPolicy.motionSaturation,
      scale: ZenoraMediaPreviewPolicy.motionScale,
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
