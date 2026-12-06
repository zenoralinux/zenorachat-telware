import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_voice_playback_service.dart';

/// API booleans can arrive as JSON booleans or scalar 1/0 values on older
/// PHP deployments. Keep the queue parser tolerant without treating arbitrary
/// non-empty strings as true.
bool _zenoraApiFlag(dynamic value) {
  if (value == true || value == 1) return true;
  final normalized = (value ?? '').toString().trim().toLowerCase();
  return normalized == '1' || normalized == 'true' || normalized == 'yes';
}

/// Immutable metadata for one Zenora music attachment.
class ZenoraMusicTrack {
  const ZenoraMusicTrack({
    required this.id,
    required this.roomId,
    required this.messageId,
    required this.title,
    required this.artist,
    required this.fileName,
    required this.downloadUrl,
    this.album = '',
    this.artworkUrl = '',
    this.mime = 'audio/mpeg',
    this.sizeBytes = 0,
    this.durationSeconds = 0,
    this.filePath,
  });

  final String id;
  final String roomId;
  final String messageId;
  final String title;
  final String artist;
  final String album;
  final String fileName;
  final String downloadUrl;
  final String artworkUrl;
  final String mime;
  final int sizeBytes;
  final int durationSeconds;
  final String? filePath;

  String get cacheKey =>
      'music-${_safeKeyPart(roomId)}-${_safeKeyPart(messageId)}';

  static String _safeKeyPart(String value) {
    final cleaned =
        value.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    return cleaned.isEmpty ? 'unknown' : cleaned;
  }

  ZenoraMusicTrack copyWith({String? filePath}) {
    return ZenoraMusicTrack(
      id: id,
      roomId: roomId,
      messageId: messageId,
      title: title,
      artist: artist,
      album: album,
      fileName: fileName,
      downloadUrl: downloadUrl,
      artworkUrl: artworkUrl,
      mime: mime,
      sizeBytes: sizeBytes,
      durationSeconds: durationSeconds,
      filePath: filePath ?? this.filePath,
    );
  }

  factory ZenoraMusicTrack.fromMessage({
    required String roomId,
    required String messageId,
    required AudioContent content,
  }) {
    final client = ZenoraApiClient.instance;
    final publicUrl = (content.mediaUrl ?? '').trim();
    final explicitDownloadUrl = (content.downloadUrl ?? '').trim();
    final downloadUrl = explicitDownloadUrl.isNotEmpty
        ? explicitDownloadUrl
        : client.mediaDownloadUrlFromPublicUrl(publicUrl);
    final rawMessageId = messageId.trim().isEmpty ? 'unknown' : messageId.trim();
    final fileName = (content.fileName ?? '').trim();
    final title = (content.title ?? '').trim();
    return ZenoraMusicTrack(
      id: 'music-$rawMessageId',
      roomId: roomId,
      messageId: rawMessageId,
      title: title.isNotEmpty
          ? title
          : (fileName.isNotEmpty ? fileName : 'Music'),
      artist: (content.artist ?? '').trim(),
      album: (content.album ?? '').trim(),
      fileName: fileName.isNotEmpty ? fileName : 'music.audio',
      downloadUrl: downloadUrl,
      artworkUrl: client.resolvePublicUrl(content.artworkUrl),
      mime: (content.mime ?? 'audio/mpeg').trim().isEmpty
          ? 'audio/mpeg'
          : content.mime!.trim(),
      sizeBytes: content.sizeBytes ?? 0,
      durationSeconds: content.duration ?? 0,
      filePath: content.filePath,
    );
  }

