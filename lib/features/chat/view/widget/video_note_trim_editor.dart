import 'dart:async';
import 'dart:ui' show FontFeature;
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/chat/view/widget/video_note_camera_preview.dart';
import 'package:video_player/video_player.dart';

bool videoNotePreviewReachedSelectionEnd({
  required int positionMilliseconds,
  required int endMilliseconds,
}) =>
    positionMilliseconds >= endMilliseconds;

/// Video Note editor that deliberately shares the compact capsule geometry
/// and action placement of VoiceTrimEditor. The waveform is replaced by the
/// extracted, equally-spaced video filmstrip.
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
  bool _preparing = true;
  String? _previewError;
  int _lastPosition = -1;
  int _initializationGeneration = 0;
  int _playbackCommandGeneration = 0;
  bool _isRangeOperationPending = false;
  bool _isTrimDragging = false;
  bool _rangeChangedDuringTrimDrag = false;
  Future<void> _playerOperationQueue = Future<void>.value();

  int get _duration => math.max(1, widget.durationMilliseconds).toInt();
  int get _start => widget.startMilliseconds.clamp(0, _duration).toInt();
  int get _end => widget.endMilliseconds.clamp(_start, _duration).toInt();
  int get _position => _ready
      ? (_player?.value.position.inMilliseconds ?? _start).clamp(0, _duration).toInt()
      : _start;

  @override
  void initState() {
    super.initState();
    unawaited(_initializePreview());
  }

  Future<void> _initializePreview() async {
    final generation = ++_initializationGeneration;
    final player = VideoPlayerController.file(File(widget.filePath));
    _player = player;
    _preparing = true;
    try {
      await player.initialize();
      if (!mounted || generation != _initializationGeneration) {
        await player.dispose();
        return;
      }
      await player.setLooping(false);
      await player.setVolume(1);
      player.addListener(_onPlayerChanged);
      await player.seekTo(Duration(milliseconds: _start));
      if (!mounted || generation != _initializationGeneration) return;
      setState(() {
        _ready = true;
        _preparing = false;
        _previewError = null;
        _lastPosition = _start;
      });
    } catch (error) {
      if (mounted && generation == _initializationGeneration) {
        setState(() {
          _ready = false;
          _preparing = false;
          _previewError = error.toString();
        });
      }
      try {
        await player.dispose();
      } catch (_) {}
    }
  }

  bool _isCurrentPlayerCommand(
    VideoPlayerController player,
    int generation,
  ) =>
      mounted &&
      generation == _playbackCommandGeneration &&
      identical(_player, player);

  Future<void> _enqueuePlayerOperation(
    VideoPlayerController player,
    int generation,
    Future<void> Function() operation,
  ) {
    final queued = _playerOperationQueue.catchError((Object _) {}).then((_) async {
      if (!_isCurrentPlayerCommand(player, generation)) return;
      await operation();
    });
    _playerOperationQueue = queued;
    return queued;
  }

  Future<void> _resetPreviewToRangeStart(
    VideoPlayerController player,
    int generation,
  ) async {
    try {
      await _enqueuePlayerOperation(player, generation, () async {
        await player.pause();
        if (!_isCurrentPlayerCommand(player, generation)) return;
        await player.seekTo(Duration(milliseconds: _start));
        if (!_isCurrentPlayerCommand(player, generation)) return;
        _lastPosition = _start;
        _isRangeOperationPending = false;
        if (mounted) setState(() {});
      });
    } catch (error) {
      if (_isCurrentPlayerCommand(player, generation)) {
        _isRangeOperationPending = false;
        setState(() => _previewError = error.toString());
      }
    }
  }

  void _onPlayerChanged() {
    final player = _player;
    if (!mounted ||
        player == null ||
        !player.value.isInitialized ||
        _isRangeOperationPending ||
        _isTrimDragging) {
      return;
    }

    final position = player.value.position.inMilliseconds;
    if (player.value.isPlaying &&
        videoNotePreviewReachedSelectionEnd(
          positionMilliseconds: position,
          endMilliseconds: _end,
        )) {
      _isRangeOperationPending = true;
      final generation = ++_playbackCommandGeneration;
      unawaited(_resetPreviewToRangeStart(player, generation));
      return;
    }

    if ((position - _lastPosition).abs() >= 45) {
      _lastPosition = position;
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(covariant VideoNoteTrimEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      ++_playbackCommandGeneration;
      _isRangeOperationPending = false;
      final oldPlayer = _player;
      oldPlayer?.removeListener(_onPlayerChanged);
      if (oldPlayer != null) unawaited(oldPlayer.dispose());
      _player = null;
      _ready = false;
      _previewError = null;
      unawaited(_initializePreview());
      return;
    }

    if (oldWidget.startMilliseconds != widget.startMilliseconds ||
        oldWidget.endMilliseconds != widget.endMilliseconds) {
      if (_isTrimDragging) {
        _rangeChangedDuringTrimDrag = true;
      } else {
        _resetPreviewForCommittedRange();
      }
    }
  }

  void _resetPreviewForCommittedRange() {
    final player = _player;
    if (!_ready || player == null) return;
    _isRangeOperationPending = true;
    final generation = ++_playbackCommandGeneration;
    unawaited(_resetPreviewToRangeStart(player, generation));
  }

  void _handleTrimDragStateChanged(bool dragging) {
    if (_isTrimDragging == dragging) return;
    _isTrimDragging = dragging;
    if (!dragging && _rangeChangedDuringTrimDrag) {
      _rangeChangedDuringTrimDrag = false;
      _resetPreviewForCommittedRange();
    }
  }

  Future<void> _togglePreview() async {
    final player = _player;
    if (!_ready ||
        player == null ||
        widget.isSending ||
        _isRangeOperationPending) {
      return;
    }

    final shouldPlay = !player.value.isPlaying;
    final generation = ++_playbackCommandGeneration;
    _isRangeOperationPending = true;
    try {
      await _enqueuePlayerOperation(player, generation, () async {
        await player.pause();
        if (!_isCurrentPlayerCommand(player, generation)) return;

        if (shouldPlay) {
          // Always start at the selected beginning so a previous full-source
          // position cannot leak outside the current trim range.
          await player.seekTo(Duration(milliseconds: _start));
          if (!_isCurrentPlayerCommand(player, generation)) return;
          _lastPosition = _start;
          _isRangeOperationPending = false;
          await player.play();
          if (!_isCurrentPlayerCommand(player, generation)) return;
        } else {
          _isRangeOperationPending = false;
        }

        if (mounted) setState(() {});
      });
    } catch (error) {
      if (_isCurrentPlayerCommand(player, generation)) {
        _isRangeOperationPending = false;
        setState(() => _previewError = error.toString());
      }
    }
  }

  void _changeStart(int next) {
    if (widget.isSending) return;
    final minimumGap = math.min(1000, _duration);
    final value = next.clamp(0, math.max(0, _end - minimumGap)).toInt();
    widget.onRangeChanged(value, _end);
  }

  void _changeEnd(int next) {
    if (widget.isSending) return;
    final minimumGap = math.min(1000, _duration);
    final value = next.clamp(math.min(_duration, _start + minimumGap), _duration).toInt();
    widget.onRangeChanged(_start, value);
  }

  @override
  void dispose() {
    _initializationGeneration++;
    _playbackCommandGeneration++;
    final player = _player;
    player?.removeListener(_onPlayerChanged);
    if (player != null) unawaited(player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    final readyPlayer = _ready &&
            player != null &&
            player.value.isInitialized &&
            player.value.size.width > 0 &&
            player.value.size.height > 0
        ? player
        : null;
    final previewChild = readyPlayer == null
        ? null
        : FittedBox(
            fit: BoxFit.cover,
            child: SizedBox(
              width: readyPlayer.value.size.width,
              height: readyPlayer.value.size.height,
              child: VideoPlayer(readyPlayer),
            ),
          );

    return VideoNoteFloatingPreviewLayout(
      preview: Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 5),
        child: Center(
          child: VideoNoteCircularPreview(
            key: const ValueKey<String>('video-note-trim-preview-circle'),
            child: previewChild,
            isStarting: _preparing,
            placeholderIcon: Icons.videocam_rounded,
          ),
        ),
      ),
      controls: VideoNoteTrimBar(
        durationMilliseconds: _duration,
        startMilliseconds: _start,
        endMilliseconds: _end,
        framePaths: widget.framePaths,
        positionMilliseconds: _position,
        isPlaying: _ready && player?.value.isPlaying == true,
        isPreparingPreview: _preparing,
        previewAvailable: _ready && _previewError == null,
        isSending: widget.isSending,
        onStartChanged: _changeStart,
        onEndChanged: _changeEnd,
        onDragStateChanged: _handleTrimDragStateChanged,
        onPreview: _togglePreview,
        onDiscard: widget.onDiscard,
        onSend: widget.onSend,
      ),
    );
  }
}

