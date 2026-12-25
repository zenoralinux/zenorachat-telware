import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Telegram-style horizontal reply gesture, scoped to the message bubble.
///
/// A child horizontal control wins its own gesture arena before this ancestor
/// recognizer. Selection mode can disable the gesture from the message list.
class ZenoraSwipeToReply extends StatefulWidget {
  const ZenoraSwipeToReply({
    super.key,
    required this.child,
    required this.onReply,
    this.enabled = true,
    this.triggerDistance = 66,
    this.velocityThreshold = 720,
  });

  final Widget child;
  final VoidCallback onReply;
  final bool enabled;
  final double triggerDistance;
  final double velocityThreshold;

  @override
  State<ZenoraSwipeToReply> createState() => _ZenoraSwipeToReplyState();
}

class _ZenoraSwipeToReplyState extends State<ZenoraSwipeToReply> {
  double _dragDistance = 0;
  bool _dragging = false;

  double get _replyDirectionSign =>
      Directionality.of(context) == TextDirection.rtl ? 1 : -1;

  void _handleStart(DragStartDetails details) {
    if (!widget.enabled) return;
    setState(() {
      _dragging = true;
      _dragDistance = 0;
    });
  }

  void _handleUpdate(DragUpdateDetails details) {
    if (!_dragging || !widget.enabled) return;
    final towardReply = details.delta.dx * _replyDirectionSign;
    setState(() {
      _dragDistance = (_dragDistance + towardReply)
          .clamp(0.0, widget.triggerDistance + 18)
          .toDouble();
    });
  }

  void _handleEnd(DragEndDetails details) {
    if (!_dragging) return;
    final velocity = (details.primaryVelocity ?? 0) * _replyDirectionSign;
    final shouldReply = _dragDistance >= widget.triggerDistance ||
        (_dragDistance >= 20 && velocity >= widget.velocityThreshold);
    setState(() {
      _dragging = false;
      _dragDistance = 0;
    });
    if (shouldReply) {
      unawaited(HapticFeedback.selectionClick());
      widget.onReply();
    }
  }

  void _handleCancel() {
    if (!_dragging) return;
    setState(() {
      _dragging = false;
      _dragDistance = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final progress =
        (_dragDistance / widget.triggerDistance).clamp(0.0, 1.0).toDouble();
    final directionSign = _replyDirectionSign;
    final settleDuration = _dragging
        ? Duration.zero
        : const Duration(milliseconds: 180);

    return GestureDetector(
      behavior: HitTestBehavior.deferToChild,
      onHorizontalDragStart: widget.enabled ? _handleStart : null,
      onHorizontalDragUpdate: widget.enabled ? _handleUpdate : null,
      onHorizontalDragEnd: widget.enabled ? _handleEnd : null,
      onHorizontalDragCancel: widget.enabled ? _handleCancel : null,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          PositionedDirectional(
            end: 4,
            top: 0,
            bottom: 0,
            child: IgnorePointer(
              child: Center(
                child: AnimatedOpacity(
                  duration: settleDuration,
                  curve: Curves.easeOut,
                  opacity: (progress * 1.15).clamp(0.0, 1.0).toDouble(),
                  child: AnimatedScale(
                    duration: settleDuration,
                    curve: Curves.easeOutBack,
                    scale: 0.72 + (progress * 0.28),
                    child: Icon(
                      Icons.reply_rounded,
                      size: 21,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ),
          ),
          AnimatedContainer(
            key: const ValueKey<String>('zenora-swipe-to-reply-bubble'),
            duration: settleDuration,
            curve: Curves.easeOutCubic,
            transform: Matrix4.translationValues(
              _dragDistance * directionSign,
              0,
              0,
            ),
            transformAlignment: Alignment.center,
            child: widget.child,
          ),
        ],
      ),
    );
  }
}