  factory ZenoraMusicTrack.fromApi(
    Map<String, dynamic> row,
    ZenoraApiClient client, {
    String fallbackRoomId = '',
  }) {
    final messageId = (row['message_id'] ?? '').toString().trim();
    final apiRoomId = (row['room_id'] ?? '').toString().trim();
    final roomId = apiRoomId.isNotEmpty ? apiRoomId : fallbackRoomId.trim();
    final fileUrl = client.resolvePublicUrl(row['file_url']);
    final artworkCandidate = <dynamic>[
      row['artwork_url'],
      row['artwork_thumbnail_url'],
    ].map((value) => (value ?? '').toString().trim()).firstWhere(
          (value) => value.isNotEmpty,
          orElse: () => '',
        );
    final artwork = client.resolvePublicUrl(artworkCandidate);
    final explicitDownloadUrl = (row['download_url'] ?? '').toString().trim();
    final publicDownloadUrl = fileUrl.isEmpty
        ? ''
        : client.mediaDownloadUrlFromPublicUrl(fileUrl);
    final storedName = (row['stored_name'] ?? '').toString().trim();
    final resolvedDownloadUrl = explicitDownloadUrl.isNotEmpty
        ? client.resolvePublicUrl(explicitDownloadUrl)
        : (publicDownloadUrl.isNotEmpty
            ? publicDownloadUrl
            : client.mediaDownloadUrl(storedName));
    final rawDuration = row['duration'] ?? row['media_duration'];
    final duration = rawDuration is num
        ? rawDuration.floor()
        : (double.tryParse((rawDuration ?? '').toString()) ?? 0).floor();
    final rawTitle = (row['title'] ?? '').toString().trim();
    final rawFileName = (row['file_name'] ?? row['original_name'] ?? '')
        .toString()
        .trim();
    final rawId = (row['id'] ?? row['music_id'] ?? '').toString().trim();
    return ZenoraMusicTrack(
      id: messageId.isNotEmpty ? 'music-$messageId' : rawId,
      roomId: roomId,
      messageId: messageId,
      title: rawTitle.isNotEmpty ? rawTitle : 'Music',
      artist: (row['artist'] ?? '').toString().trim(),
      album: (row['album'] ?? '').toString().trim(),
      fileName: rawFileName.isNotEmpty ? rawFileName : 'music.audio',
      downloadUrl: resolvedDownloadUrl,
      artworkUrl: artwork,
      mime: (row['mime'] ?? 'audio/mpeg').toString().trim(),
      sizeBytes: int.tryParse((row['size_bytes'] ?? 0).toString()) ?? 0,
      durationSeconds: duration,
    );
  }
}


/// Per-conversation queue storage with independent listenables.
class ZenoraMusicRoomQueueStore {
  final Map<String, List<ZenoraMusicTrack>> _tracksByRoom = {};
  final Map<String, ValueNotifier<List<ZenoraMusicTrack>>> _notifiers = {};

  String _key(String roomId) => roomId.trim();
  bool containsRoom(String roomId) => _tracksByRoom.containsKey(_key(roomId));

  List<ZenoraMusicTrack> tracksFor(String roomId) =>
      _tracksByRoom[_key(roomId)] ?? const <ZenoraMusicTrack>[];

  ValueListenable<List<ZenoraMusicTrack>> listenableForRoom(String roomId) {
    final key = _key(roomId);
    return _notifiers.putIfAbsent(
      key,
      () => ValueNotifier<List<ZenoraMusicTrack>>(tracksFor(key)),
    );
  }

  void replace(String roomId, Iterable<ZenoraMusicTrack> tracks) {
    final key = _key(roomId);
    if (key.isEmpty) return;
    final snapshot = List<ZenoraMusicTrack>.unmodifiable(tracks);
    _tracksByRoom[key] = snapshot;
    final notifier = _notifiers[key];
    if (notifier != null) notifier.value = snapshot;
  }
}

/// The mini-player belongs to the currently opened conversation only.
bool zenoraMusicMiniPlayerShouldShow(String roomId, ZenoraMusicTrack? track) =>
    track != null && roomId.trim().isNotEmpty && track.roomId == roomId.trim();

/// One process-wide audio owner shared by message bubbles, mini-player and sheet.
/// Music downloads use the same authenticated and deduplicated Zenora transfer
/// manager as other protected media.
class ZenoraMusicPlaybackService {
  ZenoraMusicPlaybackService._() {
    ZenoraVoicePlaybackService.instance.beforeVoicePlayback = pauseForVoice;
    _processingSubscription =
        _player.processingStateStream.listen(_handleProcessingState);
  }

