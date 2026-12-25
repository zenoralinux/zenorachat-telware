import 'dart:math' as math;

import 'package:flutter/material.dart';

enum ZenoraTelegramMediaActionType { none, download, cancel, play, pause, retry, file, error }

/// Shared Telegram-style Canvas controls. Transfer progress remains separate
/// from the Voice waveform and Video Note playback ring.
class ZenoraTelegramMediaActionIcon extends StatefulWidget {
  const ZenoraTelegramMediaActionIcon({
    super.key,
    required this.icon,
    required this.size,
    this.glyphSize = 24,
    this.showProgress = false,
    this.progress,
    this.strokeWidth = 3,
    this.iconColor = Colors.white,
    this.ringColor = Colors.white,
    this.trackColor = const Color(0x33FFFFFF),
    this.viewerStyle = false,
  });

  final ZenoraTelegramMediaActionType icon;
  final double size, glyphSize, strokeWidth;
  final bool showProgress, viewerStyle;
  final double? progress;
  final Color iconColor, ringColor, trackColor;

  @override
  State<ZenoraTelegramMediaActionIcon> createState() =>
      _ZenoraTelegramMediaActionIconState();
}

class _ZenoraTelegramMediaActionIconState
    extends State<ZenoraTelegramMediaActionIcon>
    with TickerProviderStateMixin {
  late final AnimationController _transition;
  late final AnimationController _rotation;
  late final AnimationController _progressController;
  late ZenoraTelegramMediaActionType _from, _to;
  Animation<double> _progress = const AlwaysStoppedAnimation<double>(0);
  bool _rotating = false;

  @override
  void initState() {
    super.initState();
    _from = _to = widget.icon;
    _transition = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
    _rotation = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.viewerStyle ? 3000 : 2500),
    );
    _progressController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.viewerStyle ? 300 : 200),
    );
    _progress = AlwaysStoppedAnimation<double>((widget.progress ?? 0).clamp(0.0, 1.0).toDouble());
    _syncRotation();
  }

  @override
  void didUpdateWidget(covariant ZenoraTelegramMediaActionIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.icon != widget.icon) {
      _from = oldWidget.icon;
      _to = widget.icon;
      final downloadMorph =
          (_from == ZenoraTelegramMediaActionType.download && _to == ZenoraTelegramMediaActionType.cancel) ||
          (_from == ZenoraTelegramMediaActionType.cancel && _to == ZenoraTelegramMediaActionType.download);
      final playMorph =
          (_from == ZenoraTelegramMediaActionType.play && _to == ZenoraTelegramMediaActionType.pause) ||
          (_from == ZenoraTelegramMediaActionType.pause && _to == ZenoraTelegramMediaActionType.play);
      _transition.duration = Duration(
        milliseconds: widget.viewerStyle
            ? 200
            : downloadMorph
                ? (_to == ZenoraTelegramMediaActionType.cancel ? 400 : 220)
                : playMorph
                    ? 300
                    : 220,
      );
      _transition.forward(from: 0);
    }
    if (oldWidget.progress != widget.progress || oldWidget.viewerStyle != widget.viewerStyle) {
      final current = _progress.value;
      _progress = Tween<double>(
        begin: current,
        end: (widget.progress ?? 0).clamp(0.0, 1.0).toDouble(),
      ).animate(CurvedAnimation(parent: _progressController, curve: Curves.decelerate));
      _progressController.duration = Duration(milliseconds: widget.viewerStyle ? 300 : 200);
      _progressController.forward(from: 0);
    }
    _syncRotation();
  }

  void _syncRotation() {
    final active = widget.showProgress && widget.icon == ZenoraTelegramMediaActionType.cancel;
    if (active && !_rotating) {
      _rotation.duration = Duration(milliseconds: widget.viewerStyle ? 3000 : 2500);
      _rotation.repeat();
      _rotating = true;
    } else if (!active && _rotating) {
      _rotation.stop();
      _rotation.value = 0;
      _rotating = false;
    }
  }

  @override
  void dispose() {
    _transition.dispose();
    _rotation.dispose();
    _progressController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: Listenable.merge(<Listenable>[_transition, _rotation, _progressController]),
          builder: (context, child) => CustomPaint(
            size: Size.square(widget.size),
            painter: _ZenoraTelegramMediaActionPainter(
              from: _from,
              to: _to,
              transition: Curves.decelerate.transform(_transition.value),
              progress: _progress.value,
              rotation: _rotation.value,
              showProgress: widget.showProgress,
              determinate: widget.progress != null,
              glyphSize: widget.glyphSize,
              strokeWidth: widget.strokeWidth,
              iconColor: widget.iconColor,
              ringColor: widget.ringColor,
              trackColor: widget.trackColor,
              viewerStyle: widget.viewerStyle,
            ),
          ),
        ),
      );
}

