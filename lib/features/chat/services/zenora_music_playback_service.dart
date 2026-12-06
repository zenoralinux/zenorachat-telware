import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_voice_playback_service.dart';

enum ZenoraMusicRepeatMode { off, all, one }

class ZenoraMusicTrack {
  const ZenoraMusicTrack({
    required this.id,
    required this.roomId,
    required this.messageId,
    required this.messageKey,
    required this.title,
    required this.artist,
    required this.fileName,
    required this.duration,
    required this.playbackUrl,
    this.album = '',
    this.artworkUrl = '',
    this.mime = 'audio/mpeg',
    this.localPath,
    this.sizeBytes = 0,
  });

  final String id;
  final String roomId;
  final int messageId;
  final String messageKey;
  final String title;
  final String artist;
  final String album;
  final String fileName;
  final String artworkUrl;
  final String mime;
  final Duration duration;
  final String playbackUrl;
  final String? localPath;
  final int sizeBytes;

  ZenoraMusicTrack copyWith({int? messageId}) => ZenoraMusicTrack(
        id: id,
        roomId: roomId,
        messageId: messageId ?? this.messageId,
        messageKey: messageKey,
        title: title,
        artist: artist,
        album: album,
        fileName: fileName,
        artworkUrl: artworkUrl,
        mime: mime,
        duration: duration,
        playbackUrl: playbackUrl,
        localPath: localPath,
        sizeBytes: sizeBytes,
      );

  bool get hasLocalFile => (localPath ?? '').trim().isNotEmpty;
}

/// One app-wide music engine. The protected Zenora media URL is passed to
/// just_audio directly so Android's player can use HTTP range requests instead
/// of downloading the whole song before playback.
class ZenoraMusicPlaybackService extends ChangeNotifier {
  ZenoraMusicPlaybackService._() {
    _positionSubscription = _player.positionStream.listen((_) => notifyListeners());
    _durationSubscription = _player.durationStream.listen((_) => notifyListeners());
    _stateSubscription = _player.playerStateStream.listen(_onPlayerState);
  }

  static final ZenoraMusicPlaybackService instance =
      ZenoraMusicPlaybackService._();

  final AudioPlayer _player = AudioPlayer();
  final Map<String, List<ZenoraMusicTrack>> _queuesByRoom =
      <String, List<ZenoraMusicTrack>>{};
  final Set<String> _loadedRooms = <String>{};
  final Set<String> _loadingRooms = <String>{};
  final math.Random _random = math.Random();

  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<Duration?>? _durationSubscription;
  StreamSubscription<PlayerState>? _stateSubscription;

  ZenoraMusicTrack? currentTrack;
  bool isLoading = false;
  bool shuffleEnabled = false;
  ZenoraMusicRepeatMode repeatMode = ZenoraMusicRepeatMode.off;
  String? errorMessage;
  bool _completionHandled = false;
  bool _disposed = false;

  bool get isPlaying => _player.playing;
  Duration get position => _player.position;
  Duration? get duration => _player.duration;
  ProcessingState get processingState => _player.processingState;
  List<ZenoraMusicTrack> get currentQueue =>
      currentTrack == null
          ? const <ZenoraMusicTrack>[]
          : List<ZenoraMusicTrack>.unmodifiable(
              _queuesByRoom[currentTrack!.roomId] ?? const <ZenoraMusicTrack>[]);

  bool isCurrentMessage(String roomId, String messageKey, String messageId) {
    final active = currentTrack;
    if (active == null || active.roomId != roomId) return false;
    return active.messageKey == messageKey ||
        (messageId.isNotEmpty && active.messageId > 0 &&
            active.messageId.toString() == messageId);
  }

