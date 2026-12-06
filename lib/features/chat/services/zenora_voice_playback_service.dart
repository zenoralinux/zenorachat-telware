import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

/// App-wide native voice playback owner. A single AudioPlayer prevents
/// overlapping voice messages and survives message-list widget recycling.
class ZenoraVoicePlaybackService {
  ZenoraVoicePlaybackService._();

  static final ZenoraVoicePlaybackService instance =
      ZenoraVoicePlaybackService._();

  final AudioPlayer _player = AudioPlayer();
  final ValueNotifier<String?> activeMessageKey = ValueNotifier<String?>(null);
  String? _loadedPath;

  AudioPlayer get player => _player;
  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<PlayerState> get playerStateStream => _player.playerStateStream;

  bool isActive(String messageKey) => activeMessageKey.value == messageKey;

  Future<void> togglePlay({
    required String messageKey,
    required String filePath,
  }) async {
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

  /// Stops voice playback when the shared music player takes audio focus.
  Future<void> stop() async {
    await _player.stop();
    _loadedPath = null;
    activeMessageKey.value = null;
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
    await _player.stop();
    await _player.setFilePath(filePath);
    _loadedPath = filePath;
    activeMessageKey.value = messageKey;
  }

  void _startPlayback() {
    // play() completes only after the track ends; do not await it from a tap.
    unawaited(_player.play().catchError((Object error) {
      debugPrint('Zenora voice playback failed: ' + error.toString());
    }));
  }
}