class _ZenoraTelegramMediaActionPainter extends CustomPainter {
  const _ZenoraTelegramMediaActionPainter({
    required this.from,
    required this.to,
    required this.transition,
    required this.progress,
    required this.rotation,
    required this.showProgress,
    required this.determinate,
    required this.glyphSize,
    required this.strokeWidth,
    required this.iconColor,
    required this.ringColor,
    required this.trackColor,
    required this.viewerStyle,
  });

  final ZenoraTelegramMediaActionType from, to;
  final double transition, progress, rotation, glyphSize, strokeWidth;
  final bool showProgress, determinate, viewerStyle;
  final Color iconColor, ringColor, trackColor;

  static const List<double> _keyTimes = <double>[166, 200, 217, 234, 267, 300, 383];
  static const List<String> _playPauseSvg = <String>[
    'M 34.141 16.042 C 37.384 17.921 40.886 20.001 44.211 21.965 C 46.139 23.104 49.285 24.729 49.586 25.917 C 50.289 28.687 48.484 30 46.274 30 L 6 30.021 C 3.79 30.021 2.075 30.023 2 26.021 L 2.009 3.417 C 2.009 0.417 5.326 -0.58 7.068 0.417 C 10.545 2.406 25.024 10.761 34.141 16.042 Z',
    'M 37.843 17.769 C 41.143 19.508 44.131 21.164 47.429 23.117 C 48.542 23.775 49.623 24.561 49.761 25.993 C 50.074 28.708 48.557 30 46.347 30 L 6 30.012 C 3.79 30.012 2 28.222 2 26.012 L 2.009 4.609 C 2.009 1.626 5.276 0.664 7.074 1.541 C 10.608 3.309 28.488 12.842 37.843 17.769 Z',
    'M 40.644 18.756 C 43.986 20.389 49.867 23.108 49.884 25.534 C 49.897 27.154 49.88 24.441 49.894 26.059 C 49.911 28.733 48.6 30 46.39 30 L 6 30.013 C 3.79 30.013 2 28.223 2 26.013 L 2.008 5.52 C 2.008 2.55 5.237 1.614 7.079 2.401 C 10.656 4 31.106 14.097 40.644 18.756 Z',
    'M 43.782 19.218 C 47.117 20.675 50.075 21.538 50.041 24.796 C 50.022 26.606 50.038 24.309 50.039 26.104 C 50.038 28.736 48.663 30 46.453 30 L 6 29.986 C 3.79 29.986 2 28.196 2 25.986 L 2.008 6.491 C 2.008 3.535 5.196 2.627 7.085 3.316 C 10.708 4.731 33.992 14.944 43.782 19.218 Z',
    'M 47.421 16.941 C 50.544 18.191 50.783 19.91 50.769 22.706 C 50.761 24.484 50.76 23.953 50.79 26.073 C 50.814 27.835 49.334 30 47.124 30 L 5 30.01 C 2.79 30.01 1 28.22 1 26.01 L 1.001 10.823 C 1.001 8.218 3.532 6.895 5.572 7.26 C 7.493 8.01 47.421 16.941 47.421 16.941 Z',
    'M 47.641 17.125 C 50.641 18.207 51.09 19.935 51.078 22.653 C 51.07 24.191 51.062 21.23 51.088 23.063 C 51.109 24.886 49.587 27 47.377 27 L 5 27.009 C 2.79 27.009 1 25.219 1 23.009 L 0.983 11.459 C 0.983 8.908 3.414 7.522 5.476 7.838 C 7.138 8.486 47.641 17.125 47.641 17.125 Z',
    'M 48 7 C 50.21 7 52 8.79 52 11 C 52 19 52 19 52 19 C 52 21.21 50.21 23 48 23 L 4 23 C 1.79 23 0 21.21 0 19 L 0 11 C 0 8.79 1.79 7 4 7 C 48 7 48 7 48 7 Z',
  ];
  static final List<List<_SvgCommand>> _commands = _playPauseSvg.map(_parseSvg).toList();

