import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'zenora_media_playback_focus.dart';
import 'zenora_media_playback_queue_service.dart';
import 'zenora_video_note_playback_service.dart';

/// App-wide native voice playback owner. A single AudioPlayer prevents
/// overlapping voice messages and survives message-list widget recycling.
class ZenoraVoicePlaybackService {
  ZenoraVoicePlaybackService._() {
    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed && !_advancingQueue) {
        _advancingQueue = true;
        unawaited(
          ZenoraMediaPlaybackQueueService.instance
              .playNextAfterCompletion()
              .whenComplete(() => _advancingQueue = false),
        );
      }
    });
    ZenoraMediaPlaybackQueueService.instance.registerHandler(
      ZenoraMediaQueueKind.voice,
      _playQueuedVoice,
    );
  }

  static final ZenoraVoicePlaybackService instance =
      ZenoraVoicePlaybackService._();

  /// Ensures the queue handler is registered before any lazy message bubble
  /// has been built.
  static void ensureInitialized() {
    instance;
  }

  final AudioPlayer _player = AudioPlayer();
  final ValueNotifier<String?> activeMessageKey = ValueNotifier<String?>(null);
  String? _loadedPath;
  bool _advancingQueue = false;

  /// Called before a voice starts so voice and music never overlap.
  Future<void> Function()? beforeVoicePlayback;

  AudioPlayer get player => _player;
  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<PlayerState> get playerStateStream => _player.playerStateStream;
  String? get activeFilePath => _loadedPath;

  bool isActive(String messageKey) => activeMessageKey.value == messageKey;

  Future<void> togglePlay({
    required String messageKey,
    required String filePath,
  }) async {
    if (!(isActive(messageKey) && _player.playing)) {
      await beforeVoicePlayback?.call();
      await ZenoraVideoNotePlaybackService.instance.pauseForAudio();
      ZenoraMediaPlaybackFocus.activate(ZenoraActiveMediaKind.voice);
    }
    if (isActive(messageKey) && _loadedPath == filePath) {
      if (_player.playing) {
        await _player.pause();
        return;
      }
      if (_player.processingState == ProcessingState.completed) {
        await _player.seek(Duration.zero);
      }
      _startPlayback();
      return;
    }

    await _loadSource(messageKey: messageKey, filePath: filePath);
    _startPlayback();
  }

  /// Pauses voice playback when a music track starts.
  Future<void> pauseForMusic() async {
    if (_player.playing) await _player.pause();
  }

  /// Pauses the voice player when a Video Note takes playback focus.
  Future<void> pauseForVideoNote() async {
    if (_player.playing) await _player.pause();
  }

  /// Toggles the currently selected voice without needing its bubble to remain mounted.
  Future<void> toggleActivePlayback() async {
    final key = activeMessageKey.value;
    final path = _loadedPath;
    if (key == null || path == null) return;
    if (_player.playing) {
      await _player.pause();
      return;
    }
    await beforeVoicePlayback?.call();
    await ZenoraVideoNotePlaybackService.instance.pauseForAudio();
    ZenoraMediaPlaybackFocus.activate(ZenoraActiveMediaKind.voice);
    if (_player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero);
    }
    _startPlayback();
  }

  Future<void> seekActive(Duration position) async {
    final key = activeMessageKey.value;
    final path = _loadedPath;
    if (key == null || path == null) return;
    await seekTo(messageKey: key, filePath: path, position: position);
  }

  Future<void> stopPlayback() async {
    await _player.stop();
    _loadedPath = null;
    activeMessageKey.value = null;
    ZenoraMediaPlaybackQueueService.instance.clearActive();
    ZenoraMediaPlaybackFocus.clear(ZenoraActiveMediaKind.voice);
  }

  /// Seeking can initialize a paused source, but never starts playback.
  Future<void> seekTo({
    required String messageKey,
    required String filePath,
    required Duration position,
  }) async {
    if (!isActive(messageKey) || _loadedPath != filePath) {
      await _loadSource(messageKey: messageKey, filePath: filePath);
    }
    final duration = _player.duration;
    final Duration safePosition;
    if (duration != null && position > duration) {
      safePosition = duration;
    } else if (position < Duration.zero) {
      safePosition = Duration.zero;
    } else {
      safePosition = position;
    }
    await _player.seek(safePosition);
  }

  Future<void> _loadSource({
    required String messageKey,
    required String filePath,
  }) async {
    await ZenoraVideoNotePlaybackService.instance.pauseForAudio();
    await _player.stop();
    await _player.setFilePath(filePath);
    _loadedPath = filePath;
    activeMessageKey.value = messageKey;
    ZenoraMediaPlaybackQueueService.instance.setActiveByMessageKey(
      messageKey,
      ZenoraMediaQueueKind.voice,
      filePath: filePath,
    );
  }

  Future<void> _playQueuedVoice(ZenoraMediaQueueItem item) async {
    var path = item.filePath.trim();
    if (path.isEmpty || !await File(path).exists()) {
      final url = item.downloadUrl.trim();
      if (url.isEmpty) {
        throw StateError('The next voice message has no download URL.');
      }
      final cacheKey = 'voice-${item.roomId}-${item.messageId}';
      path = await ZenoraApiClient.instance.cachedProtectedMediaPath(
            url: url,
            cacheKey: cacheKey,
            fileName: item.fileName,
          ) ??
          await ZenoraApiClient.instance.downloadProtectedMedia(
            url: url,
            fileName: item.fileName,
            cacheKey: cacheKey,
            cancelToken: CancelToken(),
          );
    }
    final file = File(path);
    if (!await file.exists() || await file.length() <= 0) {
      throw StateError('The next voice message is not available locally.');
    }

    await beforeVoicePlayback?.call();
    await _loadSource(messageKey: item.messageKey, filePath: path);
    ZenoraMediaPlaybackFocus.activate(ZenoraActiveMediaKind.voice);
    _startPlayback();
  }

  void _startPlayback() {
    // play() completes only after the track ends; do not await it from a tap.
    unawaited(_player.play().catchError((Object error) {
      debugPrint('Zenora voice playback failed: ' + error.toString());
    }));
  }
}
