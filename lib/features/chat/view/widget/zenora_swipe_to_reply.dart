import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:telware_cross_platform/core/gestures/zenora_horizontal_gesture_policy.dart';

/// Backward-compatible wrapper for a standalone reply surface.
///
/// Chat message rows use [ZenoraSwipeToReplyRegion] directly so the gesture
/// also works on the empty part of the row while the bubble alone moves.
class ZenoraSwipeToReply extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return ZenoraSwipeToReplyRegion(
      onReply: onReply,
      enabled: enabled,
      triggerDistance: triggerDistance,
      velocityThreshold: velocityThreshold,
      child: ZenoraSwipeToReplyBubble(child: child),
    );
  }
}

/// Owns the logical Reply gesture for a complete chat-message row.
class ZenoraSwipeToReplyRegion extends StatefulWidget {
  const ZenoraSwipeToReplyRegion({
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
  State<ZenoraSwipeToReplyRegion> createState() =>
      _ZenoraSwipeToReplyRegionState();
}

class _ZenoraSwipeToReplyRegionState extends State<ZenoraSwipeToReplyRegion> {
  final _ZenoraSwipeToReplyController _controller =
      _ZenoraSwipeToReplyController();

  double get _replyDirectionSign =>
      Directionality.of(context) == TextDirection.rtl ? 1 : -1;

  void _handleStart(DragStartDetails details) {
    if (!widget.enabled) return;
    _controller.begin();
  }

  void _handleUpdate(DragUpdateDetails details) {
    if (!_controller.isDragging || !widget.enabled) return;
    final towardReply = details.delta.dx * _replyDirectionSign;
    _controller.update(
      (_controller.dragDistance + towardReply)
          .clamp(0.0, widget.triggerDistance + 18)
          .toDouble(),
    );
  }

  void _handleEnd(DragEndDetails details) {
    if (!_controller.isDragging) return;
    final velocity = (details.primaryVelocity ?? 0) * _replyDirectionSign;
    final shouldReply = _controller.dragDistance >= widget.triggerDistance ||
        (_controller.dragDistance >= 20 &&
            velocity >= widget.velocityThreshold);
    _controller.reset();
    if (shouldReply) {
      unawaited(HapticFeedback.selectionClick());
      widget.onReply();
    }
  }

  void _handleCancel() {
    if (_controller.isDragging) _controller.reset();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return _ZenoraSwipeToReplyScope(
      controller: _controller,
      child: RawGestureDetector(
        // The row is full-width and opaque, so a drag that starts beside the
        // bubble is still recognized. Child controls retain gesture priority.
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
            widget.child,
            PositionedDirectional(
              end: 4,
              top: 0,
              bottom: 0,
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) {
                    final progress = (_controller.dragDistance /
                            widget.triggerDistance)
                        .clamp(0.0, 1.0)
                        .toDouble();
                    final settleDuration = _controller.isDragging
                        ? Duration.zero
                        : const Duration(milliseconds: 180);
                    return Center(
                      child: AnimatedOpacity(
                        duration: settleDuration,
                        curve: Curves.easeOut,
                        opacity:
                            (progress * 1.15).clamp(0.0, 1.0).toDouble(),
                        child: AnimatedScale(
                          duration: settleDuration,
                          curve: Curves.easeOutBack,
                          scale: 0.72 + (progress * 0.28),
                          child: SizedBox(
                            width: 34,
                            height: 34,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                const DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Color(0xFF3390EC),
                                    shape: BoxShape.circle,
                                  ),
                                  child: SizedBox.expand(),
                                ),
                                const Icon(
                                  Icons.reply_rounded,
                                  size: 19,
                                  color: Colors.white,
                                ),
                                if (progress > 0.02)
                                  SizedBox(
                                    width: 34,
                                    height: 34,
                                    child: CircularProgressIndicator(
                                      value: progress,
                                      strokeWidth: 1.8,
                                      color: Colors.white,
                                      backgroundColor: Colors.white24,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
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
}

/// Applies the drag translation to the bubble only. Sender avatars and the
/// remaining row width stay stationary, matching Telegram's message behavior.
class ZenoraSwipeToReplyBubble extends StatelessWidget {
  const ZenoraSwipeToReplyBubble({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final controller = _ZenoraSwipeToReplyScope.maybeOf(context);
    if (controller == null) return child;
    final directionSign =
        Directionality.of(context) == TextDirection.rtl ? 1.0 : -1.0;
    return AnimatedBuilder(
      animation: controller,
      child: child,
      builder: (context, animatedChild) {
        return AnimatedContainer(
          key: const ValueKey<String>('zenora-swipe-to-reply-bubble'),
          duration: controller.isDragging
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(
            controller.dragDistance * directionSign,
            0,
            0,
          ),
          transformAlignment: Alignment.center,
          child: animatedChild,
        );
      },
    );
  }
}

class _ZenoraSwipeToReplyController extends ChangeNotifier {
  double dragDistance = 0;
  bool isDragging = false;

  void begin() {
    dragDistance = 0;
    isDragging = true;
    notifyListeners();
  }

  void update(double distance) {
    dragDistance = distance;
    notifyListeners();
  }

  void reset() {
    dragDistance = 0;
    isDragging = false;
    notifyListeners();
  }
}

class _ZenoraSwipeToReplyScope extends InheritedWidget {
  const _ZenoraSwipeToReplyScope({
    required this.controller,
    required super.child,
  });

  final _ZenoraSwipeToReplyController controller;

  static _ZenoraSwipeToReplyController? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_ZenoraSwipeToReplyScope>()
        ?.controller;
  }

  @override
  bool updateShouldNotify(_ZenoraSwipeToReplyScope oldWidget) =>
      !identical(controller, oldWidget.controller);
}

/// Accepts only the logical Reply direction. Back-direction drags are rejected
/// before arena acceptance, leaving the route-level Back gesture untouched.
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
