import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

class VoiceTrimEditor extends StatefulWidget {
  const VoiceTrimEditor({
    super.key,
    required this.filePath,
    required this.waveform,
    required this.durationMilliseconds,
    required this.startMilliseconds,
    required this.endMilliseconds,
    required this.onRangeChanged,
    required this.onDiscard,
    required this.onSend,
    this.isSending = false,
    this.waveformLoading = false,
  });

  final String filePath;
  final List<double> waveform;
  final int durationMilliseconds;
  final int startMilliseconds;
  final int endMilliseconds;
  final ValueChanged<RangeValues> onRangeChanged;
  final VoidCallback onDiscard;
  final VoidCallback onSend;
  final bool isSending;
  final bool waveformLoading;

  @override
  State<VoiceTrimEditor> createState() => _VoiceTrimEditorState();
}

class _VoiceTrimEditorState extends State<VoiceTrimEditor> {
  late final AudioPlayer _previewPlayer;
  StreamSubscription<Duration>? _positionSubscription;
  Future<void> _prepareQueue = Future<void>.value();

  bool _sourceReady = false;
  bool _isPreparing = false;
  String? _previewError;
  int _previewPositionMilliseconds = 0;
  int _prepareGeneration = 0;

  int get _duration => math.max(1, widget.durationMilliseconds).toInt();
  int get _start => widget.startMilliseconds.clamp(0, _duration).toInt();
  int get _end => widget.endMilliseconds.clamp(_start, _duration).toInt();
  int get _selectedDuration => math.max(0, _end - _start).toInt();

  @override
  void initState() {
    super.initState();
    _previewPlayer = AudioPlayer();
    _positionSubscription = _previewPlayer.positionStream.listen(_onPosition);
    _previewPositionMilliseconds = _start;
    unawaited(_preparePreview());
  }

