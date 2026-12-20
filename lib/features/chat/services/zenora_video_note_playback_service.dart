import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

import 'zenora_media_playback_focus.dart';

@immutable
class ZenoraVideoNoteSession {
  const ZenoraVideoNoteSession({
    required this.messageKey,
    required this.roomId,
    required this.messageId,
    required this.filePath,
    required this.thumbnailUrl,
    required this.caption,
    required this.durationSeconds,
    required this.inlineVisible,
  });

  final String messageKey;
  final String roomId;
  final String messageId;
  final String filePath;
  final String thumbnailUrl;
  final String caption;
  final int durationSeconds;
  final bool inlineVisible;

  ZenoraVideoNoteSession copyWith({bool? inlineVisible}) {
    return ZenoraVideoNoteSession(
      messageKey: messageKey,
      roomId: roomId,
      messageId: messageId,
      filePath: filePath,
      thumbnailUrl: thumbnailUrl,
      caption: caption,
      durationSeconds: durationSeconds,
      inlineVisible: inlineVisible ?? this.inlineVisible,
    );
  }
}

/// Owns the one active Video Note controller for the entire app.
///
/// The chat bubble and the global PiP surface borrow the same controller. A
/// message-row dispose therefore detaches its view but does not stop playback.
class ZenoraVideoNotePlaybackService {
  ZenoraVideoNotePlaybackService._();

  static final ZenoraVideoNotePlaybackService instance =
      ZenoraVideoNotePlaybackService._();

  final ValueNotifier<ZenoraVideoNoteSession?> sessionNotifier =
      ValueNotifier<ZenoraVideoNoteSession?>(null);
  final ValueNotifier<int> revisionNotifier = ValueNotifier<int>(0);

  VideoPlayerController? _controller;
  bool _ownerAttached = false;

  VideoPlayerController? get controller => _controller;
  String? get activeFilePath => sessionNotifier.value?.filePath;
  bool get isPlaying => _controller?.value.isPlaying ?? false;

  VideoPlayerController? controllerFor(String messageKey) {
    if (sessionNotifier.value?.messageKey != messageKey) return null;
    final value = _controller;
    return value != null && value.value.isInitialized ? value : null;
  }

  bool isActiveController(VideoPlayerController? value) =>
      value != null && identical(_controller, value);

  bool isActiveMessage(String messageKey) =>
      messageKey.isNotEmpty && sessionNotifier.value?.messageKey == messageKey;

  void attachOwner(String messageKey) {
    if (!isActiveMessage(messageKey)) return;
    _ownerAttached = true;
    _setInlineVisible(false);
  }

  void detachOwner(String messageKey) {
    if (!isActiveMessage(messageKey)) return;
    _ownerAttached = false;
    _setInlineVisible(false);
  }

  void setInlineVisible(String messageKey, bool visible) {
    if (!isActiveMessage(messageKey)) return;
    _setInlineVisible(visible);
  }

  void _setInlineVisible(bool visible) {
    final current = sessionNotifier.value;
    if (current == null || current.inlineVisible == visible) return;
    sessionNotifier.value = current.copyWith(inlineVisible: visible);
    _notify();
  }

  Future<void> activate({
    required VideoPlayerController controller,
    required String messageKey,
    required String roomId,
    required String messageId,
    required String filePath,
    String? thumbnailUrl,
    String? caption,
    int? durationSeconds,
  }) async {
    final previous = _controller;
    if (previous != null && !identical(previous, controller)) {
      previous.removeListener(_handleControllerChanged);
      try {
        await previous.pause();
      } catch (_) {
        // The previous message may already have been disposed by the list.
      }
      if (!_ownerAttached) {
        try {
          await previous.dispose();
        } catch (_) {
          // A route transition can race a platform-controller teardown.
        }
      }
    }

    _controller = controller;
    _ownerAttached = true;
    sessionNotifier.value = ZenoraVideoNoteSession(
      messageKey: messageKey,
      roomId: roomId,
      messageId: messageId,
      filePath: filePath,
      thumbnailUrl: (thumbnailUrl ?? '').trim(),
      caption: (caption ?? '').trim(),
      durationSeconds: durationSeconds ?? 0,
      inlineVisible: true,
    );
    controller.removeListener(_handleControllerChanged);
    controller.addListener(_handleControllerChanged);
    ZenoraMediaPlaybackFocus.activate(ZenoraActiveMediaKind.videoNote);
    _notify();
  }

  Future<void> pauseForAudio() async {
    final active = _controller;
    if (active == null) return;
    try {
      if (active.value.isPlaying) await active.pause();
    } catch (_) {
      // Ignore teardown races while the app changes routes.
    }
    _notify();
  }

  Future<void> togglePlayback() async {
    final active = _controller;
    if (active == null || !active.value.isInitialized) return;
    ZenoraMediaPlaybackFocus.activate(ZenoraActiveMediaKind.videoNote);
    if (active.value.isPlaying) {
      await active.pause();
      return;
    }
    if (active.value.isCompleted) {
      await active.seekTo(Duration.zero);
    }
    await active.play();
  }

  Future<void> stop() async {
    final active = _controller;
    _controller = null;
    _ownerAttached = false;
    active?.removeListener(_handleControllerChanged);
    sessionNotifier.value = null;
    ZenoraMediaPlaybackFocus.clear(ZenoraActiveMediaKind.videoNote);
    _notify();
    if (active != null) {
      try {
        await active.pause();
      } catch (_) {}
      try {
        await active.dispose();
      } catch (_) {}
    }
  }

  /// Inactive bubbles release their own controller. The active bubble only
  /// detaches so its controller can continue in the global PiP surface.
  void release(VideoPlayerController? controller, String messageKey) {
    if (controller == null) return;
    if (isActiveController(controller) && isActiveMessage(messageKey)) {
      detachOwner(messageKey);
      return;
    }
    unawaited(controller.dispose());
  }

  void _handleControllerChanged() => _notify();

  void _notify() {
    revisionNotifier.value++;
  }
}
