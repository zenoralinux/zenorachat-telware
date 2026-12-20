import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:video_player/video_player.dart';

import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_media_playback_focus.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_video_note_playback_service.dart';

/// App-level floating Video Note surface. It borrows the active controller;
/// it never creates another player or decoder.
class ZenoraVideoNotePipOverlay extends StatefulWidget {
  const ZenoraVideoNotePipOverlay({
    super.key,
    required this.router,
  });

  final GoRouter router;

  @override
  State<ZenoraVideoNotePipOverlay> createState() =>
      _ZenoraVideoNotePipOverlayState();
}

class _ZenoraVideoNotePipOverlayState
    extends State<ZenoraVideoNotePipOverlay> {
  static const double _diameter = 84;
  static const double _edgeInset = 12;

  final GlobalKey _layoutKey = GlobalKey();
  Offset? _topLeft;
  bool _dragging = false;

  Offset _defaultPosition(Size size) => Offset(
        math.max(_edgeInset, size.width - _diameter - _edgeInset).toDouble(),
        (size.height * .38)
            .clamp(_edgeInset, math.max(_edgeInset, size.height - _diameter - _edgeInset))
            .toDouble(),
      );

  Offset _clampPosition(Offset value, Size size) => Offset(
        value.dx
            .clamp(_edgeInset, math.max(_edgeInset, size.width - _diameter - _edgeInset))
            .toDouble(),
        value.dy
            .clamp(_edgeInset, math.max(_edgeInset, size.height - _diameter - _edgeInset))
            .toDouble(),
      );

  Offset _globalToTopLeft(Offset global, Size size) {
    final box = _layoutKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) {
      return _defaultPosition(size);
    }
    return _clampPosition(
      box.globalToLocal(global) - const Offset(_diameter / 2, _diameter / 2),
      size,
    );
  }

  void _startDrag(LongPressStartDetails details, Size size) {
    HapticFeedback.selectionClick();
    setState(() {
      _dragging = true;
      _topLeft = _globalToTopLeft(details.globalPosition, size);
    });
  }

  void _updateDrag(LongPressMoveUpdateDetails details, Size size) {
    setState(() {
      _topLeft = _globalToTopLeft(details.globalPosition, size);
    });
  }

  void _endDrag(LongPressEndDetails details, Size size) {
    final current = _topLeft ?? _defaultPosition(size);
    final left = current.dx + _diameter / 2 < size.width / 2;
    final snappedX = left
        ? _edgeInset
        : math.max(_edgeInset, size.width - _diameter - _edgeInset).toDouble();
    setState(() {
      _dragging = false;
      _topLeft = _clampPosition(
        Offset(snappedX, current.dy),
        size,
      );
    });
    HapticFeedback.selectionClick();
  }

  Future<void> _openSource(
    BuildContext context,
    ZenoraVideoNoteSession session,
  ) async {
    if (session.roomId.trim().isEmpty) return;
    await widget.router.push(
      Routes.chatScreen,
      extra: <String, Object>{
        'chat_id': session.roomId,
        'message_id': session.messageId,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final service = ZenoraVideoNotePlaybackService.instance;
    return SafeArea(
      child: LayoutBuilder(
        key: _layoutKey,
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          return ValueListenableBuilder<ZenoraVideoNoteSession?>(
            valueListenable: service.sessionNotifier,
            builder: (context, session, _) {
              if (session == null) return const SizedBox.shrink();
              return ValueListenableBuilder<ZenoraActiveMediaKind?>(
                valueListenable: ZenoraMediaPlaybackFocus.activeKind,
                builder: (context, activeKind, _) {
                  return ValueListenableBuilder<int>(
                    valueListenable: service.revisionNotifier,
                    builder: (context, revision, _) {
                      final controller = service.controller;
                      if (activeKind != ZenoraActiveMediaKind.videoNote ||
                          (session.inlineVisible && session.routeCurrent) ||
                          controller == null ||
                          !controller.value.isInitialized) {
                        return const SizedBox.shrink();
                      }

                      final position = _topLeft == null
                          ? _defaultPosition(size)
                          : _clampPosition(_topLeft!, size);
                      final durationMs =
                          controller.value.duration.inMilliseconds;
                      final progress = durationMs > 0
                          ? (controller.value.position.inMilliseconds /
                                  durationMs)
                              .clamp(0.0, 1.0)
                              .toDouble()
                          : 0.0;
                      final playing = controller.value.isPlaying;

                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          AnimatedPositioned(
                            duration: _dragging
                                ? Duration.zero
                                : const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            left: position.dx,
                            top: position.dy,
                            width: _diameter,
                            height: _diameter,
                            child: GestureDetector(
                              key: const ValueKey<String>('zenora-video-note-pip'),
                              behavior: HitTestBehavior.opaque,
                              onTap: () => unawaited(service.togglePlayback()),
                              onDoubleTap: () => unawaited(_openSource(context, session)),
                              onLongPressStart: (details) =>
                                  _startDrag(details, size),
                              onLongPressMoveUpdate: (details) =>
                                  _updateDrag(details, size),
                              onLongPressEnd: (details) =>
                                  _endDrag(details, size),
                              child: AnimatedScale(
                                duration: const Duration(milliseconds: 140),
                                scale: _dragging ? 1.06 : 1,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withOpacity(.28),
                                        blurRadius: _dragging ? 20 : 13,
                                        offset: const Offset(0, 5),
                                      ),
                                    ],
                                  ),
                                  child: ClipOval(
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        VideoPlayer(controller),
                                        DecoratedBox(
                                          decoration: BoxDecoration(
                                            color: Colors.black.withOpacity(
                                              playing ? .10 : .28,
                                            ),
                                          ),
                                        ),
                                        Center(
                                          child: DecoratedBox(
                                            decoration: BoxDecoration(
                                              color: Colors.black.withOpacity(.48),
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: Colors.white.withOpacity(.25),
                                                width: 1,
                                              ),
                                            ),
                                            child: SizedBox(
                                              width: 34,
                                              height: 34,
                                              child: Icon(
                                                playing
                                                    ? Icons.pause_rounded
                                                    : Icons.play_arrow_rounded,
                                                color: Colors.white,
                                                size: 23,
                                              ),
                                            ),
                                          ),
                                        ),
                                        Positioned.fill(
                                          child: Padding(
                                            padding: const EdgeInsets.all(1.5),
                                            child: CircularProgressIndicator(
                                              value: progress,
                                              strokeWidth: 2.5,
                                              backgroundColor:
                                                  Colors.white.withOpacity(.32),
                                              valueColor:
                                                  const AlwaysStoppedAnimation<Color>(
                                                Color(0xFF61B8F4),
                                              ),
                                            ),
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
                      );
                    },
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