  Future<void> playMessage({
    required String roomId,
    required String messageId,
    required String messageKey,
    required AudioContent content,
  }) async {
    final client = ZenoraApiClient.instance;
    final rawDownloadUrl = (content.downloadUrl ?? '').trim();
    final publicUrl = (content.mediaUrl ?? '').trim();
    final playbackUrl = rawDownloadUrl.isNotEmpty
        ? rawDownloadUrl
        : client.mediaDownloadUrlFromPublicUrl(publicUrl);
    final localPath = (content.filePath ?? '').trim();
    final parsedMessageId = int.tryParse(messageId) ?? 0;
    final track = ZenoraMusicTrack(
      id: '$roomId:$messageKey',
      roomId: roomId,
      messageId: parsedMessageId,
      messageKey: messageKey,
      title: (content.fileName ?? '').trim().isNotEmpty
          ? content.fileName!.trim()
          : 'Music',
      artist: (content.artist ?? '').trim(),
      album: (content.album ?? '').trim(),
      fileName: (content.fileName ?? '').trim().isNotEmpty
          ? content.fileName!.trim()
          : 'music.audio',
      artworkUrl: client.resolvePublicUrl(content.artworkUrl),
      mime: (content.mime ?? 'audio/mpeg').trim(),
      duration: Duration(seconds: (content.duration ?? 0).clamp(0, 86400).toInt()),
      playbackUrl: playbackUrl,
      localPath: localPath,
      sizeBytes: content.sizeBytes ?? 0,
    );

    _upsertTrack(track);
    unawaited(loadRoomQueue(roomId));
    final active = currentTrack;
    if (active != null &&
        active.roomId == roomId &&
        (active.messageKey == messageKey ||
            (parsedMessageId > 0 && active.messageId == parsedMessageId))) {
      await togglePlayback();
      return;
    }
    await playTrack(track);
  }

  void _upsertTrack(ZenoraMusicTrack track) {
    final queue = _queuesByRoom.putIfAbsent(track.roomId, () => <ZenoraMusicTrack>[]);
    final index = queue.indexWhere((item) =>
        item.id == track.id ||
        (track.messageId > 0 && item.messageId == track.messageId));
    if (index >= 0) {
      queue[index] = track;
    } else {
      queue.add(track);
    }
    queue.sort((a, b) {
      if (a.messageId <= 0) return 1;
      if (b.messageId <= 0) return -1;
      return a.messageId.compareTo(b.messageId);
    });
  }

  Future<void> loadRoomQueue(String roomId, {bool force = false}) async {
    final key = roomId.trim();
    if (key.isEmpty || _loadingRooms.contains(key) ||
        (_loadedRooms.contains(key) && !force)) {
      return;
    }
    final roomNumber = int.tryParse(key);
    if (roomNumber == null || roomNumber <= 0) return;
    _loadingRooms.add(key);
    try {
      final fetched = <ZenoraMusicTrack>[];
      var beforeId = 0;
      for (var page = 0; page < 50; page++) {
        final payload = await ZenoraApiClient.instance.fetchMusicTracks(
          roomId: roomNumber,
          limit: 200,
          beforeId: beforeId,
        );
        final rows = payload['tracks'] as List<dynamic>;
        for (final value in rows) {
          if (value is! Map) continue;
          final row = Map<String, dynamic>.from(value);
          final messageId = int.tryParse((row['message_id'] ?? '').toString()) ?? 0;
          if (messageId <= 0) continue;
          final protectedUrl = ZenoraApiClient.instance
              .mediaDownloadUrlFromPublicUrl(row['file_url']);
          if (protectedUrl.isEmpty) continue;
          final seconds = double.tryParse((row['duration'] ?? '0').toString()) ?? 0;
          fetched.add(ZenoraMusicTrack(
            id: (row['music_id'] ?? row['id'] ?? 'music-$messageId').toString(),
            roomId: key,
            messageId: messageId,
            messageKey: messageId.toString(),
            title: (row['title'] ?? row['file_name'] ?? 'Music').toString(),
            artist: (row['artist'] ?? '').toString(),
            album: (row['album'] ?? '').toString(),
            fileName: (row['file_name'] ?? 'music.audio').toString(),
            artworkUrl: ZenoraApiClient.instance.resolvePublicUrl(
              (row['artwork_url'] ?? row['artwork_thumbnail_url'] ?? '').toString(),
            ),
            mime: (row['mime'] ?? 'audio/mpeg').toString(),
            duration: Duration(milliseconds: (seconds.clamp(0, 86400) * 1000).round()),
            playbackUrl: protectedUrl,
            sizeBytes: int.tryParse((row['size_bytes'] ?? '0').toString()) ?? 0,
          ));
        }

        final pagination = payload['pagination'] is Map
            ? Map<String, dynamic>.from(payload['pagination'] as Map)
            : <String, dynamic>{};
        final hasMore = pagination['has_more'] == true;
        final nextCursor = int.tryParse((pagination['next_cursor'] ?? '0').toString()) ?? 0;
        if (!hasMore || nextCursor <= 0 || nextCursor == beforeId) break;
        beforeId = nextCursor;
      }

      final existing = _queuesByRoom[key] ?? <ZenoraMusicTrack>[];
      final merged = <String, ZenoraMusicTrack>{};
      for (final track in fetched) {
        merged[track.messageId.toString()] = track;
      }
      for (final track in existing) {
        final identity = track.messageId > 0 ? track.messageId.toString() : track.id;
        merged.putIfAbsent(identity, () => track);
      }
      final queue = merged.values.toList()
        ..sort((a, b) => a.messageId.compareTo(b.messageId));
      _queuesByRoom[key] = queue;
      _loadedRooms.add(key);
      notifyListeners();
    } catch (error) {
      errorMessage = error.toString();
      debugPrint('Zenora music catalog load failed for room $key: $error');
      notifyListeners();
    } finally {
      _loadingRooms.remove(key);
    }
  }

