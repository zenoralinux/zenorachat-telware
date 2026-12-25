import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/gestures/zenora_horizontal_gesture_policy.dart';

/// Controls where the Telegram-style back gesture can be started.
///
/// [fullScreen] matches Telegram's in-app horizontal back gesture.
/// [edgeOnly] is intended for screens that own horizontal interactions.
/// [disabled] is used by viewers, editors and live activities whose gestures
/// must never be intercepted by navigation.
enum TelegramSwipeBackMode {
  fullScreen,
  edgeOnly,
  disabled,
}

/// A page with an interactive, route-level Telegram-style back transition.
///
/// The previous route is kept mounted but only made visible while the user is
/// actively dragging or while a cancelled drag is settling back. Normal route
/// pushes and pops remain part of the Navigator stack.
class TelegramSwipePage<T> extends Page<T> {
  const TelegramSwipePage({
    required this.child,
    this.swipeBackMode = TelegramSwipeBackMode.fullScreen,
    this.edgeWidth = 28,
    this.popDistanceFraction = 0.33,
    this.popVelocity = 1400,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
  })  : assert(edgeWidth > 0),
        assert(popDistanceFraction > 0 && popDistanceFraction < 1),
        assert(popVelocity > 0);

  final Widget child;
  final TelegramSwipeBackMode swipeBackMode;

  /// Logical pixels measured from the physical back edge.
  final double edgeWidth;

  /// The fraction of the viewport that must be dragged to finish a back.
  final double popDistanceFraction;

  /// Minimum back-direction velocity in logical pixels per second.
  final double popVelocity;

  @override
  Route<T> createRoute(BuildContext context) {
    return _TelegramSwipePageRoute<T>(
      child: child,
      swipeBackMode: swipeBackMode,
      edgeWidth: edgeWidth,
      popDistanceFraction: popDistanceFraction,
      popVelocity: popVelocity,
      settings: this,
    );
  }
}

class _TelegramSwipePageRoute<T> extends PageRoute<T> {
  _TelegramSwipePageRoute({
    required this.child,
    required this.swipeBackMode,
    required this.edgeWidth,
    required this.popDistanceFraction,
    required this.popVelocity,
    super.settings,
  });

  final Widget child;
  final TelegramSwipeBackMode swipeBackMode;
  final double edgeWidth;
  final double popDistanceFraction;
  final double popVelocity;

  AnimationController? _controller;
  bool _keepPreviousVisible = false;
  bool _restoreAfterCancelledGesture = false;
  bool _dragAccepted = false;
  bool _interactiveTransitionInFlight = false;

  bool get _isRtl {
    final nav = navigator;
    return nav != null &&
        Directionality.maybeOf(nav.context) == TextDirection.rtl;
  }

  @override
  bool get opaque => !_keepPreviousVisible;

  @override
  bool get maintainState => true;

