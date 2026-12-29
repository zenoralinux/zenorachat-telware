import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:hive_flutter/hive_flutter.dart';

class ZenoraThemeTransition {
  const ZenoraThemeTransition({
    required this.image,
    required this.center,
  });

  final ui.Image image;
  final Offset center;
}

/// Owns the persisted theme preference and the app-wide circular theme reveal.
class ZenoraThemeController extends ChangeNotifier {
  ZenoraThemeController._();

  static final ZenoraThemeController instance = ZenoraThemeController._();

  static const String _boxName = 'zenora-theme-preferences';
  static const String _modeKey = 'theme_mode';

  final GlobalKey repaintBoundaryKey = GlobalKey();

  Box<String>? _preferences;
  ThemeMode _themeMode = ThemeMode.dark;
  ZenoraThemeTransition? _transition;
  bool _isChanging = false;

  ThemeMode get themeMode => _themeMode;
  ZenoraThemeTransition? get transition => _transition;

  Future<void> initialize() async {
    _preferences = await Hive.openBox<String>(_boxName);
    final savedMode = _preferences!.get(_modeKey);
    _themeMode = ThemeMode.values.firstWhere(
      (mode) => mode.name == savedMode,
      orElse: () => ThemeMode.dark,
    );
  }

  Future<void> toggleFrom(
    BuildContext sourceContext, {
    Offset? globalPosition,
  }) async {
    if (_isChanging || _transition != null) return;
    final isCurrentlyDark =
        Theme.of(sourceContext).brightness == Brightness.dark;
    await setThemeMode(
      isCurrentlyDark ? ThemeMode.light : ThemeMode.dark,
      sourceContext: sourceContext,
      globalPosition: globalPosition,
    );
  }

  Future<void> setThemeMode(
    ThemeMode mode, {
    BuildContext? sourceContext,
    Offset? globalPosition,
  }) async {
    if (_isChanging || _transition != null || mode == _themeMode) return;
    _isChanging = true;

    ui.Image? oldFrame;
    Offset? revealCenter;
    final reduceMotion =
        sourceContext == null ||
        (MediaQuery.maybeOf(sourceContext)?.disableAnimations ?? false);

    if (!reduceMotion) {
      try {
        if (globalPosition != null) {
          revealCenter = globalPosition;
        } else {
          final sourceObject = sourceContext.findRenderObject();
          if (sourceObject is RenderBox && sourceObject.hasSize) {
            revealCenter =
                sourceObject.localToGlobal(sourceObject.size.center(Offset.zero));
          }
        }

        await WidgetsBinding.instance.endOfFrame;
        final boundaryContext = repaintBoundaryKey.currentContext;
        final renderObject = boundaryContext?.findRenderObject();
        if (renderObject is RenderRepaintBoundary &&
            !renderObject.debugNeedsPaint) {
          oldFrame = await renderObject.toImage(
            pixelRatio: MediaQuery.of(boundaryContext!).devicePixelRatio,
          );
        }
      } catch (error) {
        debugPrint('[Zenora theme] ripple snapshot unavailable: $error');
        oldFrame?.dispose();
        oldFrame = null;
      }
    }

    _themeMode = mode;
    _transition = oldFrame != null && revealCenter != null
        ? ZenoraThemeTransition(image: oldFrame, center: revealCenter)
        : null;
    notifyListeners();

    try {
      await _preferences?.put(_modeKey, mode.name);
    } catch (error) {
      debugPrint('[Zenora theme] preference save failed: $error');
    } finally {
      _isChanging = false;
    }
  }

  void finishTransition(ZenoraThemeTransition transition) {
    if (!identical(_transition, transition)) return;
    _transition = null;
    transition.image.dispose();
    notifyListeners();
  }
}

/// Keeps the previous frame above the new theme and cuts a circular reveal hole
/// from the exact touch point, matching Telegram's Material ripple transition.
class ZenoraThemeReveal extends StatefulWidget {
  const ZenoraThemeReveal({
    required this.transition,
    required this.onFinished,
    super.key,
  });

  final ZenoraThemeTransition transition;
  final VoidCallback onFinished;

  @override
  State<ZenoraThemeReveal> createState() => _ZenoraThemeRevealState();
}

class _ZenoraThemeRevealState extends State<ZenoraThemeReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          widget.onFinished();
        }
      });
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            painter: _ThemeRevealPainter(
              image: widget.transition.image,
              center: widget.transition.center,
              progress: Curves.easeInOutCubic.transform(_controller.value),
            ),
            child: const SizedBox.expand(),
          );
        },
      ),
    );
  }
}

class _ThemeRevealPainter extends CustomPainter {
  const _ThemeRevealPainter({
    required this.image,
    required this.center,
    required this.progress,
  });

  final ui.Image image;
  final Offset center;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final corners = <Offset>[
      Offset.zero,
      Offset(size.width, 0),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ];
    final maxRadius = corners
        .map((corner) => (corner - center).distance)
        .fold<double>(0, (maximum, value) => maximum > value ? maximum : value);
    final revealRadius = maxRadius * progress + 1.0;

    final clip = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: center, radius: revealRadius));

    canvas.save();
    canvas.clipPath(clip, doAntiAlias: true);
    paintImage(
      canvas: canvas,
      rect: Offset.zero & size,
      image: image,
      fit: BoxFit.fill,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ThemeRevealPainter oldDelegate) {
    return oldDelegate.image != image ||
        oldDelegate.center != center ||
        oldDelegate.progress != progress;
  }
}