  static List<_SvgCommand> _parseSvg(String value) {
    final tokens = RegExp(r'[A-Za-z]|-?\d*\.?\d+').allMatches(value).map((m) => m.group(0)!).toList();
    final commands = <_SvgCommand>[];
    for (var i = 0; i < tokens.length;) {
      final type = tokens[i++];
      final count = type == 'M' || type == 'L' ? 2 : type == 'C' ? 6 : 0;
      if (count == 0 || i + count > tokens.length) break;
      final values = <double>[];
      for (var j = 0; j < count; j++) {
        values.add(double.parse(tokens[i++]));
      }
      commands.add(_SvgCommand(type, values));
    }
    return commands;
  }

  Path _telegramPlayPausePath(double ms) {
    var fromIndex = -1;
    var toIndex = -1;
    for (var i = 0; i < _keyTimes.length; i++) {
      if (_keyTimes[i] <= ms && (fromIndex < 0 || _keyTimes[i] > _keyTimes[fromIndex])) fromIndex = i;
      if (_keyTimes[i] >= ms && (toIndex < 0 || _keyTimes[i] < _keyTimes[toIndex])) toIndex = i;
    }
    if (toIndex < 0) toIndex = _keyTimes.length - 1;
    if (fromIndex < 0) fromIndex = toIndex;
    final start = _commands[fromIndex];
    final end = _commands[toIndex];
    final t = fromIndex == toIndex
        ? 1.0
        : ((ms - _keyTimes[fromIndex]) / (_keyTimes[toIndex] - _keyTimes[fromIndex])).clamp(0.0, 1.0).toDouble();
    final path = Path();
    for (var i = 0; i < end.length; i++) {
      final command = end[i];
      final values = <double>[];
      for (var j = 0; j < command.values.length; j++) {
        final v = start.length == end.length
            ? start[i].values[j] + (command.values[j] - start[i].values[j]) * t
            : command.values[j];
        final offset = j.isEven ? -26.0 : -28.0;
        values.add((v + offset) * .293);
      }
      if (command.type == 'M') {
        path.moveTo(values[0], values[1]);
      } else if (command.type == 'L') {
        path.lineTo(values[0], values[1]);
      } else {
        path.cubicTo(values[0], values[1], values[2], values[3], values[4], values[5]);
      }
    }
    path.close();
    return path;
  }

