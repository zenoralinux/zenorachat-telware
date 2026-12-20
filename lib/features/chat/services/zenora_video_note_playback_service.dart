import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';

import 'zenora_media_playback_focus.dart';
import 'zenora_media_playback_queue_service.dart';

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
    required this.routeCurrent,
  });

  final String messageKey;
  final String roomId;
  final String messageId;
  final String filePath;
  final String thumbnailUrl;
  final String caption;
  final int durationSeconds;
  final bool inlineVisible;
  final bool routeCurrent;

  ZenoraVideoNoteSession copyWith({
    bool? inlineVisible,
    bool? routeCurrent,
  }) {
    return ZenoraVideoNoteSession(
      messageKey: messageKey,
      roomId: roomId,
      messageId: messageId,
      filePath: filePath,
      thumbnailUrl: thumbnailUrl,
      caption: caption,
      durationSeconds: durationSeconds,
      inlineVisible: inlineVisible ?? this.inlineVisible,
      routeCurrent: routeCurrent ?? this.routeCurrent,
    );
  }
}

/// Owns the one active Video Note controller for the entire app.
///
/// The chat bubble and the global PiP surface borrow the same controller. A
/// message-row dispose therefore detaches its view but does not stop playback.
class ZenoraVideoNotePlaybackService {
  ZenoraVideoNotePlaybackService._() {
    ZenoraMediaPlaybackQueueService.instance.registerHandler(
      ZenoraMediaQueueKind.videoNote,
      _playQueuedVideoNote,
    );
  }

  static final ZenoraVideoNotePlaybackService instance =
      ZenoraVideoNotePlaybackService._();

  /// Ensures the Video Note queue handler exists even when its bubble is
  /// outside the current ListView cache extent.
  static void ensureInitialized() {
    instance;
  }

  final ValueNotifier<ZenoraVideoNoteSession?> sessionNotifier =
      ValueNotifier<ZenoraVideoNoteSession?>(null);
  final ValueNotifier<int> revisionNotifier = ValueNotifier<int>(0);

  VideoPlayerController? _controller;
  bool _ownerAttached = false;
  bool _advancingQueue = false;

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
    _setInlineVisible(true);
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

  void setRouteCurrent(String messageKey, bool current) {
    if (!isActiveMessage(messageKey)) return;
    final session = sessionNotifier.value;
    if (session == null || session.routeCurrent == current) return;
    sessionNotifier.value = session.copyWith(routeCurrent: current);
    _notify();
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
    bool inlineVisible = true,
    bool ownerAttached = true,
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
    _ownerAttached = ownerAttached;
    sessionNotifier.value = ZenoraVideoNoteSession(
      messageKey: messageKey,
      roomId: roomId,
      messageId: messageId,
      filePath: filePath,
      thumbnailUrl: (thumbnailUrl ?? '').trim(),
      caption: (caption ?? '').trim(),
      durationSeconds: durationSeconds ?? 0,
      inlineVisible: inlineVisible,
      routeCurrent: true,
    );
    ZenoraMediaPlaybackQueueService.instance.setActiveByMessageKey(
      messageKey,
      ZenoraMediaQueueKind.videoNote,
      filePath: filePath,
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
    if (!identical(_controller, active)) return;

    // Audio has taken playback focus. Release the video decoder and clear the
    // old PiP session instead of retaining a paused controller in memory.
    _controller = null;
    _ownerAttached = false;
    active.removeListener(_handleControllerChanged);
    sessionNotifier.value = null;
    ZenoraMediaPlaybackFocus.clear(ZenoraActiveMediaKind.videoNote);
    _notify();
    try {
      await active.dispose();
    } catch (_) {
      // The decoder may already be closing during a route transition.
    }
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

  void _handleControllerChanged() {
    _notify();
    final active = _controller;
    if (active == null ||
        !active.value.isInitialized ||
        !active.value.isCompleted ||
        _advancingQueue) {
      return;
    }
    _advancingQueue = true;
    unawaited(
      ZenoraMediaPlaybackQueueService.instance
          .playNextAfterCompletion()
          .then((advanced) async {
        if (!advanced &&
            identical(_controller, active) &&
            active.value.isCompleted) {
          try {
            await active.seekTo(Duration.zero);
          } catch (_) {
            // The final message remains paused if its decoder is being torn down.
          }
        }
      }).whenComplete(() => _advancingQueue = false),
    );
  }

  Future<void> _playQueuedVideoNote(ZenoraMediaQueueItem item) async {
    var path = item.filePath.trim();
    if (path.isEmpty || !await File(path).exists()) {
      final url = item.downloadUrl.trim();
      if (url.isEmpty) {
        throw StateError('The next Video Note has no download URL.');
      }
      path = (await downloadAndCacheVideoNote(
            url: url,
            originalFileName: item.fileName,
            cancelToken: CancelToken(),
            onReceiveProgress: (_, __) {},
          )) ??
          '';
    }
    final file = File(path);
    if (!await file.exists() || await file.length() <= 0) {
      throw StateError('The next Video Note is not available locally.');
    }

    final nextController = VideoPlayerController.file(file);
    try {
      await nextController.initialize();
      await nextController.setLooping(false);
      await nextController.setVolume(1);
      await activate(
        controller: nextController,
        messageKey: item.messageKey,
        roomId: item.roomId,
        messageId: item.messageId,
        filePath: path,
        thumbnailUrl: item.thumbnailUrl,
        caption: item.caption,
        durationSeconds: item.durationSeconds,
        inlineVisible: false,
        ownerAttached: false,
      );
      await nextController.play();
    } catch (_) {
      await nextController.dispose();
      rethrow;
    }
  }

  void _notify() {
    revisionNotifier.value++;
  }
}