/// Presentation-only capsule. Keeping it separate makes the Voice/Video trim
/// parity testable without invoking the platform video-player plugin.
class VideoNoteTrimBar extends StatefulWidget {
  const VideoNoteTrimBar({
    super.key,
    required this.durationMilliseconds,
    required this.startMilliseconds,
    required this.endMilliseconds,
    required this.framePaths,
    required this.positionMilliseconds,
    required this.isPlaying,
    required this.isPreparingPreview,
    required this.previewAvailable,
    required this.isSending,
    required this.onStartChanged,
    required this.onEndChanged,
    required this.onPreview,
    required this.onDiscard,
    required this.onSend,
    this.onDragStateChanged,
  });

  final int durationMilliseconds;
  final int startMilliseconds;
  final int endMilliseconds;
  final List<String> framePaths;
  final int positionMilliseconds;
  final bool isPlaying;
  final bool isPreparingPreview;
  final bool previewAvailable;
  final bool isSending;
  final ValueChanged<int> onStartChanged;
  final ValueChanged<int> onEndChanged;
  final VoidCallback onPreview;
  final VoidCallback onDiscard;
  final VoidCallback onSend;
  final ValueChanged<bool>? onDragStateChanged;

  @override
  State<VideoNoteTrimBar> createState() => _VideoNoteTrimBarState();
}