  static final ZenoraMusicPlaybackService instance =
      ZenoraMusicPlaybackService._();

  final AudioPlayer _player = AudioPlayer();
  final ValueNotifier<ZenoraMusicTrack?> currentTrackNotifier =
      ValueNotifier<ZenoraMusicTrack?>(null);
  final ValueNotifier<List<ZenoraMusicTrack>> queueNotifier =
      ValueNotifier<List<ZenoraMusicTrack>>(<ZenoraMusicTrack>[]);
  final ZenoraMusicRoomQueueStore _roomQueues = ZenoraMusicRoomQueueStore();
  final Map<String, Future<List<ZenoraMusicTrack>>> _roomQueueLoads = {};
  final Set<String> _roomQueueCatalogLoaded = <String>{};
  StreamSubscription<ProcessingState>? _processingSubscription;

  String? _loadedPath;
  String _activeRoomId = '';
  String _repeatMode = 'off';
  bool _shuffleEnabled = false;
  double _volume = 1.0;

  AudioPlayer get player => _player;
  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<PlayerState> get playerStateStream => _player.playerStateStream;
  bool get isPlaying => _player.playing;
  double get volume => _volume;
  String get repeatMode => _repeatMode;
  bool get shuffleEnabled => _shuffleEnabled;
  String get activeRoomId => _activeRoomId;

  bool isCurrent(String cacheKey) =>
      currentTrackNotifier.value?.cacheKey == cacheKey;

  Future<void> pauseForVoice() async {
    if (_player.playing) await _player.pause();
  }

