import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Page used by ordinary Telware routes that support Telegram-style swipe-back.
///
/// The page keeps the existing screen widget unchanged. Only the route's
/// transition and back-gesture arbitration are customized.
class ZenoraSwipeBackPage<T> extends Page<T> {
  const ZenoraSwipeBackPage({
    required this.child,
    this.swipeBackEnabled = true,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
    super.canPop,
    super.onPopInvoked,
  });

  final Widget child;
  final bool swipeBackEnabled;

  @override
  Route<T> createRoute(BuildContext context) {
    return _ZenoraSwipeBackRoute<T>(page: this);
  }
}

class _ZenoraSwipeBackRoute<T> extends PageRoute<T> {
  _ZenoraSwipeBackRoute({required this.page}) : super(settings: page);

  final ZenoraSwipeBackPage<T> page;
  bool _userGestureInProgress = false;

  bool get _canStartSwipeBack {
    final currentNavigator = navigator;
    final currentAnimation = animation;
    final currentSecondaryAnimation = secondaryAnimation;

    return page.swipeBackEnabled &&
        currentNavigator != null &&
        currentNavigator.mounted &&
        !isFirst &&
        isCurrent &&
        currentAnimation != null &&
        currentAnimation.status == AnimationStatus.completed &&
        currentSecondaryAnimation != null &&
        currentSecondaryAnimation.status == AnimationStatus.dismissed &&
        !currentNavigator.userGestureInProgress &&
        !_userGestureInProgress &&
        popDisposition == RoutePopDisposition.pop;
  }

  @override
  Duration get transitionDuration => const Duration(milliseconds: 270);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 230);

  @override
  bool get maintainState => true;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get barrierDismissible => false;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return page.child;
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final currentController = controller;
    if (currentController == null) return child;

    return _ZenoraSwipeBackTransition(
      child: child,
      controller: currentController,
      secondaryAnimation: secondaryAnimation,
      canStartSwipeBack: () => _canStartSwipeBack,
      onStart: _beginUserGesture,
      onUpdate: _updateUserGesture,
      onEnd: _endUserGesture,
      onCancel: _cancelUserGesture,
    );
  }

  void _beginUserGesture() {
    if (!_canStartSwipeBack) return;
    final currentNavigator = navigator;
    if (currentNavigator == null) return;

    _userGestureInProgress = true;
    currentNavigator.didStartUserGesture();
  }

  void _updateUserGesture(double deltaX, double width) {
    if (!_userGestureInProgress || !isCurrent || width <= 0) return;
    final currentController = controller;
    if (currentController == null) return;

    currentController.value =
        (currentController.value - deltaX / width).clamp(0.0, 1.0);
  }

  void _endUserGesture(double velocityX, double width) {
    if (!_userGestureInProgress) return;

    final currentNavigator = navigator;
    final currentController = controller;
    if (currentNavigator == null || currentController == null) {
      _stopUserGesture();
      return;
    }

    final normalizedVelocity = width > 0 ? velocityX / width : 0.0;
    final canPopNow = isCurrent && popDisposition == RoutePopDisposition.pop;
    final shouldPop = canPopNow &&
        (normalizedVelocity > 1.05 ||
            (normalizedVelocity >= -1.05 && currentController.value <= 0.5));

    if (shouldPop) {
      currentNavigator.pop();
      if (currentController.isAnimating) {
        final durationMs =
            (230 * currentController.value).round().clamp(70, 230);
        currentController.animateBack(
          0.0,
          duration: Duration(milliseconds: durationMs),
          curve: Curves.easeOutCubic,
        );
      }
    } else {
      final durationMs =
          (230 * (1.0 - currentController.value)).round().clamp(70, 230);
      currentController.animateTo(
        1.0,
        duration: Duration(milliseconds: durationMs),
        curve: Curves.easeOutCubic,
      );
    }

    _stopUserGestureWhenSettled(currentController, currentNavigator);
  }

  void _cancelUserGesture() {
    if (!_userGestureInProgress) return;

    final currentNavigator = navigator;
    final currentController = controller;
    if (currentController == null || currentNavigator == null) {
      _stopUserGesture();
      return;
    }

    final durationMs =
        (230 * (1.0 - currentController.value)).round().clamp(70, 230);
    currentController.animateTo(
      1.0,
      duration: Duration(milliseconds: durationMs),
      curve: Curves.easeOutCubic,
    );
    _stopUserGestureWhenSettled(currentController, currentNavigator);
  }

  void _stopUserGestureWhenSettled(
    AnimationController currentController,
    NavigatorState currentNavigator,
  ) {
    void listener(AnimationStatus status) {
      if (status != AnimationStatus.completed &&
          status != AnimationStatus.dismissed) {
        return;
      }
      currentController.removeStatusListener(listener);
      if (currentNavigator.mounted) {
        _stopUserGesture();
      } else {
        _userGestureInProgress = false;
      }
    }

    if (currentController.isAnimating) {
      currentController.addStatusListener(listener);
    } else if (currentNavigator.mounted) {
      _stopUserGesture();
    } else {
      _userGestureInProgress = false;
    }
  }

  void _stopUserGesture() {
    if (!_userGestureInProgress) return;
    _userGestureInProgress = false;
    navigator?.didStopUserGesture();
  }
}

