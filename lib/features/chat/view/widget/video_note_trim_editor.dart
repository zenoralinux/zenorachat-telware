import 'dart:io';
import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:video_player/video_player.dart';

/// Inline Video Note draft/trim editor inside the existing chat composer.
class VideoNoteTrimEditor extends StatefulWidget {
  const VideoNoteTrimEditor({
    super.key,
    required this.filePath,
    required this.durationMilliseconds,
    required this.framePaths,
    required this.startMilliseconds,
    required this.endMilliseconds,
    required this.onRangeChanged,
    required this.onDiscard,
    required this.onSend,
    required this.isSending,
  });
  final String filePath;
  final int durationMilliseconds;
  final List<String> framePaths;
  final int startMilliseconds;
  final int endMilliseconds;
  final void Function(int startMilliseconds, int endMilliseconds) onRangeChanged;
  final VoidCallback onDiscard;
  final VoidCallback onSend;
  final bool isSending;

  @override
  State<VideoNoteTrimEditor> createState() => _VideoNoteTrimEditorState();
}

class _VideoNoteTrimEditorState extends State<VideoNoteTrimEditor> {
  VideoPlayerController? _player;
  bool _ready = false;
  String? _previewError;
  int _lastPosition = -1;

  double get _start => (widget.startMilliseconds / widget.durationMilliseconds).clamp(0.0, 1.0).toDouble();
  double get _end => (widget.endMilliseconds / widget.durationMilliseconds).clamp(0.0, 1.0).toDouble();

  @override
  void initState() { super.initState(); _initialize(); }

  Future<void> _initialize() async {
    final player = VideoPlayerController.file(File(widget.filePath));
    _player = player;
    try {
      await player.initialize();
      await player.setLooping(false);
      await player.setVolume(1);
      player.addListener(_onChanged);
      if (!mounted) return;
      setState(() { _ready = true; _previewError = null; });
      await player.seekTo(Duration(milliseconds: widget.startMilliseconds));
    } catch (error) {
      if (mounted) setState(() => _previewError = error.toString());
      await player.dispose();
    }
  }

  void _onChanged() {
    final player = _player;
    if (!mounted || player == null || !player.value.isInitialized) return;
    final position = player.value.position.inMilliseconds;
    if (player.value.isPlaying && position >= widget.endMilliseconds) {
      player.seekTo(Duration(milliseconds: widget.startMilliseconds));
    }
    if (position != _lastPosition) { _lastPosition = position; setState(() {}); }
  }