  Future<void> togglePlayback() async {
    if (currentTrackNotifier.value == null) return;
    if (_player.playing) {
      await _player.pause();
      return;
    }
    if (_player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero);
    }
    _startPlayer();
  }

  Future<void> playTrack(
    ZenoraMusicTrack track,
    String filePath,
  ) async {
    final file = File(filePath);
    if (!await file.exists() || await file.length() <= 0) {
      throw StateError('The downloaded music file is missing or empty.');
    }

    if (isCurrent(track.cacheKey) && _loadedPath == filePath) {
      await togglePlayback();
      return;
    }

    await ZenoraVoicePlaybackService.instance.pauseForMusic();
    await _player.stop();
    await _player.setFilePath(filePath);
    _loadedPath = filePath;
    _activeRoomId = track.roomId;
    currentTrackNotifier.value = track.copyWith(filePath: filePath);
    _ensureTrackInQueue(track.copyWith(filePath: filePath));
    _startPlayer();
  }

  void _startPlayer() {
    unawaited(_player.play().catchError((Object error) {
      debugPrint('Zenora music playback failed: $error');
    }));
  }

  Future<String> downloadTrack(
    ZenoraMusicTrack track, {
    void Function(int received, int total)? onProgress,
  }) async {
    final suppliedPath = (track.filePath ?? '').trim();
    if (suppliedPath.isNotEmpty) {
      final suppliedFile = File(suppliedPath);
      if (await suppliedFile.exists() && await suppliedFile.length() > 0) {
        return suppliedPath;
      }
    }

    final client = ZenoraApiClient.instance;
    final url = track.downloadUrl.trim();
    if (url.isEmpty) {
      throw StateError('The Zenora music download URL is missing.');
    }

    final cachedPath = await client.cachedProtectedMediaPath(
      url: url,
      cacheKey: track.cacheKey,
      fileName: track.fileName,
    );
    if (cachedPath != null) return cachedPath;

    return ZenoraMediaTransferManager.instance.download(
      url: url,
      fileName: track.fileName,
      cacheKey: track.cacheKey,
      onProgress: onProgress,
    );
  }

  Future<List<ZenoraMusicTrack>> loadRoomQueue(
    String roomId, {
    bool force = false,
  }) async {
    final normalizedRoomId = roomId.trim();
    final roomNumber = int.tryParse(normalizedRoomId);
    if (roomNumber == null || roomNumber <= 0) {
      throw ArgumentError.value(roomId, 'roomId', 'Invalid Zenora room id.');
    }

    // One in-flight catalog request per room prevents duplicate pagination
    // loops when the sheet and the active bubble request the same queue.
    final inFlight = _roomQueueLoads[normalizedRoomId];
    if (inFlight != null) return inFlight;

    if (!force && _roomQueueCatalogLoaded.contains(normalizedRoomId)) {
      final cached = _roomQueues.tracksFor(normalizedRoomId);
      if (_activeRoomId == normalizedRoomId ||
          currentTrackNotifier.value == null) {
        queueNotifier.value = List<ZenoraMusicTrack>.unmodifiable(cached);
      }
      return cached;
    }

    final request = _fetchRoomQueue(normalizedRoomId, roomNumber);
    _roomQueueLoads[normalizedRoomId] = request;
    try {
      return await request;
    } finally {
      if (identical(_roomQueueLoads[normalizedRoomId], request)) {
        _roomQueueLoads.remove(normalizedRoomId);
      }
    }
  }

  Future<List<ZenoraMusicTrack>> _fetchRoomQueue(
    String roomId,
    int roomNumber,
  ) async {
    final client = ZenoraApiClient.instance;
    final collected = <String, ZenoraMusicTrack>{};
    final seenCursors = <int>{};
    const pageSize = 200;
    var beforeId = 0;
    var page = 0;
    var reachedEnd = false;

    while (page < 100) {
      page++;
      final response = await client.dio.get(
        'music_list.php',
        queryParameters: <String, dynamic>{
          'room_id': roomNumber,
          'limit': pageSize,
          if (beforeId > 0) 'before_id': beforeId,
        },
        options: Options(
          headers: const {
            'Accept': 'application/json',
            'Cache-Control': 'no-cache, no-store, must-revalidate',
            'X-Requested-With': 'XMLHttpRequest',
          },
          responseType: ResponseType.json,
        ),
      );

      dynamic rawPayload = response.data;
      if (rawPayload is String) {
        try {
          rawPayload = jsonDecode(rawPayload);
        } on FormatException {
          throw StateError(
            'MUSIC_LIST_BAD_JSON: server did not return valid JSON.',
          );
        }
      }
      if (rawPayload is! Map) {
        throw StateError(
          'MUSIC_LIST_INVALID_RESPONSE: music catalog response is not an object.',
        );
      }

      final payload = Map<String, dynamic>.from(rawPayload);
      if (!_zenoraApiFlag(payload['ok']) || payload['tracks'] is! List) {
        final code = (payload['error'] ?? 'MUSIC_LIST_FETCH_FAILED').toString();
        throw StateError('MUSIC_LIST_API_ERROR: $code');
      }

      final rawTracks = payload['tracks'] as List;
      var oldestScannedMessageId = 0;
      var acceptedOnPage = 0;
      for (final value in rawTracks) {
        if (value is! Map) continue;
        final row = Map<String, dynamic>.from(value);
        final rawMessageId = int.tryParse(
              (row['message_id'] ?? '').toString(),
            ) ??
            0;
        if (rawMessageId > 0 &&
            (oldestScannedMessageId == 0 ||
                rawMessageId < oldestScannedMessageId)) {
          oldestScannedMessageId = rawMessageId;
        }

        final track = ZenoraMusicTrack.fromApi(
          row,
          client,
          fallbackRoomId: roomId,
        );
        final messageNumber = int.tryParse(track.messageId) ?? 0;
        final hasLocalFile = (track.filePath ?? '').trim().isNotEmpty;
        if (messageNumber <= 0 ||
            (track.downloadUrl.isEmpty && !hasLocalFile)) {
          continue;
        }
        // Never allow a malformed response to contaminate another room's queue.
        if (track.roomId.isNotEmpty && track.roomId != roomId) continue;
        collected[track.messageId] = track;
        acceptedOnPage++;
      }

      // Publish every completed page. If a later page fails, users retain the
      // tracks already fetched instead of seeing an empty queue.
      _publishRoomQueue(roomId, collected.values, preserveExisting: true);
      debugPrint(
        'Zenora music catalog page $page: '
        '${rawTracks.length} rows, $acceptedOnPage playable tracks, '
        '${collected.length} catalog tracks.',
      );

      final paginationRaw = payload['pagination'];
      var hasMore = false;
      var nextCursor = 0;
      if (paginationRaw is Map) {
        final pagination = Map<String, dynamic>.from(paginationRaw);
        hasMore = _zenoraApiFlag(pagination['has_more']);
        nextCursor =
            int.tryParse((pagination['next_cursor'] ?? 0).toString()) ?? 0;
      } else {
        // Older deployed API copies may not include pagination metadata.
        // Infer the next cursor from the oldest scanned row when a full page
        // was returned; a short page is the end of the catalog.
        hasMore = rawTracks.length >= pageSize;
        nextCursor = oldestScannedMessageId;
      }

      if (!hasMore) {
        reachedEnd = true;
        break;
      }

      // A malformed/legacy cursor must not stop paging while raw rows still
      // provide a safe monotonically decreasing message ID.
      if (nextCursor <= 0 ||
          nextCursor == beforeId ||
          seenCursors.contains(nextCursor) ||
          (beforeId > 0 && nextCursor >= beforeId)) {
        nextCursor = oldestScannedMessageId;
      }
      if (nextCursor <= 0 ||
          nextCursor == beforeId ||
          seenCursors.contains(nextCursor) ||
          (beforeId > 0 && nextCursor >= beforeId)) {
        throw StateError(
          'MUSIC_LIST_PAGINATION_INVALID: server returned no advancing cursor.',
        );
      }

      seenCursors.add(nextCursor);
      beforeId = nextCursor;
    }

    if (!reachedEnd) {
      throw StateError(
        'MUSIC_LIST_PAGE_LIMIT_REACHED: queue exceeded the safe pagination limit.',
      );
    }

    _roomQueueCatalogLoaded.add(roomId);
    final roomQueue = _roomQueues.tracksFor(roomId);
    if (_activeRoomId == roomId || currentTrackNotifier.value == null) {
      queueNotifier.value = roomQueue;
    }
    debugPrint(
      'Zenora music catalog loaded for room $roomId: ${roomQueue.length} tracks.',
    );
    return roomQueue;
  }

  /// Registers a visible chat message in its conversation queue before playback.
  /// This mirrors the web player, which discovers message cards independently
  /// from the full server-side music catalog.
  void registerMessageTrack(ZenoraMusicTrack track) {
    final roomNumber = int.tryParse(track.roomId.trim()) ?? 0;
    final messageNumber = int.tryParse(track.messageId.trim()) ?? 0;
    final hasLocalFile = (track.filePath ?? '').trim().isNotEmpty;
    if (roomNumber <= 0 ||
        messageNumber <= 0 ||
        (track.downloadUrl.trim().isEmpty && !hasLocalFile)) {
      return;
    }
    _ensureTrackInQueue(track);
  }

  List<ZenoraMusicTrack> queueForRoom(String roomId) =>
      _roomQueues.tracksFor(roomId);

  ValueListenable<List<ZenoraMusicTrack>> queueListenableForRoom(String roomId) =>
      _roomQueues.listenableForRoom(roomId);

  void _publishRoomQueue(
    String roomId,
    Iterable<ZenoraMusicTrack> incoming, {
    bool preserveExisting = true,
  }) {
    final key = roomId.trim();
    if (key.isEmpty) return;
    final byId = <String, ZenoraMusicTrack>{};
    if (preserveExisting) {
      for (final track in _roomQueues.tracksFor(key)) {
        if (track.id.isNotEmpty && track.roomId == key) {
          byId[track.id] = track;
        }
      }
    }
    for (final track in incoming) {
      if (track.id.isNotEmpty && track.roomId == key) {
        byId[track.id] = track;
      }
    }

    final queue = byId.values.toList()
      ..sort((a, b) {
        final left = int.tryParse(a.messageId) ?? 0;
        final right = int.tryParse(b.messageId) ?? 0;
        return left.compareTo(right);
      });
    _roomQueues.replace(key, queue);
    if (_activeRoomId == key || currentTrackNotifier.value == null) {
      queueNotifier.value = _roomQueues.tracksFor(key);
    }
  }

  void _ensureTrackInQueue(ZenoraMusicTrack track) {
    _publishRoomQueue(
      track.roomId,
      <ZenoraMusicTrack>[track],
      preserveExisting: true,
    );
  }

  Future<void> setVolume(double value) async {
    _volume = value.clamp(0.0, 1.0).toDouble();
    await _player.setVolume(_volume);
  }

  Future<void> seekTo(Duration position) async {
    final duration = _player.duration;
    var safe = position;
    if (safe < Duration.zero) safe = Duration.zero;
    if (duration != null && safe > duration) safe = duration;
    await _player.seek(safe);
  }

  Future<void> previousTrack() async {
    final track = currentTrackNotifier.value;
    if (track == null) return;
    if (_player.position > const Duration(seconds: 3)) {
      await _player.seek(Duration.zero);
      return;
    }

    _ensureTrackInQueue(track);
    var queue = _roomQueues.tracksFor(track.roomId);
    var index = queue.indexWhere((item) => item.id == track.id);
    if (index <= 0) {
      try {
        await loadRoomQueue(track.roomId, force: true);
      } catch (error) {
        debugPrint('Zenora previous-track queue refresh failed: $error');
      }
      queue = _roomQueues.tracksFor(track.roomId);
      index = queue.indexWhere((item) => item.id == track.id);
    }

    if (index > 0) {
      await _playQueueItem(queue[index - 1]);
    } else {
      await _player.seek(Duration.zero);
    }
  }

  Future<void> nextTrack({bool automatic = false}) async {
    final track = currentTrackNotifier.value;
    if (track == null) return;

    if (automatic && _repeatMode == 'one') {
      await _player.seek(Duration.zero);
      _startPlayer();
      return;
    }

    _ensureTrackInQueue(track);
    var queue = _roomQueues.tracksFor(track.roomId);
    var index = queue.indexWhere((item) => item.id == track.id);

    // Reaching the end of the in-memory snapshot is not proof that the
    // conversation has no later songs. Refresh the server catalog before
    // deciding that Next has nothing to play.
    if (queue.isEmpty || index < 0 || index >= queue.length - 1) {
      try {
        await loadRoomQueue(track.roomId, force: true);
      } catch (error) {
        debugPrint('Zenora next-track queue refresh failed: $error');
      }
      queue = _roomQueues.tracksFor(track.roomId);
      index = queue.indexWhere((item) => item.id == track.id);
    }

    if (queue.isEmpty || index < 0) {
      if (automatic) await _player.pause();
      return;
    }

    var nextIndex = index + 1;
    if (_shuffleEnabled && queue.length > 1) {
      final candidates = List<int>.generate(queue.length, (i) => i)
        ..remove(index);
      nextIndex = candidates[math.Random().nextInt(candidates.length)];
    } else if (nextIndex >= queue.length) {
      if (_repeatMode == 'all') {
        nextIndex = 0;
      } else {
        if (automatic) await _player.pause();
        return;
      }
    }
    if (nextIndex >= 0 && nextIndex < queue.length) {
      await _playQueueItem(queue[nextIndex]);
    }
  }

  Future<void> _playQueueItem(ZenoraMusicTrack track) async {
    try {
      final path = await downloadTrack(track);
      await playTrack(track.copyWith(filePath: path), path);
    } catch (error) {
      debugPrint('Zenora queued music track failed: $error');
    }
  }

  bool toggleShuffle() {
    _shuffleEnabled = !_shuffleEnabled;
    return _shuffleEnabled;
  }

  String cycleRepeatMode() {
    _repeatMode = _repeatMode == 'off'
        ? 'all'
        : (_repeatMode == 'all' ? 'one' : 'off');
    return _repeatMode;
  }

  Future<void> stopPlayback() async {
    await _player.stop();
    _loadedPath = null;
    _activeRoomId = '';
    currentTrackNotifier.value = null;
    queueNotifier.value = <ZenoraMusicTrack>[];
  }

  void _handleProcessingState(ProcessingState state) {
    if (state == ProcessingState.completed) {
      unawaited(nextTrack(automatic: true));
    }
  }
}