  Future<void> playTrack(ZenoraMusicTrack track) async {
    if (track.playbackUrl.trim().isEmpty && !track.hasLocalFile) {
      errorMessage = 'آدرس پخش موسیقی از سرور دریافت نشد';
      notifyListeners();
      return;
    }
    isLoading = true;
    errorMessage = null;
    _completionHandled = false;
    currentTrack = track;
    notifyListeners();
    try {
      await ZenoraVoicePlaybackService.instance.stop();
      await _player.stop();
      final localPath = (track.localPath ?? '').trim();
      if (localPath.isNotEmpty && await File(localPath).exists()) {
        await _player.setFilePath(localPath);
      } else {
        final headers = await ZenoraApiClient.instance
            .authenticatedMediaHeaders(track.playbackUrl);
        await _player.setUrl(track.playbackUrl, headers: headers);
      }
      isLoading = false;
      notifyListeners();
      // play() completes only after playback finishes; do not await it here.
      unawaited(_player.play().catchError((Object error) {
        errorMessage = 'پخش موسیقی ناموفق بود: $error';
        notifyListeners();
      }));
    } catch (error) {
      isLoading = false;
      errorMessage = 'پخش موسیقی ناموفق بود: $error';
      debugPrint('Zenora music playback failed: $error');
      notifyListeners();
    }
  }

  Future<void> togglePlayback() async {
    if (currentTrack == null || isLoading) return;
    errorMessage = null;
    if (_player.playing) {
      await _player.pause();
    } else {
      if (_player.processingState == ProcessingState.completed) {
        await _player.seek(Duration.zero);
      }
      if (_player.processingState == ProcessingState.idle) {
        final track = currentTrack!;
        await playTrack(track);
        return;
      }
      unawaited(_player.play().catchError((Object error) {
        errorMessage = 'ادامهٔ پخش موسیقی ناموفق بود: $error';
        notifyListeners();
      }));
    }
    notifyListeners();
  }

  Future<void> seek(Duration target) async {
    final total = _player.duration;
    var safe = target;
    if (safe < Duration.zero) safe = Duration.zero;
    if (total != null && safe > total) safe = total;
    await _player.seek(safe);
    notifyListeners();
  }

  Future<void> seekFraction(double fraction) async {
    final total = _player.duration ?? currentTrack?.duration ?? Duration.zero;
    if (total <= Duration.zero) return;
    await seek(Duration(milliseconds:
        (total.inMilliseconds * fraction.clamp(0.0, 1.0)).round()));
  }

