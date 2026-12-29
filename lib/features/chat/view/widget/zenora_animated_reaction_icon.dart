import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_reaction_animation_controller.dart';

/// Inline reaction glyph with a one-shot, fully local activation burst.
class ZenoraAnimatedReactionIcon extends StatefulWidget {
  const ZenoraAnimatedReactionIcon({
    super.key,
    required this.messageId,
    required this.emoji,
    this.fontSize = 16,
  });

  final int messageId;
  final String emoji;
  final double fontSize;

  @override
  State<ZenoraAnimatedReactionIcon> createState() =>
      _ZenoraAnimatedReactionIconState();
}

class _ZenoraAnimatedReactionIconState extends State<ZenoraAnimatedReactionIcon>
    with SingleTickerProviderStateMixin {
  static const Duration _effectDuration = Duration(milliseconds: 920);
  final LayerLink _layerLink = LayerLink();
  late final AnimationController _controller;
  OverlayEntry? _overlayEntry;
  int _lastSequence = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _effectDuration)
      ..addStatusListener(_onAnimationStatus);
    ZenoraReactionAnimationController.event.addListener(_onReactionEvent);
    // The chip may be inserted by the same state update that emitted the event.
    _onReactionEvent();
  }

  @override
  void dispose() {
    ZenoraReactionAnimationController.event.removeListener(_onReactionEvent);
    _removeOverlay();
    _controller
      ..removeStatusListener(_onAnimationStatus)
      ..dispose();
    super.dispose();
  }

  void _onAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _removeOverlay();
  }

  void _onReactionEvent() {
    final event = ZenoraReactionAnimationController.event.value;
    if (!mounted ||
        event == null ||
        event.sequence == _lastSequence ||
        event.messageId != widget.messageId ||
        event.emoji != widget.emoji ||
        !ZenoraReactionAnimationController.claim(event)) {
      return;
    }
    _lastSequence = event.sequence;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    _removeOverlay();
    _overlayEntry = OverlayEntry(
      builder: (overlayContext) => IgnorePointer(
        child: CompositedTransformFollower(
          link: _layerLink,
          showWhenUnlinked: false,
          offset: const Offset(-38, -94),
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              final progress = _controller.value;
              final fade = progress < 0.76
                  ? 1.0
                  : ((1.0 - progress) / 0.24).clamp(0.0, 1.0).toDouble();
              final rotation =
                  math.sin(progress * math.pi * 2.0) * 0.075 * (1.0 - progress);
              return Opacity(
                opacity: fade,
                child: SizedBox(
                  key: ValueKey<String>(
                    'zenora-reaction-effect-${widget.messageId}-${widget.emoji}',
                  ),
                  width: 96,
                  height: 96,
                  child: Stack(
                    fit: StackFit.expand,
                    alignment: Alignment.center,
                    children: [
                      CustomPaint(
                        painter: _ReactionBurstPainter(
                          progress: progress,
                          emoji: widget.emoji,
                        ),
                      ),
                      Center(
                        child: Transform.rotate(
                          angle: rotation,
                          child: Transform.scale(
                            scale: _reactionScale(progress),
                            child: Text(
                              widget.emoji,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 45,
                                height: 1,
                                shadows: <Shadow>[
                                  Shadow(
                                    color: Color(0x55000000),
                                    blurRadius: 9,
                                    offset: Offset(0, 3),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    overlay.insert(_overlayEntry!);
    _controller.forward(from: 0);
  }

  double _reactionScale(double progress) {
    if (progress < 0.24) {
      return 0.28 + (0.98 * Curves.easeOutBack.transform(progress / 0.24));
    }
    if (progress < 0.62) {
      return 1.26 -
          (0.25 * Curves.easeOutCubic.transform((progress - 0.24) / 0.38));
    }
    final tail = (progress - 0.62) / 0.38;
    return 1.01 + (0.035 * math.sin(tail * math.pi));
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry?.dispose();
    _overlayEntry = null;
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _layerLink,
      child: SizedBox(
        width: widget.fontSize + 2,
        height: widget.fontSize + 3,
        child: Center(
          child: Text(
            widget.emoji,
            maxLines: 1,
            style: TextStyle(fontSize: widget.fontSize, height: 1),
          ),
        ),
      ),
    );
  }
}

class _ReactionBurstPainter extends CustomPainter {
  const _ReactionBurstPainter({required this.progress, required this.emoji});

  final double progress;
  final String emoji;

  static const List<Color> _palette = <Color>[
    Color(0xFFFF6B8A),
    Color(0xFFFFC857),
    Color(0xFF63C7FF),
    Color(0xFF9B8CFF),
    Color(0xFF67DDAA),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final seed = emoji.runes.fold<int>(0, (sum, rune) => sum + rune) % 17;
    final fade = (1.0 - progress).clamp(0.0, 1.0).toDouble();
    final travel = 8.0 + (35.0 * Curves.easeOutCubic.transform(progress));
    final gravity = progress * progress * 8.0;

    for (var index = 0; index < 12; index++) {
      final angle = (math.pi * 2 * index / 12) + (seed * 0.07);
      final distance = travel * (index.isEven ? 1.0 : 0.82);
      final point = Offset(
        center.dx + math.cos(angle) * distance,
        center.dy + math.sin(angle) * distance + gravity,
      );
      final radius = (1.3 + (index % 3) * 0.65) * fade;
      final paint = Paint()
        ..style = PaintingStyle.fill
        ..color = _palette[(index + seed) % _palette.length].withOpacity(fade);
      if (index % 3 == 0) {
        canvas.drawPath(_starPath(point, radius * 2.2, radius * 0.8), paint);
      } else {
        canvas.drawCircle(point, radius, paint);
      }
    }
  }

  Path _starPath(Offset center, double outerRadius, double innerRadius) {
    final path = Path();
    for (var point = 0; point < 10; point++) {
      final radius = point.isEven ? outerRadius : innerRadius;
      final angle = (-math.pi / 2) + (math.pi * point / 5);
      final position = Offset(
        center.dx + math.cos(angle) * radius,
        center.dy + math.sin(angle) * radius,
      );
      if (point == 0) {
        path.moveTo(position.dx, position.dy);
      } else {
        path.lineTo(position.dx, position.dy);
      }
    }
    return path..close();
  }

  @override
  bool shouldRepaint(covariant _ReactionBurstPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.emoji != emoji;
}