enum _VideoNoteTrimHandle { start, end }

class _VideoNoteTrimBarState extends State<VideoNoteTrimBar> {
  int _draftStartMilliseconds = 0;
  int _draftEndMilliseconds = 1;
  _VideoNoteTrimHandle? _activeTrimHandle;
  double _trimGrabOffset = 0;
  double _trimUsableWidth = 1;

  int get _duration => math.max(1, widget.durationMilliseconds).toInt();
  int get _start => _draftStartMilliseconds.clamp(0, _duration).toInt();
  int get _end => _draftEndMilliseconds.clamp(_start, _duration).toInt();
  int get _selectedDuration => math.max(0, _end - _start).toInt();

  @override
  void initState() {
    super.initState();
    _draftStartMilliseconds = widget.startMilliseconds;
    _draftEndMilliseconds = widget.endMilliseconds;
  }

  @override
  void didUpdateWidget(covariant VideoNoteTrimBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_activeTrimHandle == null) {
      _draftStartMilliseconds = widget.startMilliseconds;
      _draftEndMilliseconds = widget.endMilliseconds;
    }
  }

  void _beginTrimDrag(
    DragStartDetails details, {
    required double trackWidth,
    required double handleWidth,
  }) {
    if (widget.isSending) return;
    final usableWidth = math.max(1.0, trackWidth - handleWidth).toDouble();
    final startLeft = (_start / _duration * usableWidth)
        .clamp(0.0, usableWidth)
        .toDouble();
    final endLeft = (_end / _duration * usableWidth)
        .clamp(0.0, usableWidth)
        .toDouble();
    final pointerX = details.localPosition.dx;
    final startDistance = (pointerX - startLeft - handleWidth / 2).abs();
    final endDistance = (pointerX - endLeft - handleWidth / 2).abs();
    if (math.min(startDistance, endDistance) > handleWidth / 2 + 4) return;

    final selected = startDistance <= endDistance
        ? _VideoNoteTrimHandle.start
        : _VideoNoteTrimHandle.end;
    final selectedLeft = selected == _VideoNoteTrimHandle.start ? startLeft : endLeft;
    setState(() {
      _activeTrimHandle = selected;
      _trimGrabOffset = pointerX - selectedLeft;
      _trimUsableWidth = usableWidth;
    });
    widget.onDragStateChanged?.call(true);
  }

  void _updateTrimDrag(DragUpdateDetails details) {
    final activeHandle = _activeTrimHandle;
    if (activeHandle == null || widget.isSending) return;
    final nextLeft = details.localPosition.dx - _trimGrabOffset;
    final candidate = (nextLeft / _trimUsableWidth * _duration).round();
    final minimumGap = math.min(1000, _duration);

    if (activeHandle == _VideoNoteTrimHandle.start) {
      final nextStart = candidate.clamp(0, math.max(0, _end - minimumGap)).toInt();
      if (nextStart == _start) return;
      setState(() => _draftStartMilliseconds = nextStart);
      widget.onStartChanged(nextStart);
      return;
    }

    final nextEnd = candidate
        .clamp(math.min(_duration, _start + minimumGap), _duration)
        .toInt();
    if (nextEnd == _end) return;
    setState(() => _draftEndMilliseconds = nextEnd);
    widget.onEndChanged(nextEnd);
  }

  void _endTrimDrag() {
    if (_activeTrimHandle == null) return;
    setState(() => _activeTrimHandle = null);
    widget.onDragStateChanged?.call(false);
  }

  String _time(int milliseconds) {
    final seconds = math.max(0, milliseconds ~/ 1000).toInt();
    return '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  Widget _trimHandle({
    required Key key,
    required String label,
  }) {
    return Semantics(
      key: key,
      label: label,
      slider: true,
      child: Center(
        child: Container(
          width: 2.5,
          height: 23,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(.96),
            borderRadius: BorderRadius.circular(3),
            boxShadow: [
              BoxShadow(color: Colors.black.withOpacity(.22), blurRadius: 2),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final themeColors = ZenoraThemeColors.of(context);
    final startFraction = (_start / _duration).clamp(0.0, 1.0).toDouble();
    final endFraction = (_end / _duration).clamp(0.0, 1.0).toDouble();
    final playbackFraction =
        (widget.positionMilliseconds / _duration).clamp(0.0, 1.0).toDouble();

    return Container(
      key: const ValueKey<String>('video-note-trim-editor'),
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
      decoration: BoxDecoration(
        color: themeColors.surfaceSecondary,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: themeColors.inputBorder),
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          children: [
            _TrimAction(
              key: const ValueKey<String>('video-note-trim-discard'),
              background: themeColors.selectionSurface,
              foregroundColor: themeColors.primaryAccent,
              icon: Icons.delete_outline_rounded,
              tooltip: 'Discard video message',
              onTap: widget.isSending ? null : widget.onDiscard,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final trackWidth = math.max(1.0, constraints.maxWidth).toDouble();
                  const handleWidth = 48.0;
                  final usableWidth = math.max(1.0, trackWidth - handleWidth).toDouble();
                  final maxHandleLeft = math.max(0.0, trackWidth - handleWidth).toDouble();
                  final startLeft = (startFraction * usableWidth)
                      .clamp(0.0, maxHandleLeft).toDouble();
                  final endLeft = (endFraction * usableWidth)
                      .clamp(0.0, maxHandleLeft).toDouble();
                  final selectedLeft = (startLeft + handleWidth / 2)
                      .clamp(0.0, trackWidth).toDouble();
                  final selectedRight = (endLeft + handleWidth / 2)
                      .clamp(selectedLeft, trackWidth).toDouble();
                  final playheadLeft = (playbackFraction * usableWidth + handleWidth / 2)
                      .clamp(0.0, trackWidth - 2).toDouble();

                  return SizedBox(
                    key: const ValueKey<String>('video-note-trim-filmstrip'),
                    height: 44,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragStart: widget.isSending
                          ? null
                          : (details) => _beginTrimDrag(
                                details,
                                trackWidth: trackWidth,
                                handleWidth: handleWidth,
                              ),
                      onHorizontalDragUpdate:
                          widget.isSending ? null : _updateTrimDrag,
                      onHorizontalDragEnd:
                          widget.isSending ? null : (_) => _endTrimDrag(),
                      onHorizontalDragCancel: _endTrimDrag,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                        Positioned(
                          left: handleWidth / 2,
                          right: handleWidth / 2,
                          top: 0,
                          bottom: 0,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(22),
                            child: widget.framePaths.isEmpty
                                ? const ColoredBox(color: Color(0xFF30343D))
                                : Row(
                                    children: [
                                      for (final frame in widget.framePaths)
                                        Expanded(
                                          child: Image.file(
                                            File(frame),
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, __, ___) =>
                                                const ColoredBox(color: Color(0xFF30343D)),
                                          ),
                                        ),
                                    ],
                                  ),
                          ),
                        ),
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: selectedLeft,
                          child: IgnorePointer(
                            child: ColoredBox(color: Colors.black.withOpacity(.58)),
                          ),
                        ),
                        Positioned(
                          left: selectedRight,
                          right: 0,
                          top: 0,
                          bottom: 0,
                          child: IgnorePointer(
                            child: ColoredBox(color: Colors.black.withOpacity(.58)),
                          ),
                        ),
                        Positioned(
                          left: selectedLeft,
                          width: math.max(0.0, selectedRight - selectedLeft).toDouble(),
                          top: 1,
                          bottom: 1,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: Colors.white.withOpacity(.88),
                                  width: 1.6,
                                ),
                                borderRadius: BorderRadius.circular(5),
                              ),
                            ),
                          ),
                        ),
                        if (widget.previewAvailable &&
                            playbackFraction >= startFraction &&
                            playbackFraction <= endFraction)
                          Positioned(
                            left: playheadLeft,
                            top: 4,
                            bottom: 4,
                            child: IgnorePointer(
                              child: Container(
                                width: 2,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(2),
                                  boxShadow: const [
                                    BoxShadow(color: Colors.black38, blurRadius: 2),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        Positioned(
                          left: startLeft,
                          top: 0,
                          bottom: 0,
                          width: handleWidth,
                          child: _trimHandle(
                            key: const ValueKey<String>('video-note-trim-start-handle'),
                            label: 'Trim start',
                          ),
                        ),
                        Positioned(
                          left: endLeft,
                          top: 0,
                          bottom: 0,
                          width: handleWidth,
                          child: _trimHandle(
                            key: const ValueKey<String>('video-note-trim-end-handle'),
                            label: 'Trim end',
                          ),
                        ),
                        Positioned.fill(
                          child: Center(
                            child: Material(
                              color: Colors.black.withOpacity(.34),
                              borderRadius: BorderRadius.circular(20),
                              child: InkWell(
                                key: const ValueKey<String>('video-note-trim-preview-button'),
                                borderRadius: BorderRadius.circular(20),
                                onTap: widget.previewAvailable && !widget.isSending ? widget.onPreview : null,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 5,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (widget.isPreparingPreview && !widget.previewAvailable)
                                        const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                          ),
                                        )
                                      else
                                        Icon(
                                          widget.isPlaying
                                              ? Icons.pause_rounded
                                              : Icons.play_arrow_rounded,
                                          color: Colors.white,
                                          size: 19,
                                        ),
                                      const SizedBox(width: 3),
                                      Text(
                                        _time(_selectedDuration),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 7),
            _TrimAction(
              key: const ValueKey<String>('video-note-trim-send'),
              background: themeColors.primaryAccent,
              foregroundColor: Colors.white,
              icon: Icons.send_rounded,
              tooltip: 'Send video message',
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

class _TrimAction extends StatelessWidget {
  const _TrimAction({
    super.key,
    required this.background,
    this.foregroundColor = Colors.white,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.child,
  });

  final Color background;
  final Color foregroundColor;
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
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 42,
            height: 42,
            child: Center(
              child: child ??
                  Icon(
                    icon,
                    color: foregroundColor,
                    size: 23,
                  ),
            ),
          ),
        ),
      ),
    );
  }
}
