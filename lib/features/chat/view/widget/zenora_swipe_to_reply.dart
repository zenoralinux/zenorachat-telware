import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:telware_cross_platform/core/gestures/zenora_horizontal_gesture_policy.dart';

/// Telegram-style horizontal reply gesture, scoped to the full message row.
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

    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: widget.enabled
          ? <Type, GestureRecognizerFactory>{
              _ZenoraReplyGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<
                      _ZenoraReplyGestureRecognizer>(
                () => _ZenoraReplyGestureRecognizer(isRtl: isRtl),
                (recognizer) {
                  recognizer
                    ..isRtl = isRtl
                    ..onStart = _handleStart
                    ..onUpdate = _handleUpdate
                    ..onEnd = _handleEnd
                    ..onCancel = _handleCancel;
                },
              ),
            }
          : const <Type, GestureRecognizerFactory>{},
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
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: Theme.of(context)
                            .colorScheme
                            .primary
                            .withOpacity(0.14),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Theme.of(context)
                              .colorScheme
                              .primary
                              .withOpacity(0.22),
                        ),
                      ),
                      child: Center(
                        child: Transform.scale(
                          scaleX: isRtl ? -1 : 1,
                          child: Icon(
                            Icons.reply_rounded,
                            size: 19,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ),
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


/// A horizontal recognizer that only accepts the logical Reply direction.
///
/// Rejecting the opposite direction before calling the superclass is
/// important: that pointer is then free for the Route-level Back recognizer.
/// Vertical gestures remain governed by Flutter's normal horizontal-drag
/// slop/axis arbitration and continue to reach the chat ListView.
class _ZenoraReplyGestureRecognizer extends HorizontalDragGestureRecognizer {
  _ZenoraReplyGestureRecognizer({required this.isRtl})
      : super(debugOwner: 'ZenoraSwipeToReply');

  bool isRtl;
  final Map<int, Offset> _pointerDownPositions = <int, Offset>{};

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _pointerDownPositions[event.pointer] = event.position;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) {
      final start = _pointerDownPositions[event.pointer];
      if (start != null) {
        final delta = event.position - start;
        final isHorizontal =
            ZenoraHorizontalGesturePolicy.isHorizontalIntent(delta);
        final isMovingAwayFromReply =
            !ZenoraHorizontalGesturePolicy.isReplyDirection(
          delta,
          isRtl: isRtl,
        );

        // Do not consume a Back-direction drag and then finish as a no-op.
        if (isHorizontal && isMovingAwayFromReply) {
          _pointerDownPositions.remove(event.pointer);
          resolvePointer(event.pointer, GestureDisposition.rejected);
          return;
        }
      }
    }

    super.handleEvent(event);

    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _pointerDownPositions.remove(event.pointer);
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _pointerDownPositions.remove(pointer);
    super.didStopTrackingLastPointer(pointer);
  }

  @override
  void rejectGesture(int pointer) {
    _pointerDownPositions.remove(pointer);
    super.rejectGesture(pointer);
  }

  @override
  void dispose() {
    _pointerDownPositions.clear();
    super.dispose();
  }
}