  @override
  void didUpdateWidget(covariant VoiceTrimEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      _sourceReady = false;
      _previewError = null;
      unawaited(_preparePreview());
    }
    if (oldWidget.startMilliseconds != widget.startMilliseconds ||
        oldWidget.endMilliseconds != widget.endMilliseconds) {
      if (_previewPlayer.playing) {
        unawaited(_previewPlayer.pause());
      }
      _previewPositionMilliseconds = _start;
      if (_sourceReady) {
        unawaited(_previewPlayer.seek(Duration(milliseconds: _start)));
      }
    }
  }

  Future<void> _preparePreview() {
    if (widget.filePath.trim().isEmpty) return Future<void>.value();

    final generation = ++_prepareGeneration;
    _isPreparing = true;
    final request = _prepareQueue.then((_) async {
      if (!mounted || generation != _prepareGeneration) return;
      try {
        await _previewPlayer.stop();
        if (!mounted || generation != _prepareGeneration) return;
        await _previewPlayer.setFilePath(widget.filePath);
        if (!mounted || generation != _prepareGeneration) return;
        await _previewPlayer.seek(Duration(milliseconds: _start));
        if (!mounted || generation != _prepareGeneration) return;
        setState(() {
          _sourceReady = true;
          _previewError = null;
          _previewPositionMilliseconds = _start;
        });
      } catch (_) {
        if (mounted && generation == _prepareGeneration) {
          setState(() {
            _sourceReady = false;
            _previewError = 'Preview unavailable';
          });
        }
      } finally {
        if (mounted && generation == _prepareGeneration) {
          setState(() => _isPreparing = false);
        }
      }
    });
    _prepareQueue = request.catchError((Object _) {});
    return request;
  }

  void _onPosition(Duration position) {
    if (!mounted) return;
    final milliseconds = position.inMilliseconds.clamp(0, _duration).toInt();
    if (_previewPlayer.playing && milliseconds >= _end) {
      unawaited(_previewPlayer.pause());
      unawaited(_previewPlayer.seek(Duration(milliseconds: _start)));
      setState(() => _previewPositionMilliseconds = _start);
      return;
    }
    if ((milliseconds - _previewPositionMilliseconds).abs() >= 55) {
      setState(() => _previewPositionMilliseconds = milliseconds);
    }
  }

  Future<void> _togglePreview() async {
    if (!_sourceReady || widget.isSending) return;
    try {
      if (_previewPlayer.playing) {
        await _previewPlayer.pause();
      } else {
        final position = _previewPlayer.position.inMilliseconds;
        if (position < _start || position >= _end) {
          await _previewPlayer.seek(Duration(milliseconds: _start));
        }
        unawaited(_previewPlayer.play());
      }
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) setState(() => _previewError = 'Preview unavailable');
    }
  }

  void _changeStartBy(double deltaMilliseconds) {
    if (widget.isSending) return;
    final minimumGap = math.min(250.0, _duration.toDouble());
    final nextStart = (_start + deltaMilliseconds)
        .clamp(0.0, math.max(0.0, _end - minimumGap))
        .roundToDouble();
    widget.onRangeChanged(RangeValues(nextStart, _end.toDouble()));
  }

  void _changeEndBy(double deltaMilliseconds) {
    if (widget.isSending) return;
    final minimumGap = math.min(250.0, _duration.toDouble());
    final nextEnd = (_end + deltaMilliseconds)
        .clamp(math.min(_duration.toDouble(), _start + minimumGap),
            _duration.toDouble())
        .roundToDouble();
    widget.onRangeChanged(RangeValues(_start.toDouble(), nextEnd));
  }

  String _formatTime(int milliseconds) {
    final seconds = math.max(0, milliseconds ~/ 1000).toInt();
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    return minutes.toString().padLeft(2, '0') +
        ':' +
        remainder.toString().padLeft(2, '0');
  }

  Widget _buildTrimHandle({
    required Key key,
    required ValueChanged<double>? onDrag,
    required String label,
  }) {
    return GestureDetector(
      key: key,
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: onDrag == null
          ? null
          : (details) => onDrag(details.delta.dx),
      child: Semantics(
        label: label,
        slider: true,
        child: Center(
          child: Container(
            width: 2.5,
            height: 22,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(.94),
              borderRadius: BorderRadius.circular(3),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(.16),
                  blurRadius: 2,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _prepareGeneration++;
    _positionSubscription?.cancel();
    unawaited(_previewPlayer.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final startFraction =
        (_start / _duration).clamp(0.0, 1.0).toDouble();
    final endFraction =
        (_end / _duration).clamp(0.0, 1.0).toDouble();
    final playbackFraction =
        (_previewPositionMilliseconds / _duration).clamp(0.0, 1.0).toDouble();

    return Container(
      key: const ValueKey('voice-trim-toolbar'),
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
      decoration: BoxDecoration(
        color: Palette.secondary,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: Palette.accent.withOpacity(.20)),
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          children: [
          _RoundTrimAction(
            key: const ValueKey('voice-trim-trash'),
            background: Palette.primaryText.withOpacity(.10),
            icon: Icons.delete_outline_rounded,
            tooltip: 'Discard voice message',
            onTap: widget.isSending ? null : widget.onDiscard,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final trackWidth = math.max(1.0, constraints.maxWidth);
                final handleWidth = 28.0;
                final maxHandleLeft =
                    math.max(0.0, trackWidth - handleWidth).toDouble();
                final usableWidth = math.max(1.0, trackWidth - handleWidth);
                final startLeft = (startFraction * usableWidth)
                    .clamp(0.0, maxHandleLeft)
                    .toDouble();
                final endLeft = (endFraction * usableWidth)
                    .clamp(0.0, maxHandleLeft)
                    .toDouble();
                final millisecondsPerPixel = _duration / usableWidth;

                return SizedBox(
                  key: const ValueKey('voice-trim-waveform'),
                  height: 44,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Palette.quaternary,
                            borderRadius: BorderRadius.circular(22),
                          ),
                          child: CustomPaint(
                          painter: _VoiceTrimWavePainter(
                            waveform: widget.waveform,
                            startFraction: startFraction,
                            endFraction: endFraction,
                            playbackFraction: playbackFraction,
                            isPlaying: _previewPlayer.playing,
                          ),
                        ),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        bottom: 0,
                        child: Center(
                          child: Material(
                            color: Colors.white.withOpacity(.16),
                            borderRadius: BorderRadius.circular(20),
                            child: InkWell(
                              key: const ValueKey('voice-trim-preview-button'),
                              borderRadius: BorderRadius.circular(20),
                              onTap: _sourceReady && !widget.isSending
                                  ? _togglePreview
                                  : null,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 5,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (widget.waveformLoading ||
                                        (!_sourceReady && _isPreparing))
                                      const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          valueColor:
                                              AlwaysStoppedAnimation<Color>(
                                            Colors.white,
                                          ),
                                        ),
                                      )
                                    else
                                      Icon(
                                        _previewPlayer.playing
                                            ? Icons.pause_rounded
                                            : Icons.play_arrow_rounded,
                                        color: Colors.white,
                                        size: 19,
                                      ),
                                    const SizedBox(width: 3),
                                    Text(
                                      _formatTime(_selectedDuration),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: startLeft,
                        top: 0,
                        bottom: 0,
                        width: handleWidth,
                        child: _buildTrimHandle(
                          key: const ValueKey('voice-trim-start-handle'),
                          label: 'Trim start',
                          onDrag: widget.isSending
                              ? null
                              : (delta) => _changeStartBy(
                                    delta * millisecondsPerPixel,
                                  ),
                        ),
                      ),
                      Positioned(
                        left: endLeft,
                        top: 0,
                        bottom: 0,
                        width: handleWidth,
                        child: _buildTrimHandle(
                          key: const ValueKey('voice-trim-end-handle'),
                          label: 'Trim end',
                          onDrag: widget.isSending
                              ? null
                              : (delta) => _changeEndBy(
                                    delta * millisecondsPerPixel,
                                  ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 7),
          _RoundTrimAction(
            key: const ValueKey('voice-trim-send'),
            background: Palette.accent,
            icon: Icons.send_rounded,
            tooltip: 'Send voice message',
            onTap: widget.isSending ? null : widget.onSend,
            child: widget.isSending
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  )
                : null,
          ),
          ],
        ),
      ),
    );
  }
}

class _RoundTrimAction extends StatelessWidget {
  const _RoundTrimAction({
    super.key,
    required this.background,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.child,
  });

  final Color background;
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: background,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 42,
            height: 42,
            child: Center(
              child: child ??
                  Icon(
                    icon,
                    color: Colors.white,
                    size: 23,
                  ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VoiceTrimWavePainter extends CustomPainter {
  const _VoiceTrimWavePainter({
    required this.waveform,
    required this.startFraction,
    required this.endFraction,
    required this.playbackFraction,
    required this.isPlaying,
  });

  final List<double> waveform;
  final double startFraction;
  final double endFraction;
  final double playbackFraction;
  final bool isPlaying;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    const gap = 1.25;
    const edgeInset = 14.0;
    final innerWidth = math.max(1.0, size.width - edgeInset * 2);
    final maxBars = math.max(
      28,
      math.min(72, ((innerWidth + gap) / 3.2).floor()),
    ).toInt();
    // Never invent waveform data. An empty list means the local decoder has
    // not completed or the file did not contain readable PCM audio.
    if (waveform.isEmpty) return;
    final source = waveform;
    final values = source.length > maxBars
        ? _downsample(source, maxBars)
        : source;
    final barWidth = math.max(
      .9,
      (innerWidth - (values.length - 1) * gap) / values.length,
    ).toDouble();
    final actualWidth = barWidth * values.length + gap * (values.length - 1);
    final startX = edgeInset + math.max(0.0, (innerWidth - actualWidth) / 2);
    final selectedLeft = edgeInset + startFraction * innerWidth;
    final selectedRight = edgeInset + endFraction * innerWidth;

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(
          selectedLeft,
          8,
          math.max(selectedLeft + 1, selectedRight),
          size.height - 8,
        ),
        const Radius.circular(8),
      ),
      Paint()..color = Colors.white.withOpacity(.055),
    );

    final backgroundPaint = Paint()
      ..color = Colors.white.withOpacity(.42);
    final selectedPaint = Paint()
      ..color = Colors.white.withOpacity(.96);

    for (var index = 0; index < values.length; index++) {
      final amplitude = values[index].abs().clamp(0.0, 1.0).toDouble();
      if (amplitude < .018) continue;
      final height = math.max(2.0, amplitude * (size.height * .72)).toDouble();
      final fraction = (index + .5) / values.length;
      final x = startX + index * (barWidth + gap);
      final isSelected = fraction >= startFraction && fraction <= endFraction;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, (size.height - height) / 2, barWidth, height),
          Radius.circular(barWidth / 2),
        ),
        isSelected ? selectedPaint : backgroundPaint,
      );
    }

    final edgePaint = Paint()
      ..color = Colors.white.withOpacity(.88)
      ..strokeWidth = 1.15;
    canvas.drawLine(
      Offset(selectedLeft, 7),
      Offset(selectedLeft, size.height - 7),
      edgePaint,
    );
    canvas.drawLine(
      Offset(selectedRight, 7),
      Offset(selectedRight, size.height - 7),
      edgePaint,
    );

    if (isPlaying &&
        playbackFraction >= startFraction &&
        playbackFraction <= endFraction) {
      final playheadX = edgeInset + playbackFraction * innerWidth;
      canvas.drawCircle(
        Offset(playheadX, size.height / 2),
        2.1,
        Paint()..color = Colors.white,
      );
    }
  }

  List<double> _downsample(List<double> source, int targetCount) {
    return List<double>.generate(targetCount, (index) {
      final start = (index * source.length / targetCount).floor();
      final end = math.max(
        start + 1,
        ((index + 1) * source.length / targetCount).ceil(),
      );
      var peak = 0.0;
      for (var cursor = start; cursor < end && cursor < source.length; cursor++) {
        peak = math.max(peak, source[cursor].abs());
      }
      return peak.clamp(0.0, 1.0).toDouble();
    }, growable: false);
  }

  @override
  bool shouldRepaint(covariant _VoiceTrimWavePainter oldDelegate) {
    return oldDelegate.waveform != waveform ||
        oldDelegate.startFraction != startFraction ||
        oldDelegate.endFraction != endFraction ||
        oldDelegate.playbackFraction != playbackFraction ||
        oldDelegate.isPlaying != isPlaying;
  }
}
