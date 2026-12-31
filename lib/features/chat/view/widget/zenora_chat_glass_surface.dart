import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';

const LinearGradient zenoraLightGlassGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: <Color>[Color(0xD5F7FBFE), Color(0xC5E7F0F7), Color(0xD2EFF5F9)],
);
const LinearGradient zenoraDarkGlassGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: <Color>[Color(0xC43B5972), Color(0xB02A4055), Color(0xC037526B)],
);

enum ZenoraGlassFadeEdge { top, bottom }

// Shared header-glass tuning. Keep the backdrop as one live filter pass while
// making its rendered strength comparable to the in-bubble photo preview.
const double zenoraChatHeaderBackdropBlurSigma = 28;
const double zenoraChatHeaderBackdropHorizontalFeather = 0.035;
// Keep the complete toolbar crisp in geometry but strongly blurred behind it;
// begin the feather only below the toolbar and fade into the message list.
const double zenoraChatHeaderBackdropFadeStart = 0.62;
const LinearGradient zenoraLightChatHeaderBackdropTint = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: <Color>[
    Color(0x70DCECF6),
    Color(0x48EAF3F8),
    Color(0x00EAF3F8),
  ],
  stops: <double>[0, 0.58, 1],
);
const LinearGradient zenoraDarkChatHeaderBackdropTint = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: <Color>[
    Color(0x70344F68),
    Color(0x48344F68),
    Color(0x00344F68),
  ],
  stops: <double>[0, 0.58, 1],
);

/// Reusable frosted-glass treatment for chat chrome only.
///
/// Each surface applies one backdrop filter. Edge feathering is provided by a
/// lightweight ambient shadow rather than a second, larger BackdropFilter.
class ZenoraChatGlassSurface extends StatelessWidget {
  const ZenoraChatGlassSurface({
    super.key,
    required this.child,
    required this.tint,
    this.backgroundGradient,
    this.borderColor = const Color(0x38FFFFFF),
    this.blurSigma = 18,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.padding = EdgeInsets.zero,
    this.edgeFeather = 0,
    this.boxShadows = const <BoxShadow>[
      BoxShadow(color: Color(0x26000000), blurRadius: 18, offset: Offset(0, 5)),
    ],
  });

  final Widget child;
  final Color tint;
  final Gradient? backgroundGradient;
  final Color borderColor;
  final double blurSigma;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;
  final double edgeFeather;
  final List<BoxShadow> boxShadows;

  List<BoxShadow> get _effectiveShadows {
    if (edgeFeather <= 0) return boxShadows;
    final feather = edgeFeather.clamp(1.0, 18.0).toDouble();
    return <BoxShadow>[
      ...boxShadows,
      BoxShadow(
        color: tint.withOpacity(0.07),
        blurRadius: feather * 1.35,
        spreadRadius: -feather * 0.18,
      ),
    ];
  }

  Widget _surface() => ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: blurSigma.clamp(0.0, 32.0).toDouble(),
            sigmaY: blurSigma.clamp(0.0, 32.0).toDouble(),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: backgroundGradient == null ? tint : null,
              gradient: backgroundGradient,
              borderRadius: borderRadius,
              border: Border.all(color: borderColor, width: 1),
            ),
            child: Padding(padding: padding, child: child),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          boxShadow: _effectiveShadows,
        ),
        child: _surface(),
      );
}

/// Full-width backdrop for the header and bottom dock. The fade reveals the
/// conversation naturally at its inner edge while retaining a subtle glass
/// treatment at the screen edge.
class ZenoraChatGlassBackdrop extends StatelessWidget {
  const ZenoraChatGlassBackdrop({
    super.key,
    required this.edge,
    required this.tint,
    this.blurSigma = 18,
    this.horizontalFeather = 0.045,
  });

  final ZenoraGlassFadeEdge edge;
  final Gradient tint;
  final double blurSigma;
  final double horizontalFeather;

  @override
  Widget build(BuildContext context) {
    final verticalMask = edge == ZenoraGlassFadeEdge.bottom
        ? const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Colors.white, Colors.white, Colors.transparent],
            stops: <double>[0, 0.62, 1],
          )
        : const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Colors.white, Colors.white, Colors.transparent],
            stops: <double>[0, zenoraChatHeaderBackdropFadeStart, 1],
          );
    final side = horizontalFeather.clamp(0.0, 0.18).toDouble();
    final horizontalMask = LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: <Color>[Colors.transparent, Colors.white, Colors.white, Colors.transparent],
      stops: <double>[0, side, 1 - side, 1],
    );
    return ClipRect(
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: verticalMask.createShader,
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: horizontalMask.createShader,
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(
              sigmaX: blurSigma.clamp(0.0, 28.0).toDouble(),
              sigmaY: blurSigma.clamp(0.0, 28.0).toDouble(),
            ),
            child: DecoratedBox(decoration: BoxDecoration(gradient: tint)),
          ),
        ),
      ),
    );
  }
}

/// Applies the shared frosted-glass treatment to a regular SnackBar.
SnackBar zenoraGlassSnackBar(BuildContext context, SnackBar source) {
  final colors = ZenoraThemeColors.of(context);
  return SnackBar(
    content: ZenoraChatGlassSurface(
      blurSigma: 16,
      edgeFeather: 4,
      borderRadius: BorderRadius.circular(18),
      tint: colors.isLight ? const Color(0xD6EDF5FA) : const Color(0xB33A5872),
      backgroundGradient: colors.isLight ? zenoraLightGlassGradient : zenoraDarkGlassGradient,
      borderColor: colors.isLight ? const Color(0x80FFFFFF) : const Color(0x3DFFFFFF),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
      boxShadows: const <BoxShadow>[
        BoxShadow(color: Color(0x26000000), blurRadius: 20, offset: Offset(0, 5)),
      ],
      child: DefaultTextStyle.merge(
        style: TextStyle(color: colors.composerText),
        child: source.content,
      ),
    ),
    backgroundColor: Colors.transparent,
    elevation: 0,
    behavior: SnackBarBehavior.floating,
    margin: source.width == null ? source.margin ?? const EdgeInsets.fromLTRB(16, 0, 16, 12) : null,
    padding: EdgeInsets.zero,
    width: source.width,
    duration: source.duration,
    animation: source.animation,
    onVisible: source.onVisible,
    action: source.action,
    dismissDirection: source.dismissDirection,
    showCloseIcon: source.showCloseIcon,
    closeIconColor: source.closeIconColor,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    clipBehavior: Clip.none,
  );
}
