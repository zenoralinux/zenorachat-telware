import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_chat_visual_tokens.dart';

/// One clipped backdrop-filter surface for fixed chat chrome only.
/// Do not place this around message rows, stickers or individual media tiles.
class ZenoraChatGlassSurface extends StatelessWidget {
  const ZenoraChatGlassSurface({
    super.key,
    required this.child,
    required this.fillColor,
    required this.strokeColor,
    this.radius = ZenoraChatGlassTokens.headerRadius,
    this.blurSigma = ZenoraChatGlassTokens.blurSigma,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final Color fillColor;
  final Color strokeColor;
  final double radius;
  final double blurSigma;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withOpacity(.08),
            blurRadius: 16,
            spreadRadius: -8,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: fillColor,
              borderRadius: shape,
              border: Border.all(color: strokeColor, width: 1),
            ),
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

class ZenoraChatGlassIconButton extends StatelessWidget {
  const ZenoraChatGlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    required this.foregroundColor,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final String tooltip;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: ZenoraChatSpacing.touchTarget,
      height: ZenoraChatSpacing.touchTarget,
      child: ZenoraChatGlassSurface(
        radius: ZenoraChatSpacing.touchTarget / 2,
        fillColor: Theme.of(context).brightness == Brightness.dark
            ? Colors.white.withOpacity(.10)
            : Colors.white.withOpacity(.58),
        strokeColor: foregroundColor.withOpacity(.14),
        padding: EdgeInsets.zero,
        blurSigma: 16,
        child: IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          icon: Icon(icon, color: foregroundColor, size: 22),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(
            width: ZenoraChatSpacing.touchTarget,
            height: ZenoraChatSpacing.touchTarget,
          ),
        ),
      ),
    );
  }
}
