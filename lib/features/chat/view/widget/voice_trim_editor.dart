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

  @override
  State<VoiceTrimEditor> createState() => _VoiceTrimEditorState();
}

class _VoiceTrimEditorState extends State<VoiceTrimEditor> {
  late final AudioPlayer _previewPlayer;
  StreamSubscription<Duration>? _positionSubscription;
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
      _prepareGeneration++;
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

  Future<void> _preparePreview() async {
    if (_isPreparing || widget.filePath.trim().isEmpty) return;
    _isPreparing = true;
    final generation = ++_prepareGeneration;
    try {
      await _previewPlayer.setFilePath(widget.filePath);
      if (!mounted || generation != _prepareGeneration) return;
      await _previewPlayer.seek(Duration(milliseconds: _start));
      if (!mounted || generation != _prepareGeneration) return;
      setState(() {
        _sourceReady = true;
        _previewError = null;
        _previewPositionMilliseconds = _start;
      });
    } catch (error) {
      if (mounted && generation == _prepareGeneration) {
        setState(() => _previewError = 'Preview unavailable');
      }
    } finally {
      if (generation == _prepareGeneration) _isPreparing = false;
    }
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
    if ((milliseconds - _previewPositionMilliseconds).abs() >= 70) {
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
            width: 18,
            height: 54,
            decoration: BoxDecoration(
              color: Palette.secondary,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: Palette.accent, width: 1.8),
              boxShadow: [
                BoxShadow(
                  color: Palette.black.withOpacity(.18),
                  blurRadius: 5,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Center(
              child: Container(
                width: 3,
                height: 29,
                decoration: BoxDecoration(
                  color: Palette.accent,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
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
    final startFraction = (_start / _duration).clamp(0.0, 1.0).toDouble();
    final endFraction = (_end / _duration).clamp(0.0, 1.0).toDouble();
    final playbackFraction =
        (_previewPositionMilliseconds / _duration).clamp(0.0, 1.0).toDouble();

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      padding: const EdgeInsets.fromLTRB(13, 11, 13, 10),
      decoration: BoxDecoration(
        color: Palette.secondary,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: Palette.accent.withOpacity(.18)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.content_cut_rounded,
                  color: Palette.accent, size: 18),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Trim voice message',
                  style: TextStyle(
                    color: Palette.primaryText,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: Palette.accent.withOpacity(.13),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  _formatTime(_selectedDuration),
                  style: const TextStyle(
                    color: Palette.accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Material(
                color: Palette.accent,
                shape: const CircleBorder(),
                child: InkWell(
                  key: const ValueKey('voice-trim-preview-button'),
                  customBorder: const CircleBorder(),
                  onTap: _sourceReady && !widget.isSending
                      ? _togglePreview
                      : null,
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: Center(
                      child: !_sourceReady && _isPreparing
                          ? const SizedBox(
                              width: 17,
                              height: 17,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor:
                                    AlwaysStoppedAnimation<Color>(Colors.white),
                              ),
                            )
                          : Icon(
                              _previewPlayer.playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 24,
                            ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final trackWidth = math.max(1.0, constraints.maxWidth);
                    final usableWidth = math.max(1.0, trackWidth - 24.0);
                    final startLeft = startFraction * usableWidth;
                    final endLeft = endFraction * usableWidth;
                    final millisecondsPerPixel = _duration / usableWidth;

                    return SizedBox(
                      key: const ValueKey('voice-trim-waveform'),
                      height: 66,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _VoiceTrimWavePainter(
                                waveform: widget.waveform,
                                startFraction: startFraction,
                                endFraction: endFraction,
                                playbackFraction: playbackFraction,
                                isPlaying: _previewPlayer.playing,
                                baseColor:
                                    Palette.primaryText.withOpacity(.24),
                                selectedColor: Palette.accent,
                              ),
                            ),
                          ),
                          Positioned(
                            left: startLeft,
                            top: 0,
                            bottom: 0,
                            width: 24,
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
                            width: 24,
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
            ],
          ),
          const SizedBox(height: 3),
          Padding(
            padding: const EdgeInsets.only(left: 49, right: 2),
            child: Row(
              children: [
                Text(
                  _formatTime(_start),
                  style: TextStyle(
                    color: Palette.primaryText.withOpacity(.72),
                    fontSize: 10,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const Spacer(),
                Text(
                  _formatTime(_end),
                  style: TextStyle(
                    color: Palette.primaryText.withOpacity(.72),
                    fontSize: 10,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          if (_previewError != null)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _previewError!,
                  style: const TextStyle(
                    color: Colors.redAccent,
                    fontSize: 10,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 7),
          Row(
            children: [
              TextButton.icon(
                onPressed: widget.isSending ? null : widget.onDiscard,
                icon: const Icon(Icons.close_rounded, size: 17),
                label: const Text('Discard'),
                style: TextButton.styleFrom(
                  foregroundColor: Palette.primaryText.withOpacity(.76),
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                ),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: widget.isSending ? null : widget.onSend,
                icon: widget.isSending
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor:
                              AlwaysStoppedAnimation<Color>(Colors.white),
                        ),
                      )
                    : const Icon(Icons.send_rounded, size: 16),
                label: Text(widget.isSending ? 'Preparing…' : 'Send'),
                style: FilledButton.styleFrom(
                  backgroundColor: Palette.accent,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 17, vertical: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(22),
                  ),
                ),
              ),
            ],
          ),
        ],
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
    required this.baseColor,
    required this.selectedColor,
  });

  final List<double> waveform;
  final double startFraction;
  final double endFraction;
  final double playbackFraction;
  final bool isPlaying;
  final Color baseColor;
  final Color selectedColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    const inset = 12.0;
    const gap = 2.0;
    final innerWidth = math.max(1.0, size.width - inset * 2);
    final maxBars = math.max(
      24,
      math.min(64, ((innerWidth + gap) / 3.4).floor()),
    ).toInt();
    final source = waveform.isEmpty
        ? List<double>.generate(
            48,
            (index) => .18 + ((index * 17) % 70) / 100,
            growable: false,
          )
        : waveform;
    final values = source.length > maxBars
        ? _downsample(source, maxBars)
        : source;
    final barWidth = math.max(
      1.3,
      (innerWidth - (values.length - 1) * gap) / values.length,
    ).toDouble();
    final actualWidth = barWidth * values.length + gap * (values.length - 1);
    final startX = inset + math.max(0.0, (innerWidth - actualWidth) / 2);
    final selectedLeft = inset + startFraction * innerWidth;
    final selectedRight = inset + endFraction * innerWidth;

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(
          selectedLeft,
          3,
          math.max(selectedLeft + 1, selectedRight),
          size.height - 3,
        ),
        const Radius.circular(9),
      ),
      Paint()..color = selectedColor.withOpacity(.10),
    );

    final backgroundPaint = Paint()..color = baseColor;
    final selectedPaint = Paint()..color = selectedColor;
    for (var index = 0; index < values.length; index++) {
      final amplitude = values[index].abs().clamp(.06, 1.0).toDouble();
      final height = math.max(7.0, amplitude * (size.height * .76)).toDouble();
      final fraction = (index + .5) / values.length;
      final x = startX + index * (barWidth + gap);
      final paint = fraction >= startFraction && fraction <= endFraction
          ? selectedPaint
          : backgroundPaint;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, (size.height - height) / 2, barWidth, height),
          Radius.circular(barWidth / 2),
        ),
        paint,
      );
    }

    final edgePaint = Paint()
      ..color = selectedColor
      ..strokeWidth = 1.5;
    canvas.drawLine(Offset(selectedLeft, 4),
        Offset(selectedLeft, size.height - 4), edgePaint);
    canvas.drawLine(Offset(selectedRight, 4),
        Offset(selectedRight, size.height - 4), edgePaint);

    if (isPlaying &&
        playbackFraction >= startFraction &&
        playbackFraction <= endFraction) {
      final playheadX = inset + playbackFraction * innerWidth;
      final playheadPaint = Paint()
        ..color = Palette.primaryText
        ..strokeWidth = 1.5;
      canvas.drawLine(Offset(playheadX, 2),
          Offset(playheadX, size.height - 2), playheadPaint);
    }
  }

  List<double> _downsample(List<double> source, int targetCount) {
    return List<double>.generate(targetCount, (index) {
      final start = (index * source.length / targetCount).floor();
      final end = math.min(
        source.length,
        ((index + 1) * source.length / targetCount).ceil(),
      );
      var peak = 0.0;
      for (var sample = start; sample < end; sample++) {
        peak = math.max(peak, source[sample].abs());
      }
      return peak.clamp(0.0, 1.0).toDouble();
    }, growable: false);
  }

  @override
  bool shouldRepaint(covariant _VoiceTrimWavePainter oldDelegate) {
    return oldDelegate.startFraction != startFraction ||
        oldDelegate.endFraction != endFraction ||
        oldDelegate.playbackFraction != playbackFraction ||
        oldDelegate.isPlaying != isPlaying ||
        oldDelegate.baseColor != baseColor ||
        oldDelegate.selectedColor != selectedColor ||
        !identical(oldDelegate.waveform, waveform);
  }
}
