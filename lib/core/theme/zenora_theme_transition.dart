import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Makes the theme action available to descendants while retaining the
/// global coordinate of the initiating control.
class ZenoraThemeTransitionScope extends InheritedWidget {
  const ZenoraThemeTransitionScope({
    super.key,
    required this.toggleFrom,
    required super.child,
  });

  final Future<void> Function(Offset globalPosition) toggleFrom;

  static ZenoraThemeTransitionScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<
          ZenoraThemeTransitionScope>();

  @override
  bool updateShouldNotify(ZenoraThemeTransitionScope oldWidget) =>
      toggleFrom != oldWidget.toggleFrom;
}

/// Captures the current app surface, changes ThemeMode, then reveals the new
/// theme through a circular aperture centered on the tapped theme button.
class ZenoraThemeTransition extends StatefulWidget {
  const ZenoraThemeTransition({
    super.key,
    required this.onToggle,
    required this.child,
  });

  final VoidCallback onToggle;
  final Widget child;

  @override
  State<ZenoraThemeTransition> createState() =>
      _ZenoraThemeTransitionState();
}

class _ZenoraThemeTransitionState extends State<ZenoraThemeTransition>
    with SingleTickerProviderStateMixin {
  final GlobalKey _captureKey =
      GlobalKey(debugLabel: 'zenora-theme-transition-capture');
  late final AnimationController _controller;
  ui.Image? _previousFrame;
  Offset _origin = Offset.zero;
  Size _frameSize = Size.zero;
  bool _isAnimating = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 640),
    );
  }

  Future<void> _toggleFrom(Offset globalPosition) async {
    if (_isAnimating) return;

    final boundaryContext = _captureKey.currentContext;
    final renderObject = boundaryContext?.findRenderObject();
    if (renderObject is! RenderRepaintBoundary || !renderObject.hasSize) {
      widget.onToggle();
      return;
    }

    ui.Image? capturedFrame;
    try {
      final pixelRatio = MediaQuery.devicePixelRatioOf(context);
      capturedFrame = await renderObject.toImage(pixelRatio: pixelRatio);
      if (!mounted) {
        capturedFrame.dispose();
        return;
      }

      final localOrigin = renderObject.globalToLocal(globalPosition);
      setState(() {
        _previousFrame = capturedFrame;
        _origin = Offset(
          localOrigin.dx.clamp(0.0, renderObject.size.width).toDouble(),
          localOrigin.dy.clamp(0.0, renderObject.size.height).toDouble(),
        );
        _frameSize = renderObject.size;
        _isAnimating = true;
      });

      widget.onToggle();
      await _controller.forward(from: 0);
    } catch (error) {
      debugPrint('Zenora theme ripple capture failed: $error');
      if (mounted && !_isAnimating) widget.onToggle();
    } finally {
      if (mounted) {
        setState(() {
          _previousFrame?.dispose();
          _previousFrame = null;
          _isAnimating = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final oldFrame = _previousFrame;
    return ZenoraThemeTransitionScope(
      toggleFrom: _toggleFrom,
      child: RepaintBoundary(
        key: _captureKey,
        child: Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            if (oldFrame != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _controller,
                    child: RawImage(
                      image: oldFrame,
                      fit: BoxFit.fill,
                      filterQuality: FilterQuality.medium,
                    ),
                    builder: (context, child) {
                      final progress = Curves.easeInOutCubic.transform(
                        _controller.value,
                      );
                      final maximumRadius =
                          math.sqrt(_frameSize.width * _frameSize.width +
                              _frameSize.height * _frameSize.height) *
                          1.15;
                      return ClipPath(
                        clipper: _CircularThemeRevealClipper(
                          center: _origin,
                          radius: maximumRadius * progress,
                        ),
                        child: child,
                      );
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _previousFrame?.dispose();
    _controller.dispose();
    super.dispose();
  }
}

class _CircularThemeRevealClipper extends CustomClipper<Path> {
  const _CircularThemeRevealClipper({
    required this.center,
    required this.radius,
  });

  final Offset center;
  final double radius;

  @override
  Path getClip(Size size) {
    final path = Path()..fillType = PathFillType.evenOdd;
    path.addRect(Offset.zero & size);
    path.addOval(Rect.fromCircle(center: center, radius: radius));
    return path;
  }

  @override
  bool shouldReclip(_CircularThemeRevealClipper oldClipper) =>
      center != oldClipper.center || radius != oldClipper.radius;
}
