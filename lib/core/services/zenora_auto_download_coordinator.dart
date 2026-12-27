
import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:hive/hive.dart';

/// Local-only policy. It is not synchronized to Web or user-profile API settings.
class ZenoraAutoDownloadSettings {
  ZenoraAutoDownloadSettings({
    Map<String, bool>? networkEnabled,
    Map<String, Map<String, bool>>? mediaEnabled,
    Map<String, int>? presets,
  })  : networkEnabled = networkEnabled ?? _defaultNetworks,
        mediaEnabled = mediaEnabled ?? _defaultMedia,
        presets = presets ?? _defaultPresets;

  static final Map<String, bool> _defaultNetworks = <String, bool>{
    'mobile': true,
    'wifi': true,
    'roaming': true,
  };

  static final Map<String, bool> _defaultMediaForNetwork = <String, bool>{
    'photo': true,
    'video': true,
    'videoNote': true,
    'gif': true,
    'file': true,
    'voice': true,
    'music': false,
  };

  static final Map<String, Map<String, bool>> _defaultMedia =
      <String, Map<String, bool>>{
    'mobile': Map<String, bool>.from(_defaultMediaForNetwork),
    'wifi': Map<String, bool>.from(_defaultMediaForNetwork),
    'roaming': <String, bool>{
      ..._defaultMediaForNetwork,
      'video': false,
      'videoNote': false,
      'gif': false,
      'file': false,
      'music': false,
    },
  };

  static final Map<String, int> _defaultPresets = <String, int>{
    'mobile': 0,
    'wifi': 0,
    'roaming': 0,
  };

  final Map<String, bool> networkEnabled;
  final Map<String, Map<String, bool>> mediaEnabled;
  final Map<String, int> presets;

  factory ZenoraAutoDownloadSettings.defaults() =>
      ZenoraAutoDownloadSettings();

  factory ZenoraAutoDownloadSettings.fromMap(Map<dynamic, dynamic>? raw) {
    final defaults = ZenoraAutoDownloadSettings.defaults();
    final rawNetworks = _asMap(raw?['networkEnabled']);
    final rawMedia = _asMap(raw?['mediaEnabled']);
    final rawPresets = _asMap(raw?['presets']);

    return ZenoraAutoDownloadSettings(
      networkEnabled: <String, bool>{
        for (final entry in defaults.networkEnabled.entries)
          entry.key: _asBool(rawNetworks[entry.key], entry.value),
      },
      mediaEnabled: <String, Map<String, bool>>{
        for (final network in defaults.mediaEnabled.entries)
          network.key: <String, bool>{
            for (final media in network.value.entries)
              media.key: _asBool(
                _asMap(rawMedia[network.key])[media.key],
                media.value,
              ),
          },
      },
      presets: <String, int>{
        for (final entry in defaults.presets.entries)
          entry.key: _asInt(rawPresets[entry.key], entry.value).clamp(0, 2).toInt(),
      },
    );
  }

  static Map<String, dynamic> _asMap(dynamic value) {
    if (value is! Map) return <String, dynamic>{};
    return value.map((key, item) => MapEntry(key.toString(), item));
  }

  static bool _asBool(dynamic value, bool fallback) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) return value == '1' || value.toLowerCase() == 'true';
    return fallback;
  }

  static int _asInt(dynamic value, int fallback) =>
      value is num ? value.toInt() : int.tryParse('$value') ?? fallback;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'networkEnabled': Map<String, bool>.from(networkEnabled),
        'mediaEnabled': <String, Map<String, bool>>{
          for (final entry in mediaEnabled.entries)
            entry.key: Map<String, bool>.from(entry.value),
        },
        'presets': Map<String, int>.from(presets),
      };

  ZenoraAutoDownloadSettings copyWith({
    Map<String, bool>? networkEnabled,
    Map<String, Map<String, bool>>? mediaEnabled,
    Map<String, int>? presets,
  }) =>
      ZenoraAutoDownloadSettings(
        networkEnabled: networkEnabled ?? Map<String, bool>.from(this.networkEnabled),
        mediaEnabled: mediaEnabled ?? <String, Map<String, bool>>{
          for (final entry in this.mediaEnabled.entries)
            entry.key: Map<String, bool>.from(entry.value),
        },
        presets: presets ?? Map<String, int>.from(this.presets),
      );

  Map<String, bool> mediaForNetwork(String network) =>
      Map<String, bool>.from(mediaEnabled[network] ?? _defaultMediaForNetwork);

  int maxBytesFor(String mediaType, String network) {
    final preset = (presets[network] ?? 0).clamp(0, 2).toInt();
    final isVideo = mediaType == 'video' ||
        mediaType == 'videoNote' ||
        mediaType == 'gif';
    final isFile = mediaType == 'file' || mediaType == 'music';

    if (mediaType == 'voice') return 20 * 1024 * 1024;
    if (!isVideo && !isFile) return 0;

    const videoMobile = <int>[10, 30, 200];
    const videoWifi = <int>[15, 50, 500];
    const fileMobile = <int>[1, 10, 100];
    const fileWifi = <int>[3, 20, 1000];
    const videoRoaming = <int>[2, 5, 10];
    const fileRoaming = <int>[1, 2, 3];

    if (network == 'roaming') {
      return (isVideo ? videoRoaming[preset] : fileRoaming[preset]) * 1024 * 1024;
    }
    final videoMb = network == 'wifi' ? videoWifi[preset] : videoMobile[preset];
    final fileMb = network == 'wifi' ? fileWifi[preset] : fileMobile[preset];
    return (isVideo ? videoMb : fileMb) * 1024 * 1024;
  }

  bool allows(String mediaType, int sizeBytes, String network) {
    if (network == 'offline' || networkEnabled[network] != true) return false;
    if (mediaEnabled[network]?[mediaType] != true) return false;
    if (mediaType == 'photo') return true;

    final maxBytes = maxBytesFor(mediaType, network);
    if (maxBytes <= 0) return false;

    // Voice messages are small and stay eligible when the server omits size.
    // Unknown-size videos and documents remain manual to avoid unexpected data.
    if (sizeBytes <= 0) return mediaType == 'voice';
    return sizeBytes <= maxBytes;
  }
}