  // Interactive drags need live route content, not a frozen transition snapshot.
  @override
  bool get allowSnapshotting => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get fullscreenDialog => false;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 220);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 190);

  @override
  AnimationController createAnimationController() {
    final controller = super.createAnimationController();
    _controller = controller;
    controller.addStatusListener(_handleAnimationStatus);
    return controller;
  }

  void _handleAnimationStatus(AnimationStatus status) {
    if (_restoreAfterCancelledGesture &&
        status == AnimationStatus.completed) {
      _restoreAfterCancelledGesture = false;
      _dragAccepted = false;
      _interactiveTransitionInFlight = false;
      _keepPreviousVisible = false;
      changedInternalState();
    } else if (status == AnimationStatus.dismissed &&
        _interactiveTransitionInFlight) {
      // The interactive pop reached its end; the route is about to be removed.
      _interactiveTransitionInFlight = false;
    }
  }

  double _viewportWidth() {
    final renderObject = navigator?.context.findRenderObject();
    if (renderObject is RenderBox && renderObject.hasSize) {
      return math.max(1.0, renderObject.size.width).toDouble();
    }
    return 1;
  }

  bool _canAcceptPointer(PointerDownEvent event) {
    final controller = _controller;
    final nav = navigator;
    if (swipeBackMode == TelegramSwipeBackMode.disabled ||
        !isCurrent ||
        nav == null ||
        !nav.canPop() ||
        controller == null ||
        controller.status != AnimationStatus.completed ||
        controller.isAnimating ||
        _keepPreviousVisible) {
      return false;
    }

    if (swipeBackMode == TelegramSwipeBackMode.fullScreen) {
      return true;
    }

    final width = _viewportWidth();
    return _isRtl
        ? event.position.dx >= width - edgeWidth
        : event.position.dx <= edgeWidth;
  }

  void _handleDragStart(DragStartDetails details) {
    final controller = _controller;
    if (!_canStartNow || controller == null) return;

    controller.stop(canceled: false);
    // Telegram closes the keyboard as soon as the interactive back begins.
    FocusManager.instance.primaryFocus?.unfocus();
    _dragAccepted = true;
    _interactiveTransitionInFlight = true;
    _restoreAfterCancelledGesture = false;
    _keepPreviousVisible = true;
    changedInternalState();
  }

  bool get _canStartNow =>
      isCurrent &&
      navigator?.canPop() == true &&
      _controller?.status == AnimationStatus.completed &&
      _controller?.isAnimating == false;

  void _handleDragUpdate(DragUpdateDetails details) {
    if (!_dragAccepted) return;
    final controller = _controller;
    if (controller == null) return;

    final direction = _isRtl ? -1.0 : 1.0;
    final delta = details.primaryDelta ?? 0;
    final nextValue = controller.value - (delta * direction / _viewportWidth());
    controller.value = nextValue.clamp(0.0, 1.0).toDouble();
  }

  void _handleDragEnd(DragEndDetails details) {
    if (!_dragAccepted) return;
    _dragAccepted = false;

    final controller = _controller;
    if (controller == null || !isCurrent) {
      _restorePreviousVisibility();
      return;
    }

    final velocity = (details.primaryVelocity ?? 0) * (_isRtl ? -1 : 1);
    final shouldPop = controller.value <= (1 - popDistanceFraction) ||
        velocity >= popVelocity;

    if (shouldPop && navigator?.canPop() == true) {
      final internallyHandled =
          willHandlePopInternally ||
          popDisposition == RoutePopDisposition.doNotPop;
      if (internallyHandled) {
        // A nested PopScope or local-history entry consumes Back before the
        // route itself is removed (for example search/selection in a chat).
        navigator!.maybePop();
        _restoreAfterCancelledGesture = true;
        controller.forward();
      } else {
        // Keep the previous page visible throughout the route's reverse
        // transition. The Navigator removes this route after the animation.
        navigator!.pop();
      }
      return;
    }

    _restoreAfterCancelledGesture = true;
    controller.forward();
  }

  void _handleDragCancel() {
    if (!_dragAccepted) return;
    _dragAccepted = false;
    _restorePreviousVisibility();
  }

  void _restorePreviousVisibility() {
    final controller = _controller;
    if (controller == null || !isCurrent) {
      _keepPreviousVisible = false;
      changedInternalState();
      return;
    }

    _restoreAfterCancelledGesture = true;
    controller.forward();
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: <Type, GestureRecognizerFactory>{
        _TelegramBackGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<
                _TelegramBackGestureRecognizer>(
          () => _TelegramBackGestureRecognizer(
            shouldAcceptPointer: _canAcceptPointer,
            isRtl: _isRtl,
          ),
          (recognizer) {
            recognizer
              ..isRtl = _isRtl
              ..onStart = _handleDragStart
              ..onUpdate = _handleDragUpdate
              ..onEnd = _handleDragEnd
              ..onCancel = _handleDragCancel;
          },
        ),
      },
      child: child,
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // While the finger is down, keep the page exactly under the finger.
    // Easing is applied only to normal pushes/pops and the settle animation.
    final Animation<double> transition = _interactiveTransitionInFlight
        ? animation
        : CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeOutCubic,
          );
    final position = Tween<Offset>(
      begin: const Offset(1, 0),
      end: Offset.zero,
    ).animate(transition);

    return SlideTransition(position: position, child: child);
  }

  @override
  void dispose() {
    _controller?.removeStatusListener(_handleAnimationStatus);
    super.dispose();
  }
}

class _TelegramBackGestureRecognizer extends HorizontalDragGestureRecognizer {
  _TelegramBackGestureRecognizer({
    required this.shouldAcceptPointer,
    required this.isRtl,
  });

  final bool Function(PointerDownEvent event) shouldAcceptPointer;
  bool isRtl;
  final Map<int, Offset> _pointerDownPositions = <int, Offset>{};

  @override
  void addAllowedPointer(PointerDownEvent event) {
    // Reject the pointer before it enters the gesture arena. This is crucial:
    // an edge-only page must not steal an off-edge swipe from an inner
    // PageView, crop canvas, signature pad or other horizontal interaction.
    if (!shouldAcceptPointer(event)) return;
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
        final isMovingAwayFromBack =
            !ZenoraHorizontalGesturePolicy.isBackDirection(
          delta,
          isRtl: isRtl,
        );

        // Back yields immediately to the opposite horizontal direction.
        // Message Reply uses the same policy and yields in the reverse case,
        // so neither recognizer can consume a drag that belongs to the other.
        if (isHorizontal && isMovingAwayFromBack) {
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
    // A scrollable can win the gesture arena while this recognizer is
    // tracking the pointer. Clear it on every tracking end so the next
    // independent gesture starts from clean state.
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
