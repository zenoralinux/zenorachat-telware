import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';

/// Account-scoped settings and policies shared by every media subsystem.
class ZenoraDataStorageManager {
  ZenoraDataStorageManager._();

  static final ZenoraDataStorageManager instance =
      ZenoraDataStorageManager._();

  static const MethodChannel _channel = MethodChannel('zenora/data_storage');
  static const String _boxName = 'zenora-data-storage-settings';

  Box<Map>? _box;
  String? _loadedScope;
  Map<String, dynamic>? _settings;
  Map<String, dynamic>? _cachedNetwork;
  DateTime? _networkFetchedAt;
  Future<void> _usageWriteTail = Future<void>.value();
  final StreamController<void> _settingsChanges =
      StreamController<void>.broadcast();

  Stream<void> get settingsChanges => _settingsChanges.stream;

  static Map<String, dynamic> _profile({
    required bool enabled,
    required bool photos,
    required bool videos,
    required bool files,
    required bool audio,
    required bool gifs,
    required bool voice,
    required bool videoNotes,
    required bool stories,
    required int photoLimit,
    required int videoLimit,
    required int fileLimit,
    required int audioLimit,
  }) =>
      <String, dynamic>{
        'preset': 'custom',
        'enabled': enabled,
        'photos': photos,
        'videos': videos,
        'files': files,
        'audio': audio,
        'gifs': gifs,
        'voice': voice,
        'videoNotes': videoNotes,
        'stories': stories,
        'privateChats': true,
        'groups': true,
        'channels': false,
        'limits': <String, dynamic>{
          'photos': photoLimit,
          'videos': videoLimit,
          'files': fileLimit,
          'audio': audioLimit,
          'gifs': videoLimit,
          'voice': 0,
          'videoNotes': videoLimit,
          'stories': videoLimit,
        },
      };

  /// Canonical Automatic Download profiles shared by the settings UI and
  /// policy engine. Network enablement and chat-type inclusion stay separate.
  static Map<String, dynamic> autoDownloadPresetValues(String preset) {
    switch (preset.toLowerCase()) {
      case 'low':
        return <String, dynamic>{
          'photos': true, 'videos': false, 'files': false, 'audio': false,
          'gifs': true, 'voice': true, 'videoNotes': false, 'stories': false,
          'limits': <String, dynamic>{
            'photos': 2 * 1024 * 1024, 'videos': 0, 'files': 0,
            'audio': 0, 'gifs': 2 * 1024 * 1024, 'voice': 0,
            'videoNotes': 0, 'stories': 0,
          },
        };
      case 'medium':
        return <String, dynamic>{
          'photos': true, 'videos': true, 'files': true, 'audio': false,
          'gifs': true, 'voice': true, 'videoNotes': false, 'stories': false,
          'limits': <String, dynamic>{
            'photos': 10 * 1024 * 1024,
            'videos': 15 * 1024 * 1024,
            'files': 3 * 1024 * 1024,
            'audio': 5 * 1024 * 1024,
            'gifs': 15 * 1024 * 1024,
            'voice': 0,
            'videoNotes': 10 * 1024 * 1024,
            'stories': 10 * 1024 * 1024,
          },
        };
      case 'high':
        return <String, dynamic>{
          'photos': true, 'videos': true, 'files': true, 'audio': true,
          'gifs': true, 'voice': true, 'videoNotes': true, 'stories': true,
          'limits': <String, dynamic>{
            'photos': 0, 'videos': 0, 'files': 0, 'audio': 0,
            'gifs': 0, 'voice': 0, 'videoNotes': 0, 'stories': 0,
          },
        };
      default:
        throw ArgumentError.value(preset, 'preset', 'Expected low, medium or high.');
    }
  }

  /// Detect the actual values instead of trusting a stale profile label.
  String detectAutoDownloadPreset(Map<String, dynamic> profile) {
    const keys = <String>[
      'photos', 'videos', 'files', 'audio', 'gifs',
      'voice', 'videoNotes', 'stories',
    ];
    final actualLimits = _asMap(profile['limits']);
    for (final preset in const <String>['low', 'medium', 'high']) {
      final expected = autoDownloadPresetValues(preset);
      final expectedLimits = _asMap(expected['limits']);
      final flagsMatch = keys.every((key) => profile[key] == expected[key]);
      final limitsMatch = keys.every((key) {
        final actual = int.tryParse((actualLimits[key] ?? 0).toString()) ?? 0;
        final wanted =
            int.tryParse((expectedLimits[key] ?? 0).toString()) ?? 0;
        return actual == wanted;
      });
      if (flagsMatch && limitsMatch) return preset;
    }
    return 'custom';
  }

