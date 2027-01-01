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
    this.repaint,
    required super.child,
  });

  final ShapeBorder shape;
  final Color? color;
  final Gradient? gradient;
  final Listenable? repaint;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderZenoraMessageBubbleSurface(
      shape: shape,
      color: color,
      gradient: gradient,
      repaint: repaint,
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
      ..gradient = gradient
      ..repaint = repaint;
  }
}

class _RenderZenoraMessageBubbleSurface extends RenderProxyBox {
  _RenderZenoraMessageBubbleSurface({
    required ShapeBorder shape,
    Color? color,
    Gradient? gradient,
    Listenable? repaint,
  })  : _shape = shape,
        _color = color,
        _gradient = gradient,
        _repaint = repaint;

  ShapeBorder _shape;
  Color? _color;
  Gradient? _gradient;
  Listenable? _repaint;

  void _handleRepaint() {
    if (!attached || !hasSize) return;
    final viewport = _findViewport();
    if (viewport is! RenderBox || !viewport.attached || !viewport.hasSize) {
      return;
    }
    try {
      final transform = getTransformTo(viewport);
      final rect = MatrixUtils.transformRect(transform, Offset.zero & size);
      if (rect.overlaps(Offset.zero & viewport.size)) {
        markNeedsPaint();
      }
    } catch (_) {
      // The row may be detaching while the scroll position notifies listeners.
    }
  }

  set repaint(Listenable? value) {
    if (identical(_repaint, value)) return;
    if (attached) _repaint?.removeListener(_handleRepaint);
    _repaint = value;
    if (attached) _repaint?.addListener(_handleRepaint);
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _repaint?.addListener(_handleRepaint);
  }

  @override
  void detach() {
    _repaint?.removeListener(_handleRepaint);
    super.detach();
  }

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

  RenderBox? _findViewport() {
    RenderObject? ancestor = parent;
    while (ancestor != null) {
      if (ancestor is RenderAbstractViewport) {
        return ancestor as RenderBox;
      }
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