class _ZenoraAutoDownloadTask {
  _ZenoraAutoDownloadTask({
    required this.key,
    required this.mediaType,
    required this.sizeBytes,
    required this.download,
    required this.isMounted,
    this.cancel,
  });

  final String key;
  final String mediaType;
  final int sizeBytes;
  final Future<void> Function() download;
  final bool Function() isMounted;
  final VoidCallback? cancel;
  bool queued = false;
  bool running = false;
  bool failed = false;
  bool cancelledByPolicy = false;
}

/// App-wide automatic download coordinator with local policy, network
/// observation, a bounded queue and re-evaluation after connectivity changes.
class ZenoraAutoDownloadCoordinator with WidgetsBindingObserver {
  ZenoraAutoDownloadCoordinator._();

  static final ZenoraAutoDownloadCoordinator instance =
      ZenoraAutoDownloadCoordinator._();

  static const String _settingsBoxName = 'zenora-auto-download-settings';
  static const String _settingsKey = 'policy-v1';
  static const MethodChannel _networkMethod =
      MethodChannel('zenora/autodownload_network');
  static const EventChannel _networkEvents =
      EventChannel('zenora/autodownload_network_events');
  static const int _maxConcurrent = 3;
  static const int _maxPending = 400;

  final Map<String, _ZenoraAutoDownloadTask> _tasks =
      <String, _ZenoraAutoDownloadTask>{};
  final Queue<String> _queue = Queue<String>();
  StreamSubscription<dynamic>? _networkSubscription;
  String _networkType = 'mobile';
  int _activeCount = 0;
  bool _initialized = false;
  Future<void>? _initializing;

  bool get isInitialized => _initialized;
  String get currentNetworkType => _networkType;

  Future<void> initialize() {
    if (_initialized) return Future<void>.value();
    return _initializing ??= _initialize();
  }

  Future<void> _initialize() async {
    if (!Hive.isBoxOpen(_settingsBoxName)) {
      await Hive.openBox<Map>(_settingsBoxName);
    }
    WidgetsBinding.instance.addObserver(this);
    await refreshNetworkType(notify: false);
    _networkSubscription = _networkEvents.receiveBroadcastStream().listen(
      (dynamic value) {
        final next = _normalizeNetwork(value);
        if (next != _networkType) {
          _networkType = next;
          unawaited(_reevaluateAll());
        }
      },
      onError: (Object error) {
        debugPrint('[Zenora auto-download] network event stream failed: $error');
      },
    );
    _initialized = true;
  }

  String _normalizeNetwork(dynamic value) {
    final normalized = (value ?? '').toString().trim().toLowerCase();
    if (normalized == 'wifi' || normalized == 'mobile' ||
        normalized == 'roaming' || normalized == 'offline') {
      return normalized;
    }
    return 'offline';
  }

  Future<void> refreshNetworkType({bool notify = true}) async {
    try {
      final result = await _networkMethod.invokeMethod<String>('getNetworkType');
      _networkType = _normalizeNetwork(result);
    } catch (error) {
      // Fail closed when native connectivity cannot be inspected. Never
      // guess a metered network and start a transfer without a known policy.
      _networkType = 'offline';
      debugPrint('[Zenora auto-download] network detection fallback: $error');
    }
    if (notify) await _reevaluateAll();
  }

  Future<ZenoraAutoDownloadSettings> loadSettings() async {
    if (!Hive.isBoxOpen(_settingsBoxName)) await initialize();
    final raw = Hive.box<Map>(_settingsBoxName).get(_settingsKey);
    return ZenoraAutoDownloadSettings.fromMap(raw);
  }