  static Map<String, dynamic> defaults() => <String, dynamic>{
        'autoDownload': <String, dynamic>{
          'mobile': _profile(
            enabled: true, photos: true, videos: true, files: false,
            audio: false, gifs: true, voice: true, videoNotes: false,
            stories: false,
            photoLimit: 10 * 1024 * 1024,
            videoLimit: 10 * 1024 * 1024,
            fileLimit: 1 * 1024 * 1024,
            audioLimit: 3 * 1024 * 1024,
          ),
          'wifi': _profile(
            enabled: true, photos: true, videos: true, files: true,
            audio: true, gifs: true, voice: true, videoNotes: true,
            stories: true,
            photoLimit: 0, videoLimit: 0, fileLimit: 0, audioLimit: 0,
          ),
          'roaming': _profile(
            enabled: false, photos: true, videos: false, files: false,
            audio: false, gifs: false, voice: true, videoNotes: false,
            stories: false,
            photoLimit: 2 * 1024 * 1024,
            videoLimit: 0, fileLimit: 0, audioLimit: 0,
          ),
        },
        'saveToGallery': <String, dynamic>{
          'privateChats': false, 'groups': false, 'channels': false,
          'photos': true, 'videos': true,
          'maxVideoBytes': 100 * 1024 * 1024,
        },
        'streamingEnabled': true,
        'autoplay': <String, dynamic>{'gifs': true, 'videos': false},
        'callDataMode': 'never',
        'maxCacheBytes': 2 * 1024 * 1024 * 1024,
        'keepMediaDays': 30,
        'proxy': <String, dynamic>{
          'enabled': false, 'host': '', 'port': 8080,
          'username': '', 'passwordEncrypted': '',
        },
      };

  int _stableCacheHash(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }

  Future<Box<Map>> _settingsBox() async {
    if (_box != null && _box!.isOpen) return _box!;
    if (Hive.isBoxOpen(_boxName)) {
      _box = Hive.box<Map>(_boxName);
    } else {
      _box = await Hive.openBox<Map>(_boxName);
    }
    return _box!;
  }