  static double _easeBoth(double value) => Curves.easeInOut.transform(value.clamp(0.0, 1.0).toDouble());

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = Offset(size.width / 2, size.height / 2);
    if (showProgress) _drawProgress(canvas, center, size);
    if (from == to || transition >= 1) {
      _drawIcon(canvas, center, to, 1);
      return;
    }
    final downloadMorph =
        (from == ZenoraTelegramMediaActionType.download && to == ZenoraTelegramMediaActionType.cancel) ||
        (from == ZenoraTelegramMediaActionType.cancel && to == ZenoraTelegramMediaActionType.download);
    final playbackMorph =
        (from == ZenoraTelegramMediaActionType.play && to == ZenoraTelegramMediaActionType.pause) ||
        (from == ZenoraTelegramMediaActionType.pause && to == ZenoraTelegramMediaActionType.play);
    if (downloadMorph && !viewerStyle) {
      _drawDownloadCancelMorph(canvas, center);
    } else if (playbackMorph) {
      _drawPlayPauseMorph(canvas, center, to == ZenoraTelegramMediaActionType.pause ? transition : 1 - transition);
    } else {
      _drawIcon(canvas, center, from, 1 - transition);
      _drawIcon(canvas, center, to, transition);
    }
  }

  void _drawProgress(Canvas canvas, Offset center, Size size) {
    final radius = (math.min(size.width, size.height) / 2 - 4).toDouble();
    if (radius <= 0) return;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final track = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    final ring = Paint()
      ..color = ringColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    if (trackColor.alpha > 0) canvas.drawArc(rect, 0, math.pi * 2, false, track);
    final sweep = determinate ? math.max(4.0, 360 * progress.clamp(0.0, 1.0)).toDouble() : 86.0;
    final startAngleDegrees = (viewerStyle ? -90.0 : 112.0) + rotation * 360.0;
    canvas.drawArc(
      rect,
      startAngleDegrees * math.pi / 180,
      sweep * math.pi / 180,
      false,
      ring,
    );
  }

  void _drawDownloadCancelMorph(Canvas canvas, Offset center) {
    final t = transition.clamp(0.0, 1.0).toDouble();
    final unit = glyphSize / 28;
    final paint = Paint()
      ..color = iconColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    void drawArrow({
      required double y1,
      required double y2,
      required double x1,
      required double x2,
      required double y3,
      required double alpha,
    }) {
      if (alpha <= 0) return;
      paint.color = iconColor.withOpacity(alpha.clamp(0.0, 1.0).toDouble());
      canvas.drawLine(
        Offset(center.dx, center.dy + y1 * unit),
        Offset(center.dx, center.dy + y2 * unit),
        paint,
      );
      if (x1 != 0 || x2 != 0) {
        canvas.drawLine(
          Offset(center.dx + x1 * unit, center.dy + y3 * unit),
          Offset(center.dx, center.dy + y2 * unit),
          paint,
        );
        canvas.drawLine(
          Offset(center.dx + x2 * unit, center.dy + y3 * unit),
          Offset(center.dx, center.dy + y2 * unit),
          paint,
        );
      }
    }

    void drawCancel({
      required double extent,
      required double alpha,
      required double rotationDegrees,
    }) {
      if (extent <= 0 || alpha <= 0) return;
      paint.color = iconColor.withOpacity(alpha.clamp(0.0, 1.0).toDouble());
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(rotationDegrees * math.pi / 180);
      canvas.scale(unit, unit);
      final d = 7 * extent;
      canvas.drawLine(Offset(-d, -d), Offset(d, d), paint);
      canvas.drawLine(Offset(d, -d), Offset(-d, d), paint);
      canvas.restore();
    }

    if (from == ZenoraTelegramMediaActionType.download) {
      // Telegram's 50% arrow-collapse stage.
      if (t <= .5) {
        final currentProgress = t / .5;
        final backProgress = 1 - currentProgress;
        final y1 = -9.0 + 10.0 * currentProgress;
        final y2 = 9.0 + 3.0 * currentProgress;
        final x1 = -8.0 * backProgress;
        final x2 = 8.0 * backProgress;
        final y3 = y2 - 8.0 * backProgress;
        drawArrow(
          y1: y1,
          y2: y2,
          x1: x1,
          x2: x2,
          y3: y3,
          alpha: 1,
        );
        return;
      }

      // Telegram's 20% shaft-collapse + 30% cancel-morph stages.
      final progress = t - .5;
      final stageProgress = progress / (.2 + .3);
      final shaftProgress;
      final cancelProgress;
      if (progress > .2) {
        shaftProgress = 1.0;
        cancelProgress = ((progress - .2) / .3).clamp(0.0, 1.0).toDouble();
      } else {
        shaftProgress = (progress / .2).clamp(0.0, 1.0).toDouble();
        cancelProgress = 0.0;
      }
      final y1 = 1.0 + 11.0 * shaftProgress;
      drawArrow(
        y1: y1,
        y2: 12,
        x1: 0,
        x2: 0,
        y3: 12,
        alpha: 1,
      );

      final arcRect = Rect.fromLTRB(
        center.dx - 13.0 * unit,
        center.dy + (12.0 - 13.0 / 2) * unit,
        center.dx,
        center.dy + (12.0 + 13.0 / 2) * unit,
      );
      final arcStart = 100.0 * cancelProgress;
      final arcSweep = 104.0 * stageProgress - arcStart;
      if (arcSweep > 0) {
        canvas.drawArc(
          arcRect,
          arcStart * math.pi / 180,
          arcSweep * math.pi / 180,
          false,
          paint,
        );
      }
      if (cancelProgress > 0) {
        drawCancel(
          extent: cancelProgress,
          alpha: cancelProgress,
          rotationDegrees: -45.0 * (1.0 - cancelProgress),
        );
      }
      return;
    }

    // Reverse transition (Cancel -> Download): the X contracts during the
    // first half while the original arrow geometry expands over the full
    // transition, matching MediaActionDrawable's inverse path.
    final backProgress = (1 - (t / .5).clamp(0.0, 1.0)).toDouble();
    drawCancel(
      extent: backProgress,
      alpha: backProgress,
      rotationDegrees: 0,
    );
    final currentProgress = 1 - t;
    final y1 = -9.0 + 21.0 * currentProgress;
    final y2 = 9.0 + 3.0 * currentProgress;
    final x1 = -8.0 * t;
    final x2 = 8.0 * t;
    final y3 = y2 - 8.0 * t;
    drawArrow(
      y1: y1,
      y2: y2,
      x1: x1,
      x2: x2,
      y3: y3,
      alpha: (t / .5).clamp(0.0, 1.0).toDouble(),
    );
  }

  void _drawIcon(Canvas canvas, Offset center, ZenoraTelegramMediaActionType icon, double alpha) {
    if (alpha <= 0 || icon == ZenoraTelegramMediaActionType.none) return;
    switch (icon) {
      case ZenoraTelegramMediaActionType.download:
        _drawDownload(canvas, center, 1, alpha);
        break;
      case ZenoraTelegramMediaActionType.cancel:
        _drawCancel(canvas, center, alpha, 0, 1);
        break;
      case ZenoraTelegramMediaActionType.play:
        _drawPlayPauseMorph(canvas, center, 0, alpha: alpha);
        break;
      case ZenoraTelegramMediaActionType.pause:
        _drawPlayPauseMorph(canvas, center, 1, alpha: alpha);
        break;
      case ZenoraTelegramMediaActionType.retry:
        _drawRetry(canvas, center, alpha);
        break;
      case ZenoraTelegramMediaActionType.file:
        _drawFile(canvas, center, alpha);
        break;
      case ZenoraTelegramMediaActionType.error:
        _drawError(canvas, center, alpha);
        break;
      case ZenoraTelegramMediaActionType.none:
        break;
    }
  }

  void _drawDownload(Canvas canvas, Offset center, double scale, double alpha) {
    if (scale <= 0 || alpha <= 0) return;
    final paint = Paint()
      ..color = iconColor.withOpacity(alpha.clamp(0.0, 1.0).toDouble())
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    final unit = glyphSize / 28;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(unit * scale, unit * scale);
    canvas.drawLine(const Offset(0, -9), const Offset(0, 9), paint);
    canvas.drawLine(const Offset(-8, 1), const Offset(0, 9), paint);
    canvas.drawLine(const Offset(8, 1), const Offset(0, 9), paint);
    canvas.restore();
  }

  void _drawCancel(Canvas canvas, Offset center, double alpha, double rotationDegrees, double scale) {
    if (scale <= 0 || alpha <= 0) return;
    final paint = Paint()
      ..color = iconColor.withOpacity(alpha.clamp(0.0, 1.0).toDouble())
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    final unit = glyphSize / 28;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(rotationDegrees * math.pi / 180);
    canvas.scale(unit * scale, unit * scale);
    const d = 7.0;
    canvas.drawLine(const Offset(-d, -d), const Offset(d, d), paint);
    canvas.drawLine(const Offset(d, -d), const Offset(-d, d), paint);
    canvas.restore();
  }

  void _drawPlayPauseMorph(Canvas canvas, Offset center, double value, {double alpha = 1}) {
    final p = value.clamp(0.0, 1.0).toDouble();
    final ms = 500 * p;
    var rotationDegrees = 0.0;
    if (viewerStyle) {
      if (ms < 100) {
        rotationDegrees = -5 * _easeBoth(ms / 100);
      } else if (ms < 484) {
        rotationDegrees = -5 + 95 * _easeBoth((ms - 100) / 384);
      } else {
        rotationDegrees = 90;
      }
    } else if (from == ZenoraTelegramMediaActionType.play && to == ZenoraTelegramMediaActionType.pause) {
      if (ms < 384) {
        rotationDegrees = 95 * _easeBoth(ms / 384);
      } else if (ms < 484) {
        rotationDegrees = 95 - 5 * _easeBoth((ms - 384) / 100);
      } else {
        rotationDegrees = 90;
      }
    } else if (from == ZenoraTelegramMediaActionType.pause && to == ZenoraTelegramMediaActionType.play) {
      if (ms < 100) {
        rotationDegrees = -5 * _easeBoth(ms / 100);
      } else if (ms < 484) {
        rotationDegrees = -5 + 95 * _easeBoth((ms - 100) / 384);
      } else {
        rotationDegrees = 90;
      }
    } else if (p >= 1 && to == ZenoraTelegramMediaActionType.pause) {
      rotationDegrees = 90;
    }
    final pathTime = !viewerStyle &&
            from == ZenoraTelegramMediaActionType.play &&
            to == ZenoraTelegramMediaActionType.pause
        ? ms + 100
        : ms;
    final path = _telegramPlayPausePath(pathTime);
    final paint = Paint()
      ..color = iconColor.withOpacity(alpha.clamp(0.0, 1.0).toDouble())
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    final unit = glyphSize / 28;
    canvas.save();
    canvas.translate(center.dx + (1 - p), center.dy);
    canvas.rotate(rotationDegrees * math.pi / 180);
    canvas.scale(1.45 * unit, 1.5 * unit);
    canvas.drawPath(path, paint);
    canvas.scale(1, -1);
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  void _drawRetry(Canvas canvas, Offset center, double alpha) {
    final unit = glyphSize / 28;
    final paint = Paint()
      ..color = iconColor.withOpacity(alpha.clamp(0.0, 1.0).toDouble())
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(unit, unit);
    canvas.drawArc(Rect.fromCircle(center: Offset.zero, radius: 7), -math.pi * .78, math.pi * 1.48, false, paint);
    canvas.drawLine(const Offset(1, -8), const Offset(8, -8), paint);
    canvas.drawLine(const Offset(8, -8), const Offset(7, -1), paint);
    canvas.restore();
  }

  void _drawError(Canvas canvas, Offset center, double alpha) {
    final unit = glyphSize / 28;
    final background = Paint()
      ..color = Colors.redAccent.withOpacity(alpha.clamp(0.0, 1.0).toDouble())
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    final foreground = Paint()
      ..color = Colors.white.withOpacity(alpha.clamp(0.0, 1.0).toDouble())
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.7, strokeWidth * 0.9).toDouble()
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(unit, unit);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(-9, -9, 9, 9),
        const Radius.circular(3),
      ),
      background,
    );
    canvas.drawLine(const Offset(0, -4.5), const Offset(0, 2), foreground);
    canvas.drawCircle(
      const Offset(0, 5),
      0.9,
      Paint()
        ..color = Colors.white.withOpacity(alpha.clamp(0.0, 1.0).toDouble())
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
    canvas.restore();
  }

  void _drawFile(Canvas canvas, Offset center, double alpha) {
    final unit = glyphSize / 28;
    final paint = Paint()
      ..color = iconColor.withOpacity(alpha.clamp(0.0, 1.0).toDouble())
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(unit, unit);
    final path = Path()
      ..moveTo(-5, -9)
      ..lineTo(2, -9)
      ..lineTo(6, -5)
      ..lineTo(6, 9)
      ..lineTo(-5, 9)
      ..close()
      ..moveTo(2, -9)
      ..lineTo(2, -5)
      ..lineTo(6, -5);
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ZenoraTelegramMediaActionPainter old) =>
      old.from != from || old.to != to || old.transition != transition ||
      old.progress != progress || old.rotation != rotation || old.showProgress != showProgress ||
      old.determinate != determinate || old.glyphSize != glyphSize ||
      old.strokeWidth != strokeWidth || old.iconColor != iconColor ||
      old.ringColor != ringColor || old.trackColor != trackColor || old.viewerStyle != viewerStyle;
}

class _SvgCommand {
  const _SvgCommand(this.type, this.values);
  final String type;
  final List<double> values;
}
