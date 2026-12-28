import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart' as ja;

import 'zenora_music_playback_service.dart';

/// Bridges the existing Zenora music engine to Android's system MediaSession.
/// No second AudioPlayer is created: every surface controls the same engine.
class ZenoraAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  ZenoraAudioHandler(this._music) {
    _music.currentTrackNotifier.addListener(_syncMediaItem);
    _music.queueNotifier.addListener(_syncQueue);
    _music.player.playerStateStream.listen((_) => _broadcastPlaybackState());
    _music.player.playbackEventStream.listen((_) => _broadcastPlaybackState());
    _music.player.durationStream.listen((_) => _syncMediaItem());
    _syncMediaItem();
    _syncQueue();
  }

  final ZenoraMusicPlaybackService _music;

  static AudioHandler? _instance;
  static StreamSubscription<AudioInterruptionEvent>? _interruptionSubscription;
  static StreamSubscription<void>? _noisyRouteSubscription;

  static const String notificationChannelId =
      'com.example.telware_cross_platform.music';
  static const String notificationChannelName = 'Music playback';

  static Future<AudioHandler> initialize() async {
    if (_instance != null) return _instance!;
    final session = await AudioSession.instance;
    await session.configure(AudioSessionConfiguration.music());
    await _interruptionSubscription?.cancel();
    await _noisyRouteSubscription?.cancel();

    _interruptionSubscription = session.interruptionEventStream.listen((event) {
      final music = ZenoraMusicPlaybackService.instance;
      if (event.begin) {
        if (event.type == AudioInterruptionType.duck) {
          unawaited(music.setSystemDucked(true));
        } else {
          unawaited(music.pauseForSystemInterruption());
        }
      } else if (event.type == AudioInterruptionType.duck) {
        unawaited(music.setSystemDucked(false));
      } else if (event.type == AudioInterruptionType.pause) {
        unawaited(music.resumeAfterSystemInterruption());
      }
    });
    _noisyRouteSubscription = session.becomingNoisyEventStream.listen((_) {
      unawaited(ZenoraMusicPlaybackService.instance.pauseForNoisyRoute());
    });

    _instance = await AudioService.init(
      builder: () => ZenoraAudioHandler(ZenoraMusicPlaybackService.instance),
      config: const AudioServiceConfig(
        androidNotificationChannelId: notificationChannelId,
        androidNotificationChannelName: notificationChannelName,
        androidNotificationChannelDescription:
            'Controls for music playing in Zenora chat.',
        androidNotificationIcon: 'drawable/ic_zenora_music_notification',
        androidShowNotificationBadge: false,
        androidNotificationOngoing: false,
        androidNotificationClickStartsActivity: true,
        androidResumeOnClick: false,
        // Keep the media service eligible to receive Play after a pause.
        androidStopForegroundOnPause: false,
        preloadArtwork: true,
        artDownscaleWidth: 512,
        artDownscaleHeight: 512,
      ),
    );
    return _instance!;
  }

  static MediaItem mediaItemForTrack(
    ZenoraMusicTrack track, {
    Duration? duration,
  }) {
    Uri? artwork;
    final localArtworkPath = (track.artworkPath ?? '').trim();
    if (localArtworkPath.isNotEmpty && File(localArtworkPath).existsSync()) {
      artwork = Uri.file(localArtworkPath);
    } else {
      final artworkUrl = track.artworkUrl.trim();
      if (artworkUrl.isNotEmpty) artwork = Uri.tryParse(artworkUrl);
    }
    return MediaItem(
      id: track.cacheKey,
      album: track.album.trim().isEmpty ? null : track.album.trim(),
      title: track.title.trim().isEmpty ? 'Music' : track.title.trim(),
      artist: track.artist.trim().isEmpty ? null : track.artist.trim(),
      duration: duration ??
          (track.durationSeconds > 0
              ? Duration(seconds: track.durationSeconds)
              : null),
      artUri: artwork,
      extras: <String, dynamic>{
        'room_id': track.roomId,
        'message_id': track.messageId,
        'upload_id': track.uploadId,
        'cache_key': track.cacheKey,
      },
    );
  }

  static AudioProcessingState toAudioProcessingState(ja.ProcessingState state) {
    switch (state) {
      case ja.ProcessingState.idle:
        return AudioProcessingState.idle;
      case ja.ProcessingState.loading:
        return AudioProcessingState.loading;
      case ja.ProcessingState.buffering:
        return AudioProcessingState.buffering;
      case ja.ProcessingState.ready:
        return AudioProcessingState.ready;
      case ja.ProcessingState.completed:
        return AudioProcessingState.completed;
    }
  }

  bool get _hasConversationTrack {
    final track = _music.currentTrackNotifier.value;
    return track != null && track.roomId != '__attachment_preview__';
  }

  void _syncMediaItem() {
    final track = _music.currentTrackNotifier.value;
    if (track == null || track.roomId == '__attachment_preview__') {
      mediaItem.add(null);
      queue.add(const <MediaItem>[]);
      _broadcastPlaybackState();
      return;
    }
    mediaItem.add(mediaItemForTrack(track, duration: _music.player.duration));
    _syncQueue();
  }

  void _syncQueue() {
    if (!_hasConversationTrack) {
      queue.add(const <MediaItem>[]);
      _broadcastPlaybackState();
      return;
    }
    final items = _music.queueNotifier.value
        .where((track) => track.roomId != '__attachment_preview__')
        .map((track) => mediaItemForTrack(track))
        .toList(growable: false);
    queue.add(items);
    _broadcastPlaybackState();
  }

  void _broadcastPlaybackState() {
    final player = _music.player;
    final currentTrack = _music.currentTrackNotifier.value;
    final hasTrack = _hasConversationTrack;
    final currentQueue = queue.value;
    final queueIndex = currentTrack == null
        ? null
        : currentQueue.indexWhere((item) => item.id == currentTrack.cacheKey);
    final playing = hasTrack && player.playing;
    playbackState.add(
      PlaybackState(
        controls: hasTrack
            ? <MediaControl>[
                MediaControl.skipToPrevious,
                playing ? MediaControl.pause : MediaControl.play,
                MediaControl.skipToNext,
              ]
            : const <MediaControl>[],
        systemActions: hasTrack
            ? const <MediaAction>{
                MediaAction.seek,
                MediaAction.seekForward,
                MediaAction.seekBackward,
              }
            : const <MediaAction>{},
        androidCompactActionIndices:
            hasTrack ? const <int>[0, 1, 2] : const <int>[],
        processingState: hasTrack
            ? toAudioProcessingState(player.processingState)
            : AudioProcessingState.idle,
        playing: playing,
        updatePosition: player.position,
        bufferedPosition: player.bufferedPosition,
        speed: player.speed,
        queueIndex: queueIndex != null && queueIndex >= 0 ? queueIndex : null,
        repeatMode: _music.repeatMode == 'one'
            ? AudioServiceRepeatMode.one
            : (_music.repeatMode == 'all'
                ? AudioServiceRepeatMode.all
                : AudioServiceRepeatMode.none),
        shuffleMode: _music.shuffleEnabled
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
      ),
    );
  }

  @override
  Future<void> play() async {
    if (!_hasConversationTrack &&
        !await _music.restorePersistedPlayback()) return;
    await _music.resumePlayback();
  }

  @override
  Future<void> pause() => _music.pausePlayback();

  @override
  Future<void> seek(Duration position) => _music.seekTo(position);

  @override
  Future<void> skipToNext() => _music.nextTrack();

  @override
  Future<void> skipToPrevious() => _music.previousTrack();

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    final mode = switch (repeatMode) {
      AudioServiceRepeatMode.one => 'one',
      AudioServiceRepeatMode.all => 'all',
      AudioServiceRepeatMode.group => 'all',
      AudioServiceRepeatMode.none => 'off',
    };
    _music.setRepeatModeFromSystem(mode);
    _broadcastPlaybackState();
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    _music.setShuffleFromSystem(shuffleMode != AudioServiceShuffleMode.none);
    _broadcastPlaybackState();
  }

  @override
  Future<void> stop() async {
    await _music.stopPlayback();
    mediaItem.add(null);
    queue.add(const <MediaItem>[]);
    await super.stop();
  }
}
