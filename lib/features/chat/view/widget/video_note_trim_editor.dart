import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:video_player/video_player.dart';

/// Inline Video Note review and trim surface. It deliberately lives inside the
/// existing message composer and never pushes a route or creates a new page.
class VideoNoteTrimEditor extends StatefulWidget {
  const VideoNoteTrimEditor({
    super.key,
    required this.filePath,
    required this.frames,
    required this.durationMilliseconds,
    required this.startMilliseconds,
    required this.endMilliseconds,
    required this.onRangeChanged,
    required this.onDiscard,
    required this.onSend,
    this.isSending = false,
  });

  final String filePath;
  final List<Uint8List> frames;
  final int durationMilliseconds;
  final int startMilliseconds;
  final int endMilliseconds;
  final ValueChanged<RangeValues> onRangeChanged;
  final VoidCallback onDiscard;
  final Future<void> Function() onSend;
  final bool isSending;

  @override
  State<VideoNoteTrimEditor> createState() => _VideoNoteTrimEditorState();
}

class _VideoNoteTrimEditorState extends State<VideoNoteTrimEditor> {
  VideoPlayerController? _controller;
  bool _isPreparing = true;
  bool _isPlaying = false;
  String? _previewError;
  int _loadGeneration = 0;

  int get _duration => math.max(1, widget.durationMilliseconds).toInt();
  int get _start => widget.startMilliseconds.clamp(0, _duration).toInt();
  int get _end => widget.endMilliseconds.clamp(_start, _duration).toInt();
  int get _selectedDuration => math.max(0, _end - _start).toInt();

  @override
  void initState() {
    super.initState();
    unawaited(_preparePreview());
  }

