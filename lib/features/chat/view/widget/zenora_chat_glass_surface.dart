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
  final List<BoxShadow> boxShadows;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: boxShadows,
      ),
      child: ClipRRect(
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
      ),
    );
  }
}