  Future<void> previousTrack() async {
    if (currentTrack == null) return;
    if (_player.position > const Duration(seconds: 3)) {
      await seek(Duration.zero);
      return;
    }
    final queue = await _queueForCurrentRoom();
    final index = _indexOfCurrent(queue);
    if (index > 0) {
      await playTrack(queue[index - 1]);
    } else {
      await seek(Duration.zero);
    }
  }

  Future<void> nextTrack({bool automatic = false}) async {
    if (currentTrack == null) return;
    if (automatic && repeatMode == ZenoraMusicRepeatMode.one) {
      await seek(Duration.zero);
      unawaited(_player.play());
      return;
    }
    final queue = await _queueForCurrentRoom();
    if (queue.isEmpty) return;
    final index = _indexOfCurrent(queue);
    int nextIndex;
    if (shuffleEnabled && queue.length > 1) {
      final candidates = List<int>.generate(queue.length, (value) => value)
        ..remove(index);
      nextIndex = candidates[_random.nextInt(candidates.length)];
    } else {
      nextIndex = index + 1;
      if (nextIndex >= queue.length) {
        if (repeatMode == ZenoraMusicRepeatMode.all) {
          nextIndex = 0;
        } else {
          if (automatic) {
            await _player.pause();
            notifyListeners();
          }
          return;
        }
      }
    }
    await playTrack(queue[nextIndex]);
  }

  Future<List<ZenoraMusicTrack>> _queueForCurrentRoom() async {
    final roomId = currentTrack?.roomId;
    if (roomId == null) return <ZenoraMusicTrack>[];
    if (!_loadedRooms.contains(roomId)) {
      await loadRoomQueue(roomId, force: true);
    }
    return _queuesByRoom[roomId] ?? <ZenoraMusicTrack>[];
  }

  int _indexOfCurrent(List<ZenoraMusicTrack> queue) {
    final active = currentTrack;
    if (active == null) return -1;
    return queue.indexWhere((track) =>
        track.id == active.id ||
        (active.messageId > 0 && track.messageId == active.messageId));
  }

  /// Reconciles an optimistic local music card with the server message ID
  /// without losing the currently loaded local playback source.
  void reconcileMessageId({
    required String roomId,
    required String messageKey,
    required String serverMessageId,
  }) {
    final parsed = int.tryParse(serverMessageId) ?? 0;
    if (parsed <= 0) return;
    final queue = _queuesByRoom[roomId];
    if (queue != null) {
      for (var index = 0; index < queue.length; index++) {
        final item = queue[index];
        if (item.messageKey == messageKey || item.id == '$roomId:$messageKey') {
          queue[index] = item.copyWith(messageId: parsed);
        }
      }
      queue.sort((a, b) => a.messageId.compareTo(b.messageId));
    }
    final active = currentTrack;
    if (active != null &&
        active.roomId == roomId &&
        active.messageKey == messageKey) {
      currentTrack = active.copyWith(messageId: parsed);
    }
    notifyListeners();
  }

  void toggleShuffle() {
    shuffleEnabled = !shuffleEnabled;
    notifyListeners();
  }

  void cycleRepeatMode() {
    repeatMode = switch (repeatMode) {
      ZenoraMusicRepeatMode.off => ZenoraMusicRepeatMode.all,
      ZenoraMusicRepeatMode.all => ZenoraMusicRepeatMode.one,
      ZenoraMusicRepeatMode.one => ZenoraMusicRepeatMode.off,
    };
    notifyListeners();
  }

  Future<void> pauseForVoice() async {
    if (_player.playing) {
      await _player.pause();
      notifyListeners();
    }
  }

  Future<void> stop() async {
    await _player.stop();
    currentTrack = null;
    isLoading = false;
    errorMessage = null;
    _completionHandled = false;
    notifyListeners();
  }

  void _onPlayerState(PlayerState state) {
    if (state.processingState == ProcessingState.completed) {
      if (!_completionHandled) {
        _completionHandled = true;
        unawaited(nextTrack(automatic: true));
      }
    } else {
      _completionHandled = false;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_positionSubscription?.cancel());
    unawaited(_durationSubscription?.cancel());
    unawaited(_stateSubscription?.cancel());
    unawaited(_player.dispose());
    super.dispose();
  }
}
