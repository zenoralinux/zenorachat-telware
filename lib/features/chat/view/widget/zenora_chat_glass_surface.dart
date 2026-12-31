import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Reusable frosted-glass treatment for chat chrome only.
/// Message bubbles and reaction controls intentionally do not use this widget.
class ZenoraChatGlassSurface extends StatelessWidget {
  const ZenoraChatGlassSurface({
    super.key,
    required this.child,
    required this.tint,
    this.borderColor = const Color(0x38FFFFFF),
    this.blurSigma = 22,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.padding = EdgeInsets.zero,
    this.edgeFeather = 0,
    this.boxShadows = const <BoxShadow>[
      BoxShadow(
        color: Color(0x26000000),
        blurRadius: 18,
        offset: Offset(0, 5),
      ),
    ],
  });

  final Widget child;
  final Color tint;
  final Color borderColor;
  final double blurSigma;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;
  /// Adds a softly feathered backdrop blur outside the crisp glass body.
  final double edgeFeather;
  final List<BoxShadow> boxShadows;

  Widget _surface() {
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tint,
            borderRadius: borderRadius,
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }

  Widget _softHalo() {
    final feather = edgeFeather.clamp(1.0, 24.0).toDouble();
    final haloRadius = borderRadius.add(BorderRadius.circular(feather));
    return Positioned.fill(
      left: -feather,
      top: -feather,
      right: -feather,
      bottom: -feather,
      child: IgnorePointer(
        child: ClipRRect(
          borderRadius: haloRadius,
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Colors.transparent,
                Colors.white,
                Colors.white,
                Colors.transparent,
              ],
              stops: <double>[0, 0.20, 0.80, 1],
            ).createShader(bounds),
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => const LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: <Color>[
                  Colors.transparent,
                  Colors.white,
                  Colors.white,
                  Colors.transparent,
                ],
                stops: <double>[0, 0.14, 0.86, 1],
              ).createShader(bounds),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(
                  sigmaX: blurSigma + 9,
                  sigmaY: blurSigma + 9,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: tint.withOpacity(0.22),
                    borderRadius: haloRadius,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: boxShadows,
      ),
      child: edgeFeather > 0
          ? Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                _softHalo(),
                _surface(),
              ],
            )
          : _surface(),
    );
  }
}