  Future<String> accountScope() async {
    if (!Hive.isBoxOpen('zenora-session')) return 'anonymous';
    final session = Hive.box<String>('zenora-session');
    final accountId = (session.get('zenora_upload_account_id') ?? '').trim();
    if (accountId.isNotEmpty) {
      return _stableCacheHash('account:' + accountId).toRadixString(16);
    }

    final rawCookies = session.get('cookies') ?? '';
    if (rawCookies.isEmpty) return 'anonymous';
    try {
      final decoded = jsonDecode(rawCookies);
      if (decoded is Map) {
        final identity = (decoded['zenorachat_auth'] ??
                decoded['PHPSESSID'] ??
                '')
            .toString()
            .trim();
        if (identity.isNotEmpty) {
          return _stableCacheHash('session:' + identity).toRadixString(16);
        }
      }
    } catch (_) {}
    return 'anonymous';
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map) {
      return value.map(
        (key, item) => MapEntry(key.toString(), item),
      );
    }
    return <String, dynamic>{};
  }

  bool _asBool(dynamic value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    switch ((value ?? '').toString().trim().toLowerCase()) {
      case 'true':
      case '1':
      case 'yes':
      case 'on':
        return true;
      case 'false':
      case '0':
      case 'no':
      case 'off':
      case '':
        return false;
      default:
        return false;
    }
  }

  Map<String, dynamic> _merge(
    Map<String, dynamic> base,
    Map<String, dynamic> override,
  ) {
    final result = <String, dynamic>{};
    for (final entry in base.entries) {
      final overrideValue = override[entry.key];
      if (entry.value is Map && overrideValue is Map) {
        result[entry.key] = _merge(
          _asMap(entry.value),
          _asMap(overrideValue),
        );
      } else {
        result[entry.key] = override.containsKey(entry.key)
            ? overrideValue
            : entry.value;
      }
    }
    for (final entry in override.entries) {
      result.putIfAbsent(entry.key, () => entry.value);
    }
    return result;
  }

  Future<Map<String, dynamic>> loadSettings({bool force = false}) async {
    final scope = await accountScope();
    if (!force && _settings != null && _loadedScope == scope) {
      return _settings!;
    }
    // Main initializes the session box before Data and Storage. In widget
    // tests and pre-auth screens Hive may not be initialized at all; avoid
    // opening a box there and serve safe in-memory defaults directly.
    if (!Hive.isBoxOpen(_boxName) && !Hive.isBoxOpen('zenora-session')) {
      _settings = defaults();
      _loadedScope = scope;
      return _settings!;
    }
    try {
      final box = await _settingsBox();
      final saved = _asMap(box.get('settings:' + scope));
      _settings = _merge(defaults(), saved);
      _loadedScope = scope;
      if (saved.isEmpty) {
        await box.put('settings:' + scope, _settings!);
      }
      return _settings!;
    } catch (error) {
      // Read-only policy checks can run before Hive is initialized (for
      // example, a widget preview or an auth error path). In that case use
      // safe in-memory defaults; never let a missing local store crash chat
      // rendering or logout. Normal app startup initializes Hive first, so
      // persisted account settings remain the primary path.
      debugPrint('Zenora Data and Storage defaults used without Hive: ' + error.toString());
      _settings = defaults();
      _loadedScope = scope;
      return _settings!;
    }
  }

  Future<void> _saveSettings() async {
    final settings = await loadSettings();
    final box = await _settingsBox();
    await box.put('settings:' + _loadedScope!, settings);
  }

  dynamic valueAt(String path, {dynamic fallback}) {
    dynamic current = _settings;
    for (final part in path.split('.')) {
      if (current is! Map || !current.containsKey(part)) return fallback;
      current = current[part];
    }
    return current ?? fallback;
  }

  Future<void> setValue(String path, dynamic value) async {
    final settings = await loadSettings();
    final parts = path.split('.');
    if (parts.isEmpty || parts.any((part) => part.trim().isEmpty)) return;
    Map<String, dynamic> current = settings;
    for (final part in parts.take(parts.length - 1)) {
      final child = _asMap(current[part]);
      current[part] = child;
      current = child;
    }
    current[parts.last] = value;
    await _saveSettings();
    _settingsChanges.add(null);
  }

  Future<void> setProfileValue(
    String network,
    String key,
    dynamic value,
  ) =>
      setValue('autoDownload.' + network + '.' + key, value);

  /// Writes a complete network profile and emits one event. Applying a preset
  /// must be atomic so active transfers never observe a half-updated profile.
  Future<void> saveAutoDownloadProfile(
    String network,
    Map<String, dynamic> profile,
  ) async {
    if (!const <String>{'wifi', 'mobile', 'roaming'}.contains(network)) {
      throw ArgumentError.value(network, 'network');
    }
    final settings = await loadSettings();
    final auto = _asMap(settings['autoDownload']);
    auto[network] = Map<String, dynamic>.from(profile);
    settings['autoDownload'] = auto;
    await _saveSettings();
    _settingsChanges.add(null);
  }

  Future<void> applyAutoDownloadPreset(
    String network,
    String preset,
  ) async {
    final settings = await loadSettings();
    final auto = _asMap(settings['autoDownload']);
    final current = _asMap(auto[network]);
    final next = Map<String, dynamic>.from(current);
    final values = autoDownloadPresetValues(preset);
    for (final key in <String>[
      'photos', 'videos', 'files', 'audio', 'gifs',
      'voice', 'videoNotes', 'stories',
    ]) {
      next[key] = values[key];
    }
    next['limits'] = Map<String, dynamic>.from(_asMap(values['limits']));
    next['preset'] = preset.toLowerCase();
    await saveAutoDownloadProfile(network, next);
  }

  Future<void> resetAutoDownloadSettings() async {
    final settings = await loadSettings();
    settings['autoDownload'] = defaults()['autoDownload'];
    await _saveSettings();
    _settingsChanges.add(null);
  }

  void invalidateNetworkStateCache() {
    _cachedNetwork = null;
    _networkFetchedAt = null;
  }

  void updateNetworkState(Map<String, dynamic> state) {
    _cachedNetwork = Map<String, dynamic>.from(state);
    _networkFetchedAt = DateTime.now();
  }

  Future<Map<String, dynamic>> getNetworkState({bool force = false}) async {
    final now = DateTime.now();
    if (!force && _cachedNetwork != null && _networkFetchedAt != null &&
        now.difference(_networkFetchedAt!) < const Duration(seconds: 2)) {
      return Map<String, dynamic>.from(_cachedNetwork!);
    }
    try {
      final value = await _channel.invokeMapMethod<String, dynamic>(
        'getNetworkState',
      );
      _cachedNetwork = value ?? <String, dynamic>{'transport': 'unknown', 'roaming': false, 'connected': false, 'validated': false};
      _networkFetchedAt = now;
      return Map<String, dynamic>.from(_cachedNetwork!);
    } catch (_) {
      _cachedNetwork = <String, dynamic>{'transport': 'unknown', 'roaming': false, 'connected': false, 'validated': false};
      _networkFetchedAt = now;
      return Map<String, dynamic>.from(_cachedNetwork!);
    }
  }

  Future<String> networkProfile() async {
    final state = await getNetworkState();
    if (state.containsKey('connected') && state['connected'] != true) {
      return 'unknown';
    }
    if (state.containsKey('validated') && state['validated'] != true) {
      return 'unknown';
    }

    final transport = (state['transport'] ?? 'unknown').toString();
    final underlay =
        (state['underlyingTransport'] ?? transport).toString();
    final vpnActive = state['vpnActive'] == true;

    // Prefer Android's exact underlying transport whenever it is available.
    if (underlay == 'roaming' ||
        transport == 'roaming' ||
        state['roaming'] == true) {
      return 'roaming';
    }
    if (underlay == 'wifi' || underlay == 'mobile') return underlay;
    if (transport == 'wifi' || transport == 'mobile') return transport;

    // Some Android VPN providers hide their physical underlay from
    // ConnectivityManager. A validated active VPN is still usable: Android's
    // active-network metered flag gives the safest available Wi-Fi/mobile
    // classification. Metered is intentionally treated as mobile (the more
    // conservative profile), never as Wi-Fi. When it cannot be read, fail
    // closed and let the queue retry after the next connectivity event.
    if (vpnActive && state['metered'] is bool) {
      return state['metered'] == true ? 'mobile' : 'wifi';
    }
    return 'unknown';
  }

  String _normalizeMediaType(String type) {
    switch (type.toLowerCase()) {
      case 'photo':
      case 'image':
      case 'photos':
      case 'sticker':
      case 'stickers':
      case 'animated_sticker':
        return 'photos';
      case 'video':
      case 'videos':
        return 'videos';
      case 'document':
      case 'file':
      case 'files':
        return 'files';
      case 'music':
      case 'audio':
      case 'musicvoice':
        return 'audio';
      case 'gif':
      case 'gifs':
        return 'gifs';
      case 'voice':
      case 'voicemessage':
        return 'voice';
      case 'videonote':
      case 'videonotes':
      case 'video_note':
        return 'videoNotes';
      case 'story':
      case 'stories':
        return 'stories';
      default:
        return 'unsupported';
    }
  }

  String _normalizeChatType(String type) {
    switch (type.toLowerCase()) {
      case 'private':
      case 'dm':
      case 'user':
      case 'saved':
        return 'privateChats';
      case 'group':
      case 'supergroup':
        return 'groups';
      case 'channel':
        return 'channels';
      default:
        return 'unsupported';
    }
  }

  /// Returns a stable reason when automatic download policy rejects an item.
  ///
  /// A missing size is not treated as an oversized file. The coordinator
  /// checks Content-Length or cumulative received bytes during the transfer,
  /// then aborts as soon as the configured limit is exceeded.
  Future<String?> autoDownloadBlockReason({
    required String mediaType,
    String chatType = 'private',
    int sizeBytes = 0,
  }) async {
    if (sizeBytes < 0) return 'invalid_size';

    final network = await networkProfile();
    if (!<String>{'wifi', 'mobile', 'roaming'}.contains(network)) {
      return 'network_unavailable:$network';
    }

    final media = _normalizeMediaType(mediaType);
    if (!const <String>{
      'photos', 'videos', 'files', 'audio', 'gifs',
      'voice', 'videoNotes', 'stories',
    }.contains(media)) {
      return 'unsupported_media:$media';
    }
    final chat = _normalizeChatType(chatType);
    if (chat == 'unsupported') return 'unsupported_chat:$chatType';

    final settings = await loadSettings();
    final auto = _asMap(settings['autoDownload']);
    final profile = _asMap(auto[network]);
    if (!_asBool(profile['enabled'])) return 'network_disabled:$network';
    if (!_asBool(profile[media])) return 'media_disabled:$media';
    if (!_asBool(profile[chat])) return 'chat_disabled:$chat';

    final limits = _asMap(profile['limits']);
    final maxBytes = int.tryParse((limits[media] ?? 0).toString()) ?? 0;
    if (maxBytes > 0 && sizeBytes > maxBytes) {
      return 'size_limit:$maxBytes';
    }
    return null;
  }

  Future<bool> shouldAutoDownload({
    required String mediaType,
    String chatType = 'private',
    int sizeBytes = 0,
  }) async =>
      await autoDownloadBlockReason(
        mediaType: mediaType,
        chatType: chatType,
        sizeBytes: sizeBytes,
      ) ==
      null;

  Future<bool> isAutoplayEnabled(String mediaType) async {
    final settings = await loadSettings();
    final autoplay = _asMap(settings['autoplay']);
    return autoplay[_normalizeMediaType(mediaType)] == true;
  }

  Future<bool> isStreamingEnabled() async {
    final settings = await loadSettings();
    return settings['streamingEnabled'] == true;
  }

  Future<bool> shouldSaveToGallery({
    required String mediaType,
    required String chatType,
    required int sizeBytes,
  }) async {
    final settings = await loadSettings();
    final policy = _asMap(settings['saveToGallery']);
    final chatKey = _normalizeChatType(chatType);
    final media = _normalizeMediaType(mediaType);
    if (policy[chatKey] != true) return false;
    if (media == 'photos' && policy['photos'] != true) return false;
    final isVideo = media == 'videos' || media == 'videoNotes';
    if (isVideo) {
      if (policy['videos'] != true) return false;
      final limit = int.tryParse((policy['maxVideoBytes'] ?? 0).toString()) ?? 0;
      if (limit > 0 && sizeBytes > limit) return false;
    }
    return media == 'photos' || isVideo;
  }

  Future<bool> saveDownloadedMediaIfEnabled(
    String path, {
    required String mediaType,
    required String chatType,
    int sizeBytes = 0,
  }) async {
    final file = File(path);
    if (!await file.exists()) return false;
    final actualSize = sizeBytes > 0 ? sizeBytes : await file.length();
    if (!await shouldSaveToGallery(
      mediaType: mediaType,
      chatType: chatType,
      sizeBytes: actualSize,
    )) {
      return false;
    }
    return saveFileToGallery(
      path,
      kind: mediaType.toLowerCase().contains('video') ? 'video' : 'photo',
    );
  }

  Future<bool> saveFileToGallery(String path, {String kind = 'photo'}) async {
    final file = File(path);
    if (!await file.exists() || await file.length() <= 0) return false;
    final scope = await accountScope();
    final galleryKey = 'gallery-saved:' + scope;
    final box = await _settingsBox();
    final saved = _asMap(box.get(galleryKey));
    final stat = await file.stat();
    final identity = _stableCacheHash(file.path + '|' + stat.size.toString()).toRadixString(16);
    if (saved[identity] == true) return true;
    try {
      final result = await _channel.invokeMethod<bool>(
        'saveToGallery',
        <String, dynamic>{'path': file.path, 'kind': kind},
      );
      if (result == true) {
        saved[identity] = true;
        await box.put(galleryKey, saved);
      }
      return result == true;
    } catch (error) {
      debugPrint('Zenora gallery save failed: ' + error.toString());
      return false;
    }
  }

  /// Returns an account-scoped breakdown of files that can be removed from the
  /// app cache. The names intentionally match the Telegram Storage Usage UI.
  Future<Map<String, int>> storageUsage() async {
    final support = await getApplicationSupportDirectory();
    final documents = await getApplicationDocumentsDirectory();
    final scope = await accountScope();
    final totals = <String, int>{
      'videos': 0,
      'documents': 0,
      'music': 0,
      'profilePhotos': 0,
      'stickers': 0,
      'photos': 0,
      'voiceMessages': 0,
      'miscellaneous': 0,
      'stories': 0,
      'other': 0,
    };
    await _scanDirectory(
      Directory(support.path + '/zenora-avatar-cache'),
      totals,
      forcedCategory: 'profilePhotos',
    );
    await _scanDirectory(
      Directory(support.path + '/zenora-media-previews/' + scope),
      totals,
    );
    await _scanDirectory(
      Directory(support.path + '/zenora-stickers/' + scope),
      totals,
      forcedCategory: 'stickers',
    );
    await _scanDirectory(
      Directory(support.path + '/zenora-legacy-media/' + scope),
      totals,
    );
    await _scanDirectory(
      Directory(support.path + '/zenora-video-notes/' + scope),
      totals,
      forcedCategory: 'videos',
    );
    await _scanDirectory(
      Directory(documents.path + '/zenora-voice-cache/' + scope),
      totals,
    );
    await _scanDirectory(
      Directory(support.path + '/zenora-offline'),
      totals,
      nameFilter: scope,
    );
    // Outgoing-media derivatives are a real on-device cache too. They were
    // previously omitted from both Storage Usage and the general cache budget.
    await _scanDirectory(
      Directory(support.path + '/zenora_media_derivatives_v3'),
      totals,
    );
    return totals;
  }

  Future<void> _scanDirectory(
    Directory directory,
    Map<String, int> totals, {
    String? forcedCategory,
    String? nameFilter,
  }) async {
    if (!await directory.exists()) return;
    try {
      await for (final entity in directory.list(recursive: true, followLinks: false)) {
        if (entity is! File || entity.path.endsWith('.part')) continue;
        final name = entity.uri.pathSegments.last;
        if (nameFilter != null && !name.contains(nameFilter)) continue;
        try {
          final category = forcedCategory ?? _cacheCategory(entity.path);
          totals[category] = (totals[category] ?? 0) + await entity.length();
        } catch (_) {}
      }
    } catch (error) {
      debugPrint('Zenora storage scan failed for ' + directory.path + ': ' + error.toString());
    }
  }

  String _cacheCategory(String path) {
    final lower = path.toLowerCase();
    final name = lower.split('/').last;
    final extension = name.contains('.') ? name.split('.').last : '';
    if (lower.contains('/zenora-stickers/')) return 'stickers';
    if (lower.contains('/zenora-avatar-cache/')) return 'profilePhotos';
    if (lower.contains('/zenora-video-notes/')) return 'videos';
    // zenora-voice-cache is also the durable protected-media cache for
    // photos, videos, documents and music. Classify its actual cache key rather
    // than treating every file in that directory as a voice message.
    if (name.startsWith('voice-') ||
        name.startsWith('voice_message') ||
        name.startsWith('voicemessage')) {
      return 'voiceMessages';
    }
    if (lower.contains('story') || name.startsWith('story_')) return 'stories';
    const images = <String>{
      'jpg','jpeg','png','webp','avif','bmp','heic','heif'
    };
    const videos = <String>{'mp4','webm','mov','mkv','ogv','3gp','m4v','gif'};
    const audio = <String>{'mp3','m4a','aac','ogg','wav','flac','opus','audio'};
    const documents = <String>{
      'pdf','doc','docx','xls','xlsx','ppt','pptx','txt','rtf','zip',
      'rar','7z','tar','gz','csv','apk','epub'
    };
    if (images.contains(extension)) return 'photos';
    if (videos.contains(extension)) return 'videos';
    if (audio.contains(extension)) return 'music';
    if (documents.contains(extension)) return 'documents';
    if (extension == 'json' || extension == 'tgs') return 'miscellaneous';
    return 'other';
  }

  Future<int> clearCache(Set<String> categories) async {
    if (categories.isEmpty) return 0;
    final support = await getApplicationSupportDirectory();
    final documents = await getApplicationDocumentsDirectory();
    final scope = await accountScope();
    final roots = <({Directory directory, String? forced, String? filter})>[
      (directory: Directory(support.path + '/zenora-avatar-cache'), forced: 'profilePhotos', filter: null),
      (directory: Directory(support.path + '/zenora-media-previews/' + scope), forced: null, filter: null),
      (directory: Directory(support.path + '/zenora-stickers/' + scope), forced: 'stickers', filter: null),
      (directory: Directory(support.path + '/zenora-legacy-media/' + scope), forced: null, filter: null),
      (directory: Directory(support.path + '/zenora-video-notes/' + scope), forced: 'videos', filter: null),
      (directory: Directory(documents.path + '/zenora-voice-cache/' + scope), forced: null, filter: null),
      (directory: Directory(support.path + '/zenora-offline'), forced: null, filter: scope),
      (directory: Directory(support.path + '/zenora_media_derivatives_v3'), forced: null, filter: null),
    ];
    var deletedBytes = 0;
    for (final root in roots) {
      if (!await root.directory.exists()) continue;
      try {
        await for (final entity in root.directory.list(recursive: true, followLinks: false)) {
          if (entity is! File || entity.path.endsWith('.part')) continue;
          if (root.filter != null && !entity.uri.pathSegments.last.contains(root.filter!)) continue;
          try {
            final category = root.forced ?? _cacheCategory(entity.path);
            if (!categories.contains('all') && !categories.contains(category)) continue;
            final size = await entity.length();
            await entity.delete();
            deletedBytes += size;
          } catch (error) {
            debugPrint('Zenora selected cache entry could not be removed: $error');
          }
        }
      } catch (error) {
        debugPrint('Zenora cache cleanup failed for ' + root.directory.path + ': ' + error.toString());
      }
    }
    return deletedBytes;
  }

  /// Enforces the combined cache budget and optional age-based retention.
  /// Partial files and the just-created file are never removed.
  Future<int> enforceGlobalCacheLimit({String? keepPath}) async {
    final settings = await loadSettings();
    final maxBytes = int.tryParse((settings['maxCacheBytes'] ?? 0).toString()) ?? 0;
    final keepDays = int.tryParse((settings['keepMediaDays'] ?? 30).toString()) ?? 30;
    final support = await getApplicationSupportDirectory();
    final documents = await getApplicationDocumentsDirectory();
    final scope = await accountScope();
    final directories = <Directory>[
      Directory(support.path + '/zenora-avatar-cache'),
      Directory(support.path + '/zenora-media-previews/' + scope),
      Directory(support.path + '/zenora-stickers/' + scope),
      Directory(support.path + '/zenora-legacy-media/' + scope),
      Directory(support.path + '/zenora-video-notes/' + scope),
      Directory(documents.path + '/zenora-voice-cache/' + scope),
      Directory(support.path + '/zenora-offline'),
      Directory(support.path + '/zenora_media_derivatives_v3'),
    ];
    final files = <({File file, int size, DateTime modified})>[];
    var total = 0;
    for (final directory in directories) {
      if (!await directory.exists()) continue;
      try {
        await for (final entity in directory.list(recursive: true, followLinks: false)) {
          if (entity is! File || entity.path.endsWith('.part')) continue;
          if (directory.path.endsWith('/zenora-offline') &&
              !entity.uri.pathSegments.last.contains(scope)) continue;
          try {
            final stat = await entity.stat();
            files.add((file: entity, size: stat.size, modified: stat.modified));
            total += stat.size;
          } catch (_) {}
        }
      } catch (_) {}
    }

    var deleted = 0;
    final now = DateTime.now();
    files.sort((a, b) => a.modified.compareTo(b.modified));
    for (final entry in files) {
      if (entry.file.path == keepPath) continue;
      final tooOld = keepDays > 0 &&
          entry.modified.isBefore(now.subtract(Duration(days: keepDays)));
      final overLimit = maxBytes > 0 && total > maxBytes;
      final recentlyUsed = now.difference(entry.modified) < const Duration(minutes: 2);
      if (!tooOld && (!overLimit || recentlyUsed)) continue;
      try {
        await entry.file.delete();
        total -= entry.size;
        deleted += entry.size;
      } catch (_) {}
    }
    return deleted;
  }

  /// Device volume capacity is queried natively and does not require storage
  /// permissions. A zero value means the platform API is unavailable.
  Future<Map<String, int>> deviceStorageInfo() async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'getDeviceStorageInfo',
      );
      return <String, int>{
        'totalBytes': int.tryParse((result?['totalBytes'] ?? 0).toString()) ?? 0,
        'availableBytes': int.tryParse((result?['availableBytes'] ?? 0).toString()) ?? 0,
      };
    } catch (error) {
      debugPrint('Zenora device storage information unavailable: $error');
      return <String, int>{'totalBytes': 0, 'availableBytes': 0};
    }
  }

  Future<Map<String, dynamic>> usageStatistics() async {
    final scope = await accountScope();
    final box = await _settingsBox();
    final raw = _asMap(box.get('usage:' + scope));
    if (raw.isEmpty || raw['since'] == null) {
      final initial = <String, dynamic>{
        'since': DateTime.now().toIso8601String(),
        'sent': 0,
        'received': 0,
        'networks': <String, dynamic>{},
      };
      await box.put('usage:' + scope, initial);
      return initial;
    }
    return raw;
  }

  Future<void> resetUsageStatistics() async {
    final scope = await accountScope();
    final box = await _settingsBox();
    await box.put('usage:' + scope, <String, dynamic>{
      'since': DateTime.now().toIso8601String(),
      'sent': 0,
      'received': 0,
      'networks': <String, dynamic>{},
    });
  }

  String _normalizeUsageCategory(String category) {
    switch (category.toLowerCase()) {
      case 'photo': case 'photos': case 'image': case 'images': return 'photos';
      case 'video': case 'videos': case 'gif': case 'gifs': case 'video_note': return 'videos';
      case 'file': case 'files': case 'document': case 'documents': return 'documents';
      case 'audio': case 'music': case 'song': return 'music';
      case 'voice': case 'voice_message': case 'voice_messages': case 'voicemessages': return 'voiceMessages';
      case 'sticker': case 'stickers': case 'emoji': return 'stickers';
      case 'story': case 'stories': return 'stories';
      case 'message': case 'messages': case 'text': return 'messages';
      case 'avatar': case 'avatars': case 'profilephotos': case 'profile_photos': return 'photos';
      case 'miscellaneous': case 'other': return 'other';
      default: return 'other';
    }
  }

  /// Serializes read-modify-write updates so concurrent upload/download progress
  /// callbacks cannot overwrite each other's byte increments in Hive.
  Future<void> recordTransfer({
    required String direction,
    required int bytes,
    String category = 'other',
  }) {
    if (bytes <= 0 || !<String>{'sent', 'received'}.contains(direction)) {
      return Future<void>.value();
    }
    final previous = _usageWriteTail;
    final gate = Completer<void>();
    _usageWriteTail = gate.future;
    return () async {
      try {
        await previous;
        await _recordTransfer(
          direction: direction,
          bytes: bytes,
          category: category,
        );
      } finally {
        if (!gate.isCompleted) gate.complete();
      }
    }();
  }

  Future<void> _recordTransfer({
    required String direction,
    required int bytes,
    required String category,
  }) async {
    try {
      final scope = await accountScope();
      final box = await _settingsBox();
      final current = _asMap(box.get('usage:' + scope));
      final usage = current['since'] != null
          ? current
          : <String, dynamic>{
              'since': DateTime.now().toIso8601String(),
              'sent': 0,
              'received': 0,
              'networks': <String, dynamic>{},
            };
      usage[direction] =
          (int.tryParse((usage[direction] ?? 0).toString()) ?? 0) + bytes;
      final state = await getNetworkState();
      final transport = (state['transport'] ?? 'unknown').toString();
      final network = state['roaming'] == true ? 'roaming' : transport;
      final normalizedCategory = _normalizeUsageCategory(category);
      final networks = _asMap(usage['networks']);
      final entry = _asMap(networks[network]);
      entry[direction] =
          (int.tryParse((entry[direction] ?? 0).toString()) ?? 0) + bytes;
      entry[normalizedCategory] =
          (int.tryParse((entry[normalizedCategory] ?? 0).toString()) ?? 0) + bytes;
      final categoryTotals = _asMap(entry['categories']);
      final categoryEntry = _asMap(categoryTotals[normalizedCategory]);
      categoryEntry[direction] =
          (int.tryParse((categoryEntry[direction] ?? 0).toString()) ?? 0) + bytes;
      categoryEntry['total'] =
          (int.tryParse((categoryEntry['total'] ?? 0).toString()) ?? 0) + bytes;
      categoryTotals[normalizedCategory] = categoryEntry;
      entry['categories'] = categoryTotals;
      networks[network] = entry;
      usage['networks'] = networks;
      await box.put('usage:' + scope, usage);
    } catch (error) {
      debugPrint('Zenora network usage accounting failed: ' + error.toString());
    }
  }

  Future<Map<String, dynamic>> proxySettings() async {
    final settings = await loadSettings();
    final proxy = _asMap(settings['proxy']);
    final encrypted = (proxy['passwordEncrypted'] ?? '').toString();
    var password = '';
    if (encrypted.isNotEmpty) {
      try {
        password = await _channel.invokeMethod<String>(
              'decryptSecret',
              encrypted,
            ) ??
            '';
      } catch (error) {
        debugPrint('Proxy credential could not be decrypted: ' + error.toString());
      }
    }
    proxy['password'] = password;
    return proxy;
  }

  Future<void> saveProxySettings({
    required bool enabled,
    required String host,
    required int port,
    String username = '',
    String password = '',
  }) async {
    var encryptedPassword = '';
    if (password.isNotEmpty) {
      try {
        encryptedPassword = await _channel.invokeMethod<String>(
              'encryptSecret',
              password,
            ) ??
            '';
      } catch (error) {
        throw StateError(
          'Secure proxy credential storage is unavailable on this device: ' +
              error.toString(),
        );
      }
      if (encryptedPassword.isEmpty) {
        throw StateError('Proxy credentials could not be stored securely.');
      }
    }
    await setValue('proxy', <String, dynamic>{
      'enabled': enabled,
      'host': host.trim(),
      'port': port,
      'username': username,
      'passwordEncrypted': encryptedPassword,
    });
  }

  Future<String> cacheLimitLabel() async {
    final settings = await loadSettings();
    final value = int.tryParse((settings['maxCacheBytes'] ?? 0).toString()) ?? 0;
    if (value <= 0) return 'Unlimited';
    final gb = value / (1024 * 1024 * 1024);
    return gb >= 1 ? gb.toStringAsFixed(1) + ' GB' : (value / (1024 * 1024)).round().toString() + ' MB';
  }
}
