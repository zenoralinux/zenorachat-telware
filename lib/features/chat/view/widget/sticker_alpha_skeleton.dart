import 'package:flutter/material.dart';

/// Uses the transparent preview itself as an alpha mask for a Telegram-like
/// shimmer. Transparent pixels stay transparent; no square backdrop is drawn.
class StickerAlphaSkeleton extends StatefulWidget {
  const StickerAlphaSkeleton({
    super.key,
    required this.previewUrl,
    this.width = 200,
    this.height = 200,
  });

  final String previewUrl;
  final double width;
  final double height;

  @override
  State<StickerAlphaSkeleton> createState() => _StickerAlphaSkeletonState();
}

class _StickerAlphaSkeletonState extends State<StickerAlphaSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  )..repeat();

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  LinearGradient _gradient() {
    final start = -1.6 + (_animation.value * 3.2);
    return LinearGradient(
      begin: Alignment(start, -0.35),
      end: Alignment(start + 1.4, 0.35),
      colors: <Color>[
        Colors.white.withOpacity(0.10),
        Colors.white.withOpacity(0.48),
        Colors.white.withOpacity(0.16),
      ],
      stops: const <double>[0, 0.48, 1],
    );
  }

  Widget _fallback() => AnimatedBuilder(
        animation: _animation,
        builder: (context, child) => CustomPaint(
          painter: _StickerSilhouettePainter(_gradient()),
          size: Size(widget.width, widget.height),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final url = widget.previewUrl.trim();
    if (url.isEmpty) return _fallback();
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: Image.network(
        url,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.low,
        gaplessPlayback: true,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (frame == null && !wasSynchronouslyLoaded) return _fallback();
          return AnimatedBuilder(
            animation: _animation,
            child: child,
            builder: (context, image) => ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (bounds) => _gradient().createShader(bounds),
              child: image,
            ),
          );
        },
        errorBuilder: (context, error, stackTrace) => _fallback(),
      ),
    );
  }
}

class _StickerSilhouettePainter extends CustomPainter {
  const _StickerSilhouettePainter(this.gradient);
  final Gradient gradient;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(w * 0.50, h * 0.12)
      ..cubicTo(w * 0.69, h * 0.04, w * 0.81, h * 0.19, w * 0.83, h * 0.35)
      ..cubicTo(w * 0.99, h * 0.43, w * 0.91, h * 0.67, w * 0.77, h * 0.73)
      ..cubicTo(w * 0.73, h * 0.91, w * 0.49, h * 0.96, w * 0.38, h * 0.82)
      ..cubicTo(w * 0.19, h * 0.87, w * 0.08, h * 0.67, w * 0.19, h * 0.52)
      ..cubicTo(w * 0.07, h * 0.34, w * 0.28, h * 0.16, w * 0.50, h * 0.12)
      ..close();
    canvas.drawPath(path, Paint()..shader = gradient.createShader(Offset.zero & size));
  }

  @override
  bool shouldRepaint(covariant _StickerSilhouettePainter oldDelegate) =>
      oldDelegate.gradient != gradient;
}
