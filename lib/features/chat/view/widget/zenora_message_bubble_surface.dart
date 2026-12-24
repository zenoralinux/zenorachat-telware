import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'package:telware_cross_platform/features/chat/utils/zenora_message_grouping.dart';

/// Paints a message background using the same coordinate system as its chat
/// viewport. The gradient therefore stays continuous while rows move during
/// scrolling instead of restarting inside every individual bubble.
class ZenoraMessageBubbleSurface extends SingleChildRenderObjectWidget {
  const ZenoraMessageBubbleSurface({
    super.key,
    required this.shape,
    this.color,
    this.gradient,
    required super.child,
  });

  final ShapeBorder shape;
  final Color? color;
  final Gradient? gradient;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderZenoraMessageBubbleSurface(
      shape: shape,
      color: color,
      gradient: gradient,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderZenoraMessageBubbleSurface renderObject,
  ) {
    renderObject
      ..shape = shape
      ..color = color
      ..gradient = gradient;
  }
}

class _RenderZenoraMessageBubbleSurface extends RenderProxyBox {
  _RenderZenoraMessageBubbleSurface({
    required ShapeBorder shape,
    Color? color,
    Gradient? gradient,
  })  : _shape = shape,
        _color = color,
        _gradient = gradient;

  ShapeBorder _shape;
  Color? _color;
  Gradient? _gradient;

  set shape(ShapeBorder value) {
    if (_shape == value) return;
    _shape = value;
    markNeedsPaint();
  }

  set color(Color? value) {
    if (_color == value) return;
    _color = value;
    markNeedsPaint();
  }

  set gradient(Gradient? value) {
    if (_gradient == value) return;
    _gradient = value;
    markNeedsPaint();
  }

  RenderAbstractViewport? _findViewport() {
    RenderObject? ancestor = parent;
    while (ancestor != null) {
      if (ancestor is RenderAbstractViewport) return ancestor;
      ancestor = ancestor.parent;
    }
    return null;
  }

  @override
  Rect get paintBounds {
    final base = super.paintBounds;
    final border = _shape;
    if (border is! ZenoraMessageBubbleBorder || !border.hasVisibleTail) {
      return base;
    }

    return Rect.fromLTRB(
      base.left - (border.isOutgoing ? 0 : border.tailWidth),
      base.top,
      base.right + (border.isOutgoing ? border.tailWidth : 0),
      base.bottom + border.tailHeight,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final color = _color;
    final gradient = _gradient;
    if (color != null || gradient != null) {
      final paint = Paint()..style = PaintingStyle.fill;

      if (gradient != null) {
        var shaderRect = offset & size;
        final viewport = _findViewport();
        if (viewport is RenderBox && viewport.hasSize) {
          final localToViewport = getTransformTo(viewport);
          final bubbleOriginInViewport =
              MatrixUtils.transformPoint(localToViewport, Offset.zero);
          shaderRect = Rect.fromLTWH(
            offset.dx - bubbleOriginInViewport.dx,
            offset.dy - bubbleOriginInViewport.dy,
            viewport.size.width,
            viewport.size.height,
          );
        }
        paint.shader = gradient.createShader(shaderRect);
      } else {
        paint.color = color!;
      }

      final path = _shape.getOuterPath(Offset.zero & size);
      context.canvas.drawPath(path.shift(offset), paint);
    }

    super.paint(context, offset);
  }
}