  Future<void> _saveSettings(ZenoraAutoDownloadSettings settings) async {
    if (!Hive.isBoxOpen(_settingsBoxName)) await initialize();
    await Hive.box<Map>(_settingsBoxName).put(_settingsKey, settings.toMap());
    await _reevaluateAll();
  }

  Future<void> setNetworkEnabled(String network, bool enabled) async {
    final settings = await loadSettings();
    final values = Map<String, bool>.from(settings.networkEnabled)
      ..[network] = enabled;
    await _saveSettings(settings.copyWith(networkEnabled: values));
  }

  Future<void> setMediaEnabled(
    String network,
    String mediaType,
    bool enabled,
  ) async {
    final settings = await loadSettings();
    final values = <String, Map<String, bool>>{
      for (final entry in settings.mediaEnabled.entries)
        entry.key: Map<String, bool>.from(entry.value),
    };
    final networkValues = Map<String, bool>.from(
      values[network] ?? ZenoraAutoDownloadSettings.defaults().mediaForNetwork(network),
    )..[mediaType] = enabled;
    values[network] = networkValues;
    await _saveSettings(settings.copyWith(mediaEnabled: values));
  }

  Future<void> setPreset(String network, int preset) async {
    final settings = await loadSettings();
    final values = Map<String, int>.from(settings.presets)
      ..[network] = preset.clamp(0, 2).toInt();
    await _saveSettings(settings.copyWith(presets: values));
  }

  Future<void> resetSettings() async {
    await _saveSettings(ZenoraAutoDownloadSettings.defaults());
  }

  Future<void> schedule({
    required String cacheKey,
    required String mediaType,
    required int sizeBytes,
    required Future<void> Function() download,
    required bool Function() isMounted,
    VoidCallback? cancel,
  }) async {
    if (!_initialized) await initialize();
    final key = cacheKey.trim();
    if (key.isEmpty || !isMounted()) return;

    final existing = _tasks[key];
    if (existing != null) {
      if (!existing.running && !existing.queued) {
        existing.failed = false;
        await _enqueueIfAllowed(existing);
      }
      return;
    }
    if (_tasks.length >= _maxPending) {
      debugPrint('[Zenora auto-download] pending queue limit reached');
      return;
    }

    final task = _ZenoraAutoDownloadTask(
      key: key,
      mediaType: mediaType,
      sizeBytes: sizeBytes,
      download: download,
      isMounted: isMounted,
      cancel: cancel,
    );
    _tasks[key] = task;
    await _enqueueIfAllowed(task);
  }

  Future<bool> _isAllowed(_ZenoraAutoDownloadTask task) async {
    if (!task.isMounted()) return false;
    final settings = await loadSettings();
    return settings.allows(task.mediaType, task.sizeBytes, _networkType);
  }

  Future<void> _enqueueIfAllowed(_ZenoraAutoDownloadTask task) async {
    if (task.running || task.queued || !_tasks.containsKey(task.key)) return;
    if (!task.isMounted()) {
      _tasks.remove(task.key);
      return;
    }
    if (!await _isAllowed(task)) return;
    task.queued = true;
    _queue.addLast(task.key);
    _pumpQueue();
  }

  void _pumpQueue() {
    while (_activeCount < _maxConcurrent && _queue.isNotEmpty) {
      final key = _queue.removeFirst();
      final task = _tasks[key];
      if (task == null || !task.queued || task.running) continue;
      task.queued = false;
      _activeCount++;
      task.running = true;
      unawaited(_runTask(task));
    }
  }

  Future<void> _runTask(_ZenoraAutoDownloadTask task) async {
    try {
      if (!await _isAllowed(task)) {
        task.cancelledByPolicy = true;
        return;
      }
      await task.download();
      if (!task.cancelledByPolicy) _tasks.remove(task.key);
    } catch (error) {
      task.failed = true;
      debugPrint('[Zenora auto-download] ' + task.mediaType + ' ' + task.key + ' failed: ' + error.toString());
    } finally {
      task.running = false;
      _activeCount = (_activeCount - 1).clamp(0, _maxConcurrent).toInt();
      if (task.cancelledByPolicy) {
        task.cancelledByPolicy = false;
        if (!task.isMounted()) {
          _tasks.remove(task.key);
        } else {
          unawaited(_enqueueIfAllowed(task));
        }
      } else if (!task.isMounted()) {
        _tasks.remove(task.key);
      }
      _pumpQueue();
    }
  }

  Future<void> _reevaluateAll() async {
    if (!_initialized) return;
    final tasks = List<_ZenoraAutoDownloadTask>.from(_tasks.values);
    for (final task in tasks) {
      if (!task.isMounted()) {
        if (!task.running) _tasks.remove(task.key);
        continue;
      }
      if (task.running) {
        if (!await _isAllowed(task)) {
          task.cancelledByPolicy = true;
          try {
            task.cancel?.call();
          } catch (_) {}
        }
      } else {
        task.failed = false;
        await _enqueueIfAllowed(task);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(refreshNetworkType());
  }
}
