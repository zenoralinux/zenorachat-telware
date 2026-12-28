import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:just_audio/just_audio.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_voice_playback_service.dart';
import 'zenora_media_playback_focus.dart';
import 'zenora_video_note_playback_service.dart';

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
    this.uploadId = 0,
    this.artworkUrl = '',
    this.mime = 'audio/mpeg',
    this.sizeBytes = 0,
    this.durationSeconds = 0,
    this.filePath,
    this.artworkPath,
  });

  final String id;
  final String roomId;
  final String messageId;
  final String title;
  final String artist;
  final String album;
  final int uploadId;
  final String fileName;
  final String downloadUrl;
  final String artworkUrl;
  final String mime;
  final int sizeBytes;
  final int durationSeconds;
  final String? filePath;
  final String? artworkPath;

  String get cacheKey => uploadId > 0
      ? 'music-${_safeKeyPart(roomId)}-${_safeKeyPart(messageId)}-${uploadId}'
      : 'music-${_safeKeyPart(roomId)}-${_safeKeyPart(messageId)}';

  static String _safeKeyPart(String value) {
    final cleaned =
        value.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    return cleaned.isEmpty ? 'unknown' : cleaned;
  }

  ZenoraMusicTrack copyWith({String? filePath, String? artworkPath}) {
    return ZenoraMusicTrack(
      id: id,
      roomId: roomId,
      messageId: messageId,
      title: title,
      artist: artist,
      album: album,
      uploadId: uploadId,
      fileName: fileName,
      downloadUrl: downloadUrl,
      artworkUrl: artworkUrl,
      mime: mime,
      sizeBytes: sizeBytes,
      durationSeconds: durationSeconds,
      filePath: filePath ?? this.filePath,
      artworkPath: artworkPath ?? this.artworkPath,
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
      id: 'music-$rawMessageId${content.uploadId != null && content.uploadId! > 0 ? '-${content.uploadId}' : ''}',
      roomId: roomId,
      uploadId: content.uploadId ?? 0,
      messageId: rawMessageId,
      title: title.isNotEmpty
          ? title
          : (fileName.isNotEmpty ? fileName : 'Music'),
      artist: (content.artist ?? '').trim(),
      album: (content.album ?? '').trim(),
      fileName: fileName.isNotEmpty ? fileName : 'music.audio',
      downloadUrl: downloadUrl,
      artworkUrl: client.resolvePublicUrl(content.artworkUrl),
      artworkPath: content.artworkPath,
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
    final uploadId = int.tryParse((row['upload_id'] ?? 0).toString()) ?? 0;
    final trackId = messageId.isNotEmpty
        ? 'music-$messageId${uploadId > 0 ? '-$uploadId' : ''}'
        : rawId;
    return ZenoraMusicTrack(
      id: trackId,
      roomId: roomId,
      messageId: messageId,
      title: rawTitle.isNotEmpty ? rawTitle : 'Music',
      artist: (row['artist'] ?? '').toString().trim(),
      album: (row['album'] ?? '').toString().trim(),
      uploadId: uploadId,
      fileName: rawFileName.isNotEmpty ? rawFileName : 'music.audio',
      downloadUrl: resolvedDownloadUrl,
      artworkUrl: artwork,
      mime: (row['mime'] ?? 'audio/mpeg').toString().trim(),
      sizeBytes: int.tryParse((row['size_bytes'] ?? 0).toString()) ?? 0,
      durationSeconds: duration,
    );
  }

  /// Persist local metadata and playback cursor; API remains the source of truth
  /// for the complete conversation queue.
  Map<String, dynamic> toPersistedMap() => <String, dynamic>{
        'id': id,
        'room_id': roomId,
        'message_id': messageId,
        'title': title,
        'artist': artist,
        'album': album,
        'upload_id': uploadId,
        'file_name': fileName,
        'download_url': downloadUrl,
        'artwork_url': artworkUrl,
        'mime': mime,
        'size_bytes': sizeBytes,
        'duration_seconds': durationSeconds,
        'file_path': filePath,
        'artwork_path': artworkPath,
      };

  factory ZenoraMusicTrack.fromPersistedMap(Map<String, dynamic> row) {
    return ZenoraMusicTrack(
      id: (row['id'] ?? '').toString(),
      roomId: (row['room_id'] ?? '').toString(),
      messageId: (row['message_id'] ?? '').toString(),
      title: (row['title'] ?? 'Music').toString(),
      artist: (row['artist'] ?? '').toString(),
      album: (row['album'] ?? '').toString(),
      uploadId: int.tryParse((row['upload_id'] ?? 0).toString()) ?? 0,
      fileName: (row['file_name'] ?? 'music.audio').toString(),
      downloadUrl: (row['download_url'] ?? '').toString(),
      artworkUrl: (row['artwork_url'] ?? '').toString(),
      mime: (row['mime'] ?? 'audio/mpeg').toString(),
      sizeBytes: int.tryParse((row['size_bytes'] ?? 0).toString()) ?? 0,
      durationSeconds: int.tryParse((row['duration_seconds'] ?? 0).toString()) ?? 0,
      filePath: (row['file_path'] ?? '').toString().trim().isEmpty
          ? null
          : row['file_path'].toString(),
      artworkPath: (row['artwork_path'] ?? '').toString().trim().isEmpty
          ? null
          : row['artwork_path'].toString(),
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
    currentTrackNotifier.addListener(() => unawaited(_persistPlaybackState()));
    _player.playerStateStream.listen((state) {
      if (state.playing) {
        // Persist the playback cursor periodically only while audio is active.
        // An always-on timer leaks into widget tests and wastes idle wakeups.
        _persistTimer ??= Timer.periodic(const Duration(seconds: 5), (_) {
          if (_player.playing) {
            unawaited(_persistPlaybackState());
          } else {
            _persistTimer?.cancel();
            _persistTimer = null;
          }
        });
      } else {
        _persistTimer?.cancel();
        _persistTimer = null;
        unawaited(_persistPlaybackState());
      }
    });
  }

  static final ZenoraMusicPlaybackService instance =
      ZenoraMusicPlaybackService._();

  // Android interruptions are coordinated through audio_session below; leave
  // just_audio's default interruption handling enabled on other platforms.
  final AudioPlayer _player = AudioPlayer(handleInterruptions: kIsWeb || !Platform.isAndroid);
  final ValueNotifier<ZenoraMusicTrack?> currentTrackNotifier =
      ValueNotifier<ZenoraMusicTrack?>(null);
  final ValueNotifier<List<ZenoraMusicTrack>> queueNotifier =
      ValueNotifier<List<ZenoraMusicTrack>>(<ZenoraMusicTrack>[]);
  final ZenoraMusicRoomQueueStore _roomQueues = ZenoraMusicRoomQueueStore();
  final Map<String, Future<List<ZenoraMusicTrack>>> _roomQueueLoads = {};
  StreamSubscription<ProcessingState>? _processingSubscription;
  Timer? _persistTimer;
  Future<bool>? _restoreFuture;
  Duration? _restoredPosition;
  bool _resumeAfterInterruption = false;
  bool _systemDucked = false;
  bool _restoringState = false;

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

  Future<void> pauseForVoice() async => pausePlayback();

  Future<void> pauseForVideoNote() async => pausePlayback();

  /// User pause clears the pending resume request from a transient interruption.
  Future<void> pausePlayback() async {
    _resumeAfterInterruption = false;
    if (_player.playing) await _player.pause();
    await _persistPlaybackState();
  }

  Future<void> pauseForSystemInterruption() async {
    _resumeAfterInterruption = _player.playing;
    if (_player.playing) await _player.pause();
    await _persistPlaybackState();
  }

  Future<void> resumeAfterSystemInterruption() async {
    final shouldResume = _resumeAfterInterruption;
    _resumeAfterInterruption = false;
    if (shouldResume) await resumePlayback();
  }

  Future<void> pauseForNoisyRoute() async {
    _resumeAfterInterruption = false;
    await pausePlayback();
  }

  Future<void> setSystemDucked(bool ducked) async {
    _systemDucked = ducked;
    await _player.setVolume(_systemDucked ? _volume * 0.2 : _volume);
  }

  Future<void> togglePlayback() async {
    if (currentTrackNotifier.value == null) return;
    if (_player.playing) {
      await pausePlayback();
    } else {
      await resumePlayback();
    }
  }

  /// Idempotent Play action used by the app and Android's media controls.
  Future<void> resumePlayback() async {
    if (currentTrackNotifier.value == null) {
      await restorePersistedPlayback();
    }
    final track = currentTrackNotifier.value;
    if (track == null) return;
    // Allow attachment previews to keep their existing in-app toggle behavior.
    await _ensureCurrentTrackLoaded(track);
    await ZenoraVoicePlaybackService.instance.pauseForMusic();
    await ZenoraVideoNotePlaybackService.instance.pauseForAudio();
    ZenoraMediaPlaybackFocus.activate(ZenoraActiveMediaKind.music);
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
    await ZenoraVideoNotePlaybackService.instance.pauseForAudio();
    ZenoraMediaPlaybackFocus.activate(ZenoraActiveMediaKind.music);
    await _player.stop();
    await _player.setFilePath(filePath);
    await _player.setVolume(_systemDucked ? _volume * 0.2 : _volume);
    _restoredPosition = Duration.zero;
    _loadedPath = filePath;
    _activeRoomId = track.roomId;
    currentTrackNotifier.value = track.copyWith(filePath: filePath);
    _ensureTrackInQueue(track.copyWith(filePath: filePath));
    _startPlayer();
  }

  /// Plays a local attachment preview without inserting it into a sent
  /// conversation queue or exposing it as that room's mini-player.
  Future<void> playLocalPreview(
    ZenoraMusicTrack track,
    String filePath,
  ) async {
    final file = File(filePath);
    if (!await file.exists() || await file.length() <= 0) {
      throw StateError('The selected music file is no longer available.');
    }
    if (isCurrent(track.cacheKey) && _loadedPath == filePath) {
      await togglePlayback();
      return;
    }

    await ZenoraVoicePlaybackService.instance.pauseForMusic();
    await ZenoraVideoNotePlaybackService.instance.pauseForAudio();
    ZenoraMediaPlaybackFocus.activate(ZenoraActiveMediaKind.music);
    await _player.stop();
    await _player.setFilePath(filePath);
    await _player.setVolume(_systemDucked ? _volume * 0.2 : _volume);
    _restoredPosition = Duration.zero;
    _loadedPath = filePath;
    _activeRoomId = track.roomId;
    currentTrackNotifier.value = track.copyWith(filePath: filePath);
    _startPlayer();
  }

  /// Stops only an attachment-sheet preview. A real conversation track is
  /// never stopped by dismissing the picker.
  Future<void> stopLocalPreview() async {
    if (currentTrackNotifier.value?.roomId != '__attachment_preview__') return;
    await _player.stop();
    _loadedPath = null;
    _activeRoomId = '';
    currentTrackNotifier.value = null;
    ZenoraMediaPlaybackFocus.clear(ZenoraActiveMediaKind.music);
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

    if (!force && _roomQueues.containsRoom(normalizedRoomId)) {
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
    var beforeId = 0;
    var page = 0;
    var reachedEnd = false;

    while (page < 100) {
      page++;
      final response = await client.dio.get(
        'music_list.php',
        queryParameters: <String, dynamic>{
          'room_id': roomNumber,
          'limit': 200,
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
      // Some shared-host/proxy configurations return JSON with a text content
      // type. Decode that valid JSON instead of treating it as an empty queue.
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

      for (final value in payload['tracks'] as List) {
        if (value is! Map) continue;
        final row = Map<String, dynamic>.from(value);
        final track = ZenoraMusicTrack.fromApi(
          row,
          client,
          fallbackRoomId: roomId,
        );
        final messageNumber = int.tryParse(track.messageId) ?? 0;
        if (messageNumber <= 0 || track.downloadUrl.isEmpty) continue;
        // Never allow a malformed response to contaminate another room's queue.
        if (track.roomId.isNotEmpty && track.roomId != roomId) continue;
        collected[track.id] = track;
      }

      final paginationRaw = payload['pagination'];
      if (paginationRaw is! Map) {
        throw StateError(
          'MUSIC_LIST_PAGINATION_MISSING: server omitted pagination metadata.',
        );
      }
      final pagination = Map<String, dynamic>.from(paginationRaw);
      final hasMore = _zenoraApiFlag(pagination['has_more']);
      if (!hasMore) {
        reachedEnd = true;
        break;
      }

      final nextCursor =
          int.tryParse((pagination['next_cursor'] ?? 0).toString()) ?? 0;
      if (nextCursor <= 0 || nextCursor == beforeId) {
        throw StateError(
          'MUSIC_LIST_PAGINATION_INVALID: server returned an invalid cursor.',
        );
      }
      beforeId = nextCursor;
    }

    if (!reachedEnd) {
      throw StateError(
        'MUSIC_LIST_PAGE_LIMIT_REACHED: queue exceeded the safe pagination limit.',
      );
    }

    final queue = collected.values.toList()
      ..sort((a, b) {
        final left = int.tryParse(a.messageId) ?? 0;
        final right = int.tryParse(b.messageId) ?? 0;
        final messageOrder = left.compareTo(right);
        if (messageOrder != 0) return messageOrder;
        return b.uploadId.compareTo(a.uploadId);
      });

    // Publish only after every page has been fetched successfully. A failed
    // refresh therefore leaves the last known-good queue visible.
    _roomQueues.replace(roomId, queue);
    final roomQueue = _roomQueues.tracksFor(roomId);
    if (_activeRoomId == roomId || currentTrackNotifier.value == null) {
      queueNotifier.value = roomQueue;
    }
    return roomQueue;
  }

  List<ZenoraMusicTrack> queueForRoom(String roomId) =>
      _roomQueues.tracksFor(roomId);

  ValueListenable<List<ZenoraMusicTrack>> queueListenableForRoom(String roomId) =>
      _roomQueues.listenableForRoom(roomId);

  void _ensureTrackInQueue(ZenoraMusicTrack track) {
    final queue = List<ZenoraMusicTrack>.from(
      _roomQueues.tracksFor(track.roomId),
    );
    final index = queue.indexWhere((item) => item.id == track.id);
    if (index >= 0) {
      queue[index] = track;
    } else {
      queue.add(track);
    }
    queue.sort((a, b) {
      final left = int.tryParse(a.messageId) ?? 0;
      final right = int.tryParse(b.messageId) ?? 0;
      return left.compareTo(right);
    });
    _roomQueues.replace(track.roomId, queue);
    if (_activeRoomId == track.roomId ||
        currentTrackNotifier.value == null) {
      queueNotifier.value = _roomQueues.tracksFor(track.roomId);
    }
  }

  Future<void> setVolume(double value) async {
    _volume = value.clamp(0.0, 1.0).toDouble();
    await _player.setVolume(_systemDucked ? _volume * 0.2 : _volume);
  }

  void setRepeatModeFromSystem(String mode) {
    _repeatMode = const {'off', 'all', 'one'}.contains(mode) ? mode : 'off';
    unawaited(_persistPlaybackState());
  }

  void setShuffleFromSystem(bool enabled) {
    _shuffleEnabled = enabled;
    unawaited(_persistPlaybackState());
  }

  Future<void> _persistPlaybackState() async {
    if (!Hive.isBoxOpen('zenora-music-playback') || _restoringState) return;
    final track = currentTrackNotifier.value;
    // Temporary attachment-picker previews never replace a real chat track.
    if (track == null || track.roomId == '__attachment_preview__') return;
    try {
      final snapshot = track.toPersistedMap()
        ..['position_ms'] = _player.position.inMilliseconds
        ..['repeat_mode'] = _repeatMode
        ..['shuffle_enabled'] = _shuffleEnabled;
      await Hive.box<Map>('zenora-music-playback').put('current_track', snapshot);
    } catch (error) {
      debugPrint('Zenora music state persistence failed: $error');
    }
  }

  Future<void> _clearPersistedPlayback() async {
    if (!Hive.isBoxOpen('zenora-music-playback')) return;
    try {
      await Hive.box<Map>('zenora-music-playback').delete('current_track');
    } catch (error) {
      debugPrint('Zenora music state cleanup failed: $error');
    }
  }

  /// Restores only local metadata at startup; download/cache access is lazy.
  Future<bool> restorePersistedPlayback({bool preparePlayer = false}) async {
    if (_restoreFuture != null) return _restoreFuture!;
    final active = currentTrackNotifier.value;
    if (active != null && active.roomId != '__attachment_preview__') {
      if (preparePlayer) await _ensureCurrentTrackLoaded(active);
      return true;
    }
    if (!Hive.isBoxOpen('zenora-music-playback')) return false;
    final restore = _restorePersistedPlaybackInternal(preparePlayer: preparePlayer);
    _restoreFuture = restore;
    try {
      return await restore;
    } finally {
      _restoreFuture = null;
    }
  }

  Future<bool> _restorePersistedPlaybackInternal({
    required bool preparePlayer,
  }) async {
    try {
      final raw = Hive.box<Map>('zenora-music-playback').get('current_track');
      if (raw is! Map) return false;
      final values = Map<String, dynamic>.from(raw);
      final track = ZenoraMusicTrack.fromPersistedMap(values);
      if (track.roomId.trim().isEmpty ||
          track.messageId.trim().isEmpty ||
          track.downloadUrl.trim().isEmpty) {
        return false;
      }
      _repeatMode = const {'off', 'all', 'one'}.contains(values['repeat_mode'])
          ? values['repeat_mode'].toString()
          : 'off';
      _shuffleEnabled = _zenoraApiFlag(values['shuffle_enabled']);
      final positionMs =
          int.tryParse((values['position_ms'] ?? 0).toString()) ?? 0;
      _restoredPosition =
          Duration(milliseconds: positionMs.clamp(0, 86400000).toInt());
      _activeRoomId = track.roomId;
      _restoringState = true;
      try {
        // The notifier listener must not save player.position (still zero
        // before setFilePath) over the cursor we are restoring.
        currentTrackNotifier.value = track;
        _roomQueues.replace(track.roomId, <ZenoraMusicTrack>[track]);
        queueNotifier.value = _roomQueues.tracksFor(track.roomId);
      } finally {
        _restoringState = false;
      }
      if (preparePlayer) await _ensureCurrentTrackLoaded(track);
      return true;
    } catch (error) {
      debugPrint('Zenora music state restore failed: $error');
      return false;
    }
  }

  Future<void> _ensureCurrentTrackLoaded(ZenoraMusicTrack track) async {
    final loadedPath = (_loadedPath ?? '').trim();
    if (loadedPath.isNotEmpty &&
        loadedPath == (track.filePath ?? '').trim() &&
        _player.processingState != ProcessingState.idle) {
      return;
    }
    final path = await downloadTrack(track);
    await _player.setFilePath(path);
    await _player.setVolume(_systemDucked ? _volume * 0.2 : _volume);
    _loadedPath = path;
    final wanted = _restoredPosition ?? Duration.zero;
    final total = _player.duration;
    final safePosition = total == null || wanted <= total ? wanted : total;
    if (safePosition > Duration.zero) await _player.seek(safePosition);
    _restoredPosition = null;
    final loadedTrack = track.copyWith(filePath: path);
    currentTrackNotifier.value = loadedTrack;
    _ensureTrackInQueue(loadedTrack);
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
    if (track == null || track.roomId == '__attachment_preview__') return;
    if (_player.position > const Duration(seconds: 3)) {
      await _player.seek(Duration.zero);
      return;
    }
    var queue = _roomQueues.tracksFor(track.roomId);
    if (queue.length <= 1) {
      try {
        queue = await loadRoomQueue(track.roomId, force: true);
      } catch (error) {
        debugPrint('Zenora previous-track queue refresh failed: $error');
      }
    }
    final index = queue.indexWhere((item) => item.id == track.id);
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

    var queue = _roomQueues.tracksFor(track.roomId);
    if (queue.length <= 1) {
      try {
        queue = await loadRoomQueue(track.roomId, force: true);
      } catch (error) {
        debugPrint('Zenora next-track queue refresh failed: $error');
      }
    }
    if (queue.isEmpty) return;
    final index = queue.indexWhere((item) => item.id == track.id);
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
    unawaited(_persistPlaybackState());
    return _shuffleEnabled;
  }

  String cycleRepeatMode() {
    _repeatMode = _repeatMode == 'off'
        ? 'all'
        : (_repeatMode == 'all' ? 'one' : 'off');
    unawaited(_persistPlaybackState());
    return _repeatMode;
  }

  Future<void> stopPlayback() async {
    await _player.stop();
    _loadedPath = null;
    _activeRoomId = '';
    currentTrackNotifier.value = null;
    queueNotifier.value = <ZenoraMusicTrack>[];
    ZenoraMediaPlaybackFocus.clear(ZenoraActiveMediaKind.music);
    await _clearPersistedPlayback();
  }

  void _handleProcessingState(ProcessingState state) {
    if (state == ProcessingState.completed) {
      unawaited(nextTrack(automatic: true));
    }
  }
}