  @override
  void didUpdateWidget(covariant VideoNoteTrimEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      unawaited(_preparePreview());
    }
    if (oldWidget.startMilliseconds != widget.startMilliseconds ||
        oldWidget.endMilliseconds != widget.endMilliseconds) {
      _keepPreviewInsideSelection();
    }
  }

  Future<void> _preparePreview() async {
    final generation = ++_loadGeneration;
    final previous = _controller;
    _controller = null;
    previous?.removeListener(_onPlaybackChanged);
    await previous?.dispose();
    if (!mounted || generation != _loadGeneration) return;

    setState(() {
      _isPreparing = true;
      _isPlaying = false;
      _previewError = null;
    });

    try {
      final file = File(widget.filePath);
      if (!await file.exists() || await file.length() <= 0) {
        throw StateError('Video Note preview file is missing.');
      }
      final controller = VideoPlayerController.file(file);
      await controller.initialize();
      await controller.setLooping(false);
      await controller.setVolume(1);
      if (!mounted || generation != _loadGeneration) {
        await controller.dispose();
        return;
      }
      _controller = controller;
      controller.addListener(_onPlaybackChanged);
      await controller.seekTo(Duration(milliseconds: _start));
      if (!mounted) return;
      setState(() {
        _isPreparing = false;
        _previewError = null;
      });
    } catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _isPreparing = false;
        _previewError = 'Preview unavailable';
      });
    }
  }

  void _onPlaybackChanged() {
    final controller = _controller;
    if (!mounted || controller == null || !controller.value.isInitialized) {
      return;
    }
    final position = controller.value.position.inMilliseconds;
    if (controller.value.isPlaying && position >= _end) {
      unawaited(_rewindPreview(controller));
    } else if (_isPlaying != controller.value.isPlaying) {
      setState(() => _isPlaying = controller.value.isPlaying);
    }
  }

  Future<void> _rewindPreview(VideoPlayerController controller) async {
    try {
      await controller.pause();
      await controller.seekTo(Duration(milliseconds: _start));
    } catch (_) {}
    if (mounted && identical(controller, _controller)) {
      setState(() => _isPlaying = false);
    }
  }

  Future<void> _keepPreviewInsideSelection() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final position = controller.value.position.inMilliseconds;
    if (position < _start || position >= _end) {
      await controller.pause();
      await controller.seekTo(Duration(milliseconds: _start));
      if (mounted) setState(() => _isPlaying = false);
    }
  }

  Future<void> _togglePreview() async {
    final controller = _controller;
    if (widget.isSending || controller == null ||
        !controller.value.isInitialized) {
      return;
    }
    try {
      if (controller.value.isPlaying) {
        await controller.pause();
      } else {
        final position = controller.value.position.inMilliseconds;
        if (position < _start || position >= _end) {
          await controller.seekTo(Duration(milliseconds: _start));
        }
        await controller.play();
      }
    } catch (_) {
      if (mounted) setState(() => _previewError = 'Preview unavailable');
    }
  }

  String _formatTime(int milliseconds) {
    final seconds = (milliseconds / 1000).floor().clamp(0, 86400);
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    if (minutes >= 60) {
      final hours = minutes ~/ 60;
      return '${hours.toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}:${remainder.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${remainder.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _loadGeneration++;
    final controller = _controller;
    controller?.removeListener(_onPlaybackChanged);
    unawaited(controller?.dispose() ?? Future<void>.value());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final divisions = (_duration / 200).round().clamp(1, 200);
    final values = RangeValues(_start.toDouble(), _end.toDouble());
    final controller = _controller;
    final previewReady = controller?.value.isInitialized == true;

    return Container(
      key: const ValueKey<String>('video-note-trim-toolbar'),
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      decoration: BoxDecoration(
        color: Palette.quaternary,
        borderRadius: BorderRadius.circular(17),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              ClipOval(
                child: SizedBox(
                  key: const ValueKey<String>('video-note-trim-preview'),
                  width: 76,
                  height: 76,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (previewReady)
                        FittedBox(
                          fit: BoxFit.cover,
                          child: SizedBox(
                            width: controller!.value.size.width,
                            height: controller.value.size.height,
                            child: VideoPlayer(controller),
                          ),
                        )
                      else
                        Container(
                          color: Palette.trinary,
                          child: Center(
                            child: _isPreparing
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Palette.accent,
                                    ),
                                  )
                                : const Icon(
                                    Icons.videocam_rounded,
                                    color: Palette.accentText,
                                    size: 28,
                                  ),
                          ),
                        ),
                      if (previewReady)
                        Center(
                          child: Material(
                            color: Colors.black.withOpacity(.48),
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: widget.isSending ? null : _togglePreview,
                              child: Padding(
                                padding: const EdgeInsets.all(7),
                                child: Icon(
                                  _isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 23,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _previewError ?? 'Video Message',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Palette.primaryText,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_formatTime(_start)} – ${_formatTime(_end)}',
                      style: const TextStyle(
                        color: Palette.accentText,
                        fontSize: 12,
                        fontFeatures: <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${_formatTime(_selectedDuration)} selected',
                      style: const TextStyle(
                        color: Palette.accent,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            key: const ValueKey<String>('video-note-trim-filmstrip'),
            height: 48,
            width: double.infinity,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: widget.frames.isEmpty
                  ? Container(
                      color: Palette.trinary,
                      child: const Center(
                        child: Icon(Icons.movie_outlined,
                            color: Palette.accentText),
                      ),
                    )
                  : Row(
                      children: widget.frames.map((frame) {
                        return Expanded(
                          child: Image.memory(
                            frame,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                            errorBuilder: (_, __, ___) => Container(
                              color: Palette.trinary,
                              child: const Icon(
                                Icons.movie_outlined,
                                color: Palette.accentText,
                                size: 16,
                              ),
                            ),
                          ),
                        );
                      }).toList(growable: false),
                    ),
            ),
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: Palette.accent,
              inactiveTrackColor: Palette.accentText.withOpacity(.28),
              rangeThumbShape: const RoundRangeSliderThumbShape(
                enabledThumbRadius: 7,
              ),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 13),
              trackHeight: 3,
            ),
            child: RangeSlider(
              key: const ValueKey<String>('video-note-trim-range'),
              min: 0,
              max: _duration.toDouble(),
              divisions: divisions,
              values: values,
              onChanged: widget.isSending
                  ? null
                  : widget.onRangeChanged,
            ),
          ),
          Row(
            children: [
              _TrimAction(
                key: const ValueKey<String>('video-note-trim-discard'),
                icon: Icons.delete_outline_rounded,
                tooltip: 'Discard Video Message',
                color: Palette.primaryText.withOpacity(.12),
                onTap: widget.isSending ? null : widget.onDiscard,
              ),
              const Spacer(),
              _TrimAction(
                key: const ValueKey<String>('video-note-trim-send'),
                icon: widget.isSending
                    ? Icons.hourglass_top_rounded
                    : Icons.send_rounded,
                tooltip: 'Send Video Message',
                color: Palette.accent,
                onTap: widget.isSending ? null : () => unawaited(widget.onSend()),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TrimAction extends StatelessWidget {
  const _TrimAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: color,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 37,
            height: 37,
            child: Icon(icon, color: Palette.primaryText, size: 19),
          ),
        ),
      ),
    );
  }
}