class _ZenoraSwipeBackTransition extends StatefulWidget {
  const _ZenoraSwipeBackTransition({
    required this.child,
    required this.controller,
    required this.secondaryAnimation,
    required this.canStartSwipeBack,
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
    required this.onCancel,
  });

  final Widget child;
  final AnimationController controller;
  final Animation<double> secondaryAnimation;
  final bool Function() canStartSwipeBack;
  final VoidCallback onStart;
  final void Function(double deltaX, double width) onUpdate;
  final void Function(double velocityX, double width) onEnd;
  final VoidCallback onCancel;

  @override
  State<_ZenoraSwipeBackTransition> createState() =>
      _ZenoraSwipeBackTransitionState();
}

class _ZenoraSwipeBackTransitionState
    extends State<_ZenoraSwipeBackTransition> {
  final GlobalKey _pageContentKey = GlobalKey();
  late final CurvedAnimation _primaryCurve;
  late CurvedAnimation _secondaryCurve;
  late final _RightwardDragGestureRecognizer _recognizer;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _primaryCurve = CurvedAnimation(
      parent: widget.controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _secondaryCurve = CurvedAnimation(
      parent: widget.secondaryAnimation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _recognizer = _RightwardDragGestureRecognizer(debugOwner: this)
      ..onStart = _handleDragStart
      ..onUpdate = _handleDragUpdate
      ..onEnd = _handleDragEnd
      ..onCancel = _handleDragCancel;
  }

  @override
  void didUpdateWidget(covariant _ZenoraSwipeBackTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.secondaryAnimation != widget.secondaryAnimation) {
      _secondaryCurve.dispose();
      _secondaryCurve = CurvedAnimation(
        parent: widget.secondaryAnimation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
    }
  }

  @override
  void dispose() {
    _recognizer.dispose();
    _primaryCurve.dispose();
    _secondaryCurve.dispose();
    super.dispose();
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (_dragging ||
        !_recognizer.canTrackPointer ||
        !widget.canStartSwipeBack() ||
        MediaQuery.viewInsetsOf(context).bottom > 0 ||
        _isInsideControlThatOwnsHorizontalDrag(event.position) ||
        _hasHorizontalScrollableThatCanMoveRight(event.position)) {
      return;
    }

    _recognizer.addPointer(event);
  }

  void _handleDragStart(double initialDeltaX) {
    if (!mounted || !widget.canStartSwipeBack()) {
      _recognizer.cancelTracking();
      return;
    }

    setState(() => _dragging = true);
    widget.onStart();
    widget.onUpdate(initialDeltaX, _pageWidth);
  }

  void _handleDragUpdate(double deltaX) {
    if (!mounted || !_dragging) return;
    widget.onUpdate(deltaX, _pageWidth);
  }

  void _handleDragEnd(double velocityX) {
    if (!mounted || !_dragging) return;
    widget.onEnd(velocityX, _pageWidth);
    _waitForTransitionToSettle();
  }

  void _handleDragCancel() {
    if (!mounted || !_dragging) return;
    widget.onCancel();
    _waitForTransitionToSettle();
  }

  void _waitForTransitionToSettle() {
    void listener(AnimationStatus status) {
      if (status != AnimationStatus.completed &&
          status != AnimationStatus.dismissed) {
        return;
      }
      widget.controller.removeStatusListener(listener);
      if (mounted && _dragging) setState(() => _dragging = false);
    }

    if (widget.controller.isAnimating) {
      widget.controller.addStatusListener(listener);
    } else if (_dragging) {
      setState(() => _dragging = false);
    }
  }

  double get _pageWidth {
    final renderObject = _pageContentKey.currentContext?.findRenderObject();
    if (renderObject is RenderBox && renderObject.hasSize) {
      return renderObject.size.width;
    }
    return MediaQuery.sizeOf(context).width;
  }

  bool _isInsideControlThatOwnsHorizontalDrag(Offset globalPosition) {
    final root = _pageContentKey.currentContext;
    if (root is! Element) return false;

    var blocked = false;
    void visit(Element element) {
      if (blocked) return;

      final widget = element.widget;
      final ownsHorizontalGesture = widget is GestureDetector &&
          (widget.onHorizontalDragStart != null ||
              widget.onHorizontalDragUpdate != null ||
              widget.onHorizontalDragEnd != null ||
              widget.onHorizontalDragCancel != null ||
              widget.onPanStart != null ||
              widget.onPanUpdate != null ||
              widget.onPanEnd != null ||
              widget.onPanCancel != null ||
              widget.onScaleStart != null ||
              widget.onScaleUpdate != null ||
              widget.onScaleEnd != null);

      if (widget is EditableText ||
          widget is Slider ||
          widget is RangeSlider ||
          widget is ReorderableListView ||
          widget is Dismissible ||
          ownsHorizontalGesture) {
        final renderObject = element.renderObject;
        if (renderObject is RenderBox &&
            renderObject.attached &&
            renderObject.hasSize) {
          final local = renderObject.globalToLocal(globalPosition);
          if ((Offset.zero & renderObject.size).contains(local)) {
            blocked = true;
            return;
          }
        }
      }

      element.visitChildElements(visit);
    }

    root.visitChildElements(visit);
    return blocked;
  }

  bool _hasHorizontalScrollableThatCanMoveRight(Offset globalPosition) {
    final root = _pageContentKey.currentContext;
    if (root is! Element) return false;

    var canConsume = false;
    void visit(Element element) {
      if (canConsume) return;

      if (element is StatefulElement && element.state is ScrollableState) {
        final scrollable = element.state as ScrollableState;
        final renderObject = scrollable.context.findRenderObject();
        if (renderObject is RenderBox &&
            renderObject.attached &&
            renderObject.hasSize) {
          final local = renderObject.globalToLocal(globalPosition);
          if ((Offset.zero & renderObject.size).contains(local)) {
            final position = scrollable.position;
            if (position.physics.shouldAcceptUserOffset(position)) {
              // A rightward finger drag increases the offset on a normal
              // horizontal axis and decreases it on a reversed (RTL) axis.
              canConsume = switch (position.axisDirection) {
                AxisDirection.right => position.extentBefore > 0.5,
                AxisDirection.left => position.extentAfter > 0.5,
                AxisDirection.up || AxisDirection.down => false,
              };
            }
          }
        }
      }

      element.visitChildElements(visit);
    }

    root.visitChildElements(visit);
    return canConsume;
  }

  @override
  Widget build(BuildContext context) {
    final isSystemBackGesture =
        Navigator.of(context).userGestureInProgress && !_dragging;
    final useLinearProgress = _dragging || isSystemBackGesture;
    final Animation<double> primary =
        useLinearProgress ? widget.controller.view : _primaryCurve;
    final Animation<double> secondary =
        isSystemBackGesture ? widget.secondaryAnimation : _secondaryCurve;
    final position = Tween<Offset>(
      begin: const Offset(1, 0),
      end: Offset.zero,
    ).animate(primary);
    final previousPosition = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(-0.08, 0),
    ).animate(secondary);

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handlePointerDown,
      child: SlideTransition(
        position: previousPosition,
        transformHitTests: false,
        child: SlideTransition(
          position: position,
          transformHitTests: false,
          child: KeyedSubtree(
            key: _pageContentKey,
            child: Stack(
              fit: StackFit.expand,
              children: [
                widget.child,
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: 14,
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: primary,
                      builder: (context, _) => Opacity(
                        opacity: ((1.0 - primary.value) * 0.9).clamp(0.0, 0.9),
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                              colors: [
                                Color(0x26000000),
                                Color(0x00000000),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Recognizes a deliberate rightward drag only.
///
/// A normal HorizontalDragGestureRecognizer also accepts leftward drags and can
/// steal them from PageView/TabBarView. This recognizer rejects left and
/// vertical movement before claiming the gesture arena.
class _RightwardDragGestureRecognizer extends OneSequenceGestureRecognizer {
  _RightwardDragGestureRecognizer({super.debugOwner});

  void Function(double initialDeltaX)? onStart;
  void Function(double deltaX)? onUpdate;
  void Function(double velocityX)? onEnd;
  VoidCallback? onCancel;

  int? _pointer;
  Offset _initialPosition = Offset.zero;
  Offset _lastPosition = Offset.zero;
  VelocityTracker? _velocityTracker;
  bool _accepted = false;

  bool get canTrackPointer => _pointer == null;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_pointer != null) {
      resolvePointer(event.pointer, GestureDisposition.rejected);
      return;
    }

    _pointer = event.pointer;
    _initialPosition = event.position;
    _lastPosition = event.position;
    _accepted = false;
    _velocityTracker = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.position);
    startTrackingPointer(event.pointer, event.transform);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _pointer) return;

    if (event is PointerMoveEvent) {
      _velocityTracker?.addPosition(event.timeStamp, event.position);
      final totalDelta = event.position - _initialPosition;

      if (!_accepted) {
        final dx = totalDelta.dx;
        final dy = totalDelta.dy.abs();
        if (dx.abs() > kTouchSlop || dy > kTouchSlop) {
          if (dx > kTouchSlop && dx > dy * 1.2) {
            _lastPosition = event.position;
            resolve(GestureDisposition.accepted);
            return;
          }
          if (dx < -kTouchSlop || dy > dx.abs() * 1.2) {
            resolve(GestureDisposition.rejected);
            return;
          }
        }
      } else {
        final deltaX = event.position.dx - _lastPosition.dx;
        if (deltaX != 0) onUpdate?.call(deltaX);
      }
      _lastPosition = event.position;
      return;
    }

    if (event is PointerUpEvent) {
      _velocityTracker?.addPosition(event.timeStamp, event.position);
      if (_accepted) {
        final velocity =
            _velocityTracker?.getVelocity().pixelsPerSecond.dx ?? 0.0;
        onEnd?.call(velocity);
      } else {
        resolve(GestureDisposition.rejected);
      }
      stopTrackingPointer(event.pointer);
      return;
    }

    if (event is PointerCancelEvent) {
      if (_accepted) {
        _accepted = false;
        onCancel?.call();
      }
      resolve(GestureDisposition.rejected);
      stopTrackingPointer(event.pointer);
    }
  }

  @override
  void acceptGesture(int pointer) {
    super.acceptGesture(pointer);
    if (pointer != _pointer || _accepted) return;

    _accepted = true;
    final deltaX = _lastPosition.dx - _initialPosition.dx;
    onStart?.call(deltaX);
  }

  @override
  void rejectGesture(int pointer) {
    super.rejectGesture(pointer);
    if (pointer == _pointer && _accepted) {
      onCancel?.call();
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _pointer = null;
    _velocityTracker = null;
    _accepted = false;
    _initialPosition = Offset.zero;
    _lastPosition = Offset.zero;
  }

  void cancelTracking() {
    final pointer = _pointer;
    if (pointer == null) return;
    resolve(GestureDisposition.rejected);
    stopTrackingPointer(pointer);
  }

  @override
  String get debugDescription => 'rightward swipe back';
}
