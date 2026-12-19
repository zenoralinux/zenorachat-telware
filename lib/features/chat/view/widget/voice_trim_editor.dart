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

  int get _duration => math.max(1, widget.durationMilliseconds).toInt();
  int get _start => widget.startMilliseconds.clamp(0, _duration).toInt();
  int get _end => widget.endMilliseconds.clamp(_start, _duration).toInt();

  @override
  void initState() {
    super.initState();
    _previewPlayer = AudioPlayer();
    _positionSubscription = _previewPlayer.positionStream.listen(_onPosition);
    unawaited(_preparePreview());
  }

  @override
  void didUpdateWidget(covariant VoiceTrimEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      _sourceReady = false;
      unawaited(_preparePreview());
    }
    if (oldWidget.startMilliseconds != widget.startMilliseconds ||
        oldWidget.endMilliseconds != widget.endMilliseconds) {
      if (_previewPlayer.playing) {
        unawaited(_previewPlayer.pause());
        unawaited(_previewPlayer.seek(Duration(milliseconds: _start)));
      }
    }
  }

  Future<void> _preparePreview() async {
    if (_isPreparing || widget.filePath.trim().isEmpty) return;
    _isPreparing = true;
    try {
      await _previewPlayer.setFilePath(widget.filePath);
      if (!mounted) return;
      setState(() {
        _sourceReady = true;
        _previewError = null;
      });
      await _previewPlayer.seek(Duration(milliseconds: _start));
    } catch (error) {
      if (mounted) setState(() => _previewError = 'Preview unavailable');
    } finally {
      _isPreparing = false;
    }
  }

  void _onPosition(Duration position) {
    if (!_previewPlayer.playing || position.inMilliseconds < _end) return;
    unawaited(_previewPlayer.pause());
    unawaited(_previewPlayer.seek(Duration(milliseconds: _start)));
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

  void _changeRange(RangeValues values) {
    final minimumGap = math.min(120.0, _duration.toDouble());
    var start = (values.start * _duration).round().toDouble();
    var end = (values.end * _duration).round().toDouble();
    if (end - start < minimumGap) {
      if (start > widget.startMilliseconds) {
        start = math.max(0, end - minimumGap).toDouble();
      } else {
        end = math.min(_duration.toDouble(), start + minimumGap).toDouble();
      }
    }
    widget.onRangeChanged(RangeValues(start, end));
  }

  String _formatTime(int milliseconds) {
    final seconds = math.max(0, milliseconds ~/ 1000).toInt();
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${remainder.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    unawaited(_previewPlayer.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selectedDuration = math.max(0, _end - _start).toInt();
    final range = RangeValues(
      (_start / _duration).clamp(0.0, 1.0).toDouble(),
      (_end / _duration).clamp(0.0, 1.0).toDouble(),
    );

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: Palette.secondary,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Palette.accent.withOpacity(.22)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.mic_rounded, color: Palette.accent, size: 19),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Voice message',
                  style: TextStyle(
                    color: Palette.primaryText,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                _formatTime(selectedDuration),
                style: const TextStyle(
                  color: Palette.accent,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Material(
                color: Palette.accent.withOpacity(.14),
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _togglePreview,
                  child: SizedBox(
                    width: 42,
                    height: 42,
                    child: Icon(
                      _previewPlayer.playing
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: Palette.accent,
                      size: 25,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 55,
                  child: CustomPaint(
                    painter: _VoiceTrimWavePainter(
                      waveform: widget.waveform,
                      startFraction: range.start,
                      endFraction: range.end,
                      baseColor: Palette.primaryText.withOpacity(.24),
                      selectedColor: Palette.accent,
                    ),
                  ),
                ),
              ),
            ],
          ),
          RangeSlider(
            values: range,
            min: 0,
            max: 1,
            divisions: math.max(1, math.min(1000, _duration ~/ 50)).toInt(),
            activeColor: Palette.accent,
            inactiveColor: Palette.primaryText.withOpacity(.18),
            onChanged: widget.isSending ? null : _changeRange,
          ),
          Row(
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
          if (_previewError != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _previewError!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 10),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              TextButton.icon(
                onPressed: widget.isSending ? null : widget.onDiscard,
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('Discard'),
                style: TextButton.styleFrom(
                  foregroundColor: Palette.primaryText.withOpacity(.76),
                ),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: widget.isSending ? null : widget.onSend,
                icon: widget.isSending
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send_rounded, size: 17),
                label: Text(widget.isSending ? 'Preparing…' : 'Send'),
                style: FilledButton.styleFrom(
                  backgroundColor: Palette.accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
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
    required this.baseColor,
    required this.selectedColor,
  });

  final List<double> waveform;
  final double startFraction;
  final double endFraction;
  final Color baseColor;
  final Color selectedColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final values = waveform.isEmpty
        ? List<double>.generate(
            48,
            (index) => .18 + ((index * 17) % 70) / 100,
            growable: false,
          )
        : waveform;
    final gap = 2.2;
    final barWidth = math.max(1.4, (size.width - (values.length - 1) * gap) / values.length).toDouble();
    final center = size.height / 2;
    final backgroundPaint = Paint()..color = baseColor;
    final selectedPaint = Paint()..color = selectedColor;

    for (var index = 0; index < values.length; index++) {
      final amplitude = values[index].abs().clamp(.06, 1.0).toDouble();
      final height = math.max(5.0, amplitude * (size.height * .82)).toDouble();
      final x = index * (barWidth + gap);
      final fraction = (index + .5) / values.length;
      final paint = fraction >= startFraction && fraction <= endFraction
          ? selectedPaint
          : backgroundPaint;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, center - height / 2, barWidth, height),
          const Radius.circular(2),
        ),
        paint,
      );
    }

    final handlePaint = Paint()
      ..color = selectedColor
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    final left = startFraction * size.width;
    final right = endFraction * size.width;
    canvas.drawLine(Offset(left, 2), Offset(left, size.height - 2), handlePaint);
    canvas.drawLine(Offset(right, 2), Offset(right, size.height - 2), handlePaint);
    canvas.drawCircle(Offset(left, 4), 3.2, selectedPaint);
    canvas.drawCircle(Offset(right, 4), 3.2, selectedPaint);
  }

  @override
  bool shouldRepaint(covariant _VoiceTrimWavePainter oldDelegate) {
    return oldDelegate.startFraction != startFraction ||
        oldDelegate.endFraction != endFraction ||
        !identical(oldDelegate.waveform, waveform);
  }
}