  @override
  void didUpdateWidget(covariant VideoNoteTrimEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      _player?.removeListener(_onChanged);
      _player?.dispose();
      _player = null;
      _ready = false;
      _initialize();
    } else if (oldWidget.startMilliseconds != widget.startMilliseconds &&
        _player?.value.isInitialized == true && !_player!.value.isPlaying) {
      _player!.seekTo(Duration(milliseconds: widget.startMilliseconds));
    }
  }

  Future<void> _togglePreview() async {
    final player = _player;
    if (!_ready || player == null || widget.isSending) return;
    if (player.value.isPlaying) {
      await player.pause();
    } else {
      final position = player.value.position.inMilliseconds;
      if (position < widget.startMilliseconds || position >= widget.endMilliseconds) {
        await player.seekTo(Duration(milliseconds: widget.startMilliseconds));
      }
      await player.play();
    }
    if (mounted) setState(() {});
  }

  void _moveStart(double delta, double width) {
    if (widget.isSending || width <= 0) return;
    final next = (widget.startMilliseconds + delta / width * widget.durationMilliseconds)
        .round().clamp(0, widget.endMilliseconds - 1000).toInt();
    widget.onRangeChanged(next, widget.endMilliseconds);
  }

  void _moveEnd(double delta, double width) {
    if (widget.isSending || width <= 0) return;
    final next = (widget.endMilliseconds + delta / width * widget.durationMilliseconds)
        .round().clamp(widget.startMilliseconds + 1000, widget.durationMilliseconds).toInt();
    widget.onRangeChanged(widget.startMilliseconds, next);
  }

  String _time(int ms) {
    final seconds = (ms / 1000).floor();
    return '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _player?.removeListener(_onChanged);
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    final playing = _ready && player?.value.isPlaying == true;
    final position = _ready ? player!.value.position.inMilliseconds : widget.startMilliseconds;
    return Container(
      key: const ValueKey<String>('video-note-trim-editor'),
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      decoration: BoxDecoration(
        color: Palette.secondary,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Palette.primaryText.withOpacity(.10)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            const Expanded(child: Text('Video message', style: TextStyle(color: Palette.primaryText, fontWeight: FontWeight.w600))),
            Text('${_time(widget.endMilliseconds - widget.startMilliseconds)} selected',
                style: const TextStyle(color: Palette.accentText, fontSize: 11)),
          ]),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: _togglePreview,
            child: SizedBox(
              width: 184, height: 184,
              child: ClipOval(
                child: Stack(fit: StackFit.expand, children: [
                  if (_ready && player != null)
                    FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(width: player.value.size.width, height: player.value.size.height, child: VideoPlayer(player)),
                    )
                  else
                    const ColoredBox(color: Color(0xFF20242D)),
                  if (!_ready)
                    Center(child: _previewError == null
                        ? const CircularProgressIndicator(strokeWidth: 2, color: Colors.white)
                        : const Icon(Icons.error_outline, color: Colors.white, size: 30)),
                  if (_ready)
                    Center(
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: Colors.black.withOpacity(.42), shape: BoxShape.circle),
                        child: Padding(
                          padding: const EdgeInsets.all(13),
                          child: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 31),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 0, right: 0, bottom: 12,
                    child: Center(
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: Colors.black.withOpacity(.58), borderRadius: BorderRadius.circular(20)),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          child: Text(_time(position), style: const TextStyle(color: Colors.white, fontSize: 11)),
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 13),
          LayoutBuilder(builder: (context, constraints) {
            final width = constraints.maxWidth;
            final left = width * _start;
            final right = width * _end;
            return SizedBox(
              height: 66, width: width,
              child: Stack(clipBehavior: Clip.none, children: [
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Row(children: [
                      for (final frame in widget.framePaths)
                        Expanded(child: Image.file(File(frame), fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFF30343D)))),
                      if (widget.framePaths.isEmpty)
                        const Expanded(child: ColoredBox(color: Color(0xFF30343D))),
                    ]),
                  ),
                ),
                Positioned(left: 0, top: 0, bottom: 0, width: left,
                    child: IgnorePointer(child: ColoredBox(color: Colors.black.withOpacity(.58)))),
                Positioned(right: 0, top: 0, bottom: 0, width: width - right,
                    child: IgnorePointer(child: ColoredBox(color: Colors.black.withOpacity(.58)))),
                Positioned(
                  left: left.clamp(0, width - 18).toDouble(), top: -3, bottom: -3,
                  child: GestureDetector(
                    onHorizontalDragUpdate: (details) => _moveStart(details.delta.dx, width),
                    child: _handle,
                  ),
                ),
                Positioned(
                  left: (right - 18).clamp(0, width - 18).toDouble(), top: -3, bottom: -3,
                  child: GestureDetector(
                    onHorizontalDragUpdate: (details) => _moveEnd(details.delta.dx, width),
                    child: _handle,
                  ),
                ),
                Positioned(
                  left: left,
                  width: (right - left).clamp(0.0, width).toDouble(),
                  top: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.white, width: 2),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
              ]),
            );
          }),
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Row(children: [
              Text(_time(widget.startMilliseconds), style: const TextStyle(color: Palette.accentText, fontSize: 10)),
              const Spacer(),
              Text(_time(widget.endMilliseconds), style: const TextStyle(color: Palette.accentText, fontSize: 10)),
            ]),
          ),
          const SizedBox(height: 10),
          Row(children: [
            _ActionButton(icon: Icons.delete_outline_rounded, color: Palette.primaryText.withOpacity(.12),
              tooltip: 'Discard video message', onTap: widget.isSending ? null : widget.onDiscard),
            const Spacer(),
            _ActionButton(icon: Icons.send_rounded, color: Palette.accent,
              tooltip: 'Send video message', onTap: widget.isSending ? null : widget.onSend,
              child: widget.isSending
                  ? const SizedBox(width: 19, height: 19, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : null),
          ]),
        ],
      ),
    );
  }

  Widget get _handle => Container(
    width: 18,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: Palette.accent, width: 2),
      boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 4)],
    ),
    child: Center(child: Container(width: 2, height: 23, color: Palette.accent)),
  );
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.icon, required this.color, required this.tooltip, required this.onTap, this.child});
  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback? onTap;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: color,
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(width: 42, height: 42, child: Center(child: child ?? Icon(icon, color: Colors.white, size: 21))),
      ),
    ),
  );
}
