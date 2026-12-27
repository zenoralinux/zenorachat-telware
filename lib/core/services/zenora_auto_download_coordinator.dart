import 'dart:async';
import 'dart:collection';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:hive/hive.dart';

/// Local-only policy shared by mobile data, Wi-Fi and roaming.
/// It is not synchronized to Web or user-profile API settings.
class ZenoraAutoDownloadSettings {
  ZenoraAutoDownloadSettings({
    this.enabled = true,
    Map<String, bool>? mediaEnabled,
    int preset = 0,
  })  : mediaEnabled = Map<String, bool>.from(
          mediaEnabled ?? _defaultMedia,
        ),
        preset = preset.clamp(0, 2).toInt();

  static const Map<String, bool> _defaultMedia = <String, bool>{
    'photo': true,
    'video': true,
    'videoNote': true,
    'gif': true,
    'voice': true,
    'music': false,
    'file': true,
  };

  final bool enabled;
  final Map<String, bool> mediaEnabled;
  final int preset;

  factory ZenoraAutoDownloadSettings.defaults() =>
      ZenoraAutoDownloadSettings();

  factory ZenoraAutoDownloadSettings.fromMap(Map<dynamic, dynamic>? raw) {
    final rawMedia = _asMap(raw?['mediaEnabled']);
    return ZenoraAutoDownloadSettings(
      enabled: _asBool(raw?['enabled'], true),
      mediaEnabled: <String, bool>{
        for (final entry in _defaultMedia.entries)
          entry.key: _asBool(rawMedia[entry.key], entry.value),
      },
      preset: _asInt(raw?['preset'], 0).clamp(0, 2).toInt(),
    );
  }

  /// Migrate the former mobile/Wi-Fi/roaming profiles into one profile.
  /// Media switches are merged with OR across enabled legacy profiles, and
  /// the smallest selected size preset is retained to avoid raising data use.
  factory ZenoraAutoDownloadSettings.fromLegacyMap(
    Map<dynamic, dynamic>? raw,
  ) {
    final rawNetworks = _asMap(raw?['networkEnabled']);
    final rawMedia = _asMap(raw?['mediaEnabled']);
    final rawPresets = _asMap(raw?['presets']);
    const networks = <String>['mobile', 'wifi', 'roaming'];

    final enabledNetworks = networks
        .where((network) => _asBool(rawNetworks[network], true))
        .toList(growable: false);
    final mergeNetworks =
        enabledNetworks.isEmpty ? networks : enabledNetworks;

    final mergedMedia = <String, bool>{};
    for (final media in _defaultMedia.keys) {
      mergedMedia[media] = mergeNetworks.any((network) {
        final networkDefaults = network == 'roaming'
            ? const <String, bool>{
                'photo': true,
                'video': false,
                'videoNote': false,
                'gif': false,
                'voice': true,
                'music': false,
                'file': false,
              }
            : _defaultMedia;
        final profile = _asMap(rawMedia[network]);
        return _asBool(profile[media], networkDefaults[media] ?? false);
      });
    }

    var conservativePreset = 0;
    if (enabledNetworks.isNotEmpty) {
      conservativePreset = 2;
      for (final network in enabledNetworks) {
        final value = _asInt(rawPresets[network], 0).clamp(0, 2).toInt();
        if (value < conservativePreset) conservativePreset = value;
      }
    }

    return ZenoraAutoDownloadSettings(
      enabled: enabledNetworks.isNotEmpty,
      mediaEnabled: mergedMedia,
      preset: conservativePreset,
    );
  }

  static Map<String, dynamic> _asMap(dynamic value) {
    if (value is! Map) return <String, dynamic>{};
    return value.map((key, item) => MapEntry(key.toString(), item));
  }

  static bool _asBool(dynamic value, bool fallback) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      return value == '1' || value.toLowerCase() == 'true';
    }
    return fallback;
  }

  static int _asInt(dynamic value, int fallback) =>
      value is num ? value.toInt() : int.tryParse('$value') ?? fallback;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'schemaVersion': 2,
        'enabled': enabled,
        'mediaEnabled': Map<String, bool>.from(mediaEnabled),
        'preset': preset,
      };

  ZenoraAutoDownloadSettings copyWith({
    bool? enabled,
    Map<String, bool>? mediaEnabled,
    int? preset,
  }) =>
      ZenoraAutoDownloadSettings(
        enabled: enabled ?? this.enabled,
        mediaEnabled: mediaEnabled ?? this.mediaEnabled,
        preset: preset ?? this.preset,
      );

  int maxBytesFor(String mediaType) {
    final level = preset.clamp(0, 2).toInt();
    const videoMegabytes = <int>[10, 30, 200];
    const fileMegabytes = <int>[1, 10, 100];

    if (mediaType == 'voice') return 20 * 1024 * 1024;
    if (mediaType == 'video' ||
        mediaType == 'videoNote' ||
        mediaType == 'gif') {
      return videoMegabytes[level] * 1024 * 1024;
    }
    if (mediaType == 'file' || mediaType == 'music') {
      return fileMegabytes[level] * 1024 * 1024;
    }
    return 0;
  }

  /// The network parameter is only used to pause while fully offline.
  /// Mobile data, Wi-Fi, Ethernet and roaming all use the same policy.
  String rejectionReason(String mediaType, int sizeBytes, String network) {
    if (network == 'offline' || network.isEmpty) return 'network_offline';
    if (!enabled) return 'downloads_disabled';
    if (mediaEnabled[mediaType] != true) return 'media_disabled';
    if (mediaType == 'photo') return 'allowed';

    final maxBytes = maxBytesFor(mediaType);
    if (maxBytes <= 0) return 'media_type_unsupported';

    // Voice remains eligible when older API records omit the file size.
    // Videos and documents with unknown sizes stay manual to prevent
    // unexpectedly downloading large files.
    if (sizeBytes <= 0) {
      return mediaType == 'voice' ? 'allowed' : 'unknown_size';
    }
    if (sizeBytes > maxBytes) return 'size_over_limit';
    return 'allowed';
  }

  bool allows(String mediaType, int sizeBytes, String network) =>
      rejectionReason(mediaType, sizeBytes, network) == 'allowed';
}

class _ZenoraAutoDownloadTask {
  _ZenoraAutoDownloadTask({
    required this.key,
    required this.mediaType,
    required this.sizeBytes,
    required this.download,
    this.cancel,
  });

  final String key;
  final String mediaType;
  final int sizeBytes;
  final Future<void> Function() download;
  final VoidCallback? cancel;

  bool queued = false;
  bool running = false;
  bool failed = false;
  int retryCount = 0;
  DateTime? retryAfter;
  bool cancelledByPolicy = false;
  String lastDecision = '';
}

/// App-wide automatic download coordinator. The message scanner is the only
/// owner of automatic jobs; row widgets only render the resulting media state.
class ZenoraAutoDownloadCoordinator with WidgetsBindingObserver {
  ZenoraAutoDownloadCoordinator._();

  static final ZenoraAutoDownloadCoordinator instance =
      ZenoraAutoDownloadCoordinator._();

  static const String _settingsBoxName = 'zenora-auto-download-settings';
  static const String _settingsKey = 'policy-v2';
  static const String _legacySettingsKey = 'policy-v1';
  static const MethodChannel _networkMethod =
      MethodChannel('zenora/autodownload_network');
  static const EventChannel _networkEvents =
      EventChannel('zenora/autodownload_network_events');
  static const int _maxConcurrent = 3;
  static const int _maxPending = 400;

  final Map<String, _ZenoraAutoDownloadTask> _tasks =
      <String, _ZenoraAutoDownloadTask>{};
  final Set<String> _manuallyCancelledKeys = <String>{};
  final Queue<String> _queue = Queue<String>();
  StreamSubscription<dynamic>? _networkSubscription;
  String _networkType = 'offline';
  String _networkDiagnostic = 'Network state has not been checked yet.';
  DateTime? _lastNetworkCheck;
  int _activeCount = 0;
  bool _initialized = false;
  Future<void>? _initializing;
  Timer? _retryTimer;

  bool get isInitialized => _initialized;
  String get currentNetworkType => _networkType;
  int get activeCount => _activeCount;
  int get pendingCount => _queue.length;
  int get trackedTaskCount => _tasks.length;
  String get networkDiagnostic => _networkDiagnostic;
  DateTime? get lastNetworkCheck => _lastNetworkCheck;

  String get diagnosticSnapshot =>
      'network=$_networkType active=$_activeCount pending=${_queue.length} '
      'tracked=${_tasks.length} lastCheck=${_lastNetworkCheck?.toIso8601String() ?? 'never'} '
      'networkDiagnostic=$_networkDiagnostic';

  Future<void> initialize() {
    if (_initialized) return Future<void>.value();
    final pending = _initializing;
    if (pending != null) return pending;
    final future = _initialize();
    _initializing = future;
    return future.whenComplete(() {
      if (identical(_initializing, future)) _initializing = null;
    });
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
          _setNetworkType(next, 'Native connectivity event: $next');
          debugPrint('[Zenora auto-download] connectivity changed: $next');
          unawaited(_reevaluateAll());
        }
      },
      onError: (Object error) {
        _networkDiagnostic = 'Network event stream failed: $error';
        debugPrint('[Zenora auto-download] $_networkDiagnostic');
        unawaited(refreshNetworkType());
      },
    );
    _initialized = true;
    _retryTimer ??= Timer.periodic(const Duration(seconds: 25), (_) {
      // Refresh connectivity and retry failed or previously offline jobs.
      unawaited(refreshNetworkType());
    });
    debugPrint('[Zenora auto-download] initialized: $diagnosticSnapshot');
  }

  String _normalizeNetwork(dynamic value) {
    final normalized = (value ?? '').toString().trim().toLowerCase();
    if (normalized.isEmpty ||
        normalized == 'offline' ||
        normalized == 'none' ||
        normalized == 'unknown') {
      return 'offline';
    }
    // Network class is deliberately discarded: roaming and mobile data use
    // exactly the same policy as Wi-Fi.
    return 'online';
  }

  void _setNetworkType(String next, String diagnostic) {
    final previous = _networkType;
    _networkType = next;
    _networkDiagnostic = diagnostic;
    _lastNetworkCheck = DateTime.now();

    // A real reconnect should not wait out a stale failure backoff. Keep
    // normal exponential backoff for failures while connectivity is stable.
    if (previous == 'offline' && next == 'online') {
      for (final task in _tasks.values) {
        task.failed = false;
        task.retryAfter = null;
      }
    }
  }

  Future<void> refreshNetworkType({bool notify = true}) async {
    try {
      final result = await _networkMethod.invokeMethod<String>('getNetworkType');
      final next = _normalizeNetwork(result);
      _setNetworkType(next, 'Native connectivity returned $next');
    } catch (error) {
      _setNetworkType('offline', 'Network inspection failed: $error');
      debugPrint('[Zenora auto-download] $_networkDiagnostic');
    }
    if (notify) await _reevaluateAll();
  }

  void reportSkipped({
    required String roomId,
    required String messageId,
    required String mediaType,
    required String reason,
  }) {
    debugPrint(
      '[Zenora auto-download] skipped room=$roomId message=$messageId '
      'type=$mediaType reason=$reason connectivity=$_networkType',
    );
  }

  Future<ZenoraAutoDownloadSettings> loadSettings() async {
    if (!Hive.isBoxOpen(_settingsBoxName)) await initialize();
    final box = Hive.box<Map>(_settingsBoxName);

    final current = box.get(_settingsKey);
    if (current is Map) return ZenoraAutoDownloadSettings.fromMap(current);

    final legacy = box.get(_legacySettingsKey);
    if (legacy is Map) {
      final migrated = ZenoraAutoDownloadSettings.fromLegacyMap(legacy);
      await box.put(_settingsKey, migrated.toMap());
      debugPrint('[Zenora auto-download] migrated legacy network profiles to unified policy-v2');
      return migrated;
    }

    final defaults = ZenoraAutoDownloadSettings.defaults();
    await box.put(_settingsKey, defaults.toMap());
    return defaults;
  }

  Future<void> _saveSettings(ZenoraAutoDownloadSettings settings) async {
    if (!Hive.isBoxOpen(_settingsBoxName)) await initialize();
    await Hive.box<Map>(_settingsBoxName).put(_settingsKey, settings.toMap());
    await _reevaluateAll();
  }

  Future<void> setEnabled(bool enabled) async {
    final settings = await loadSettings();
    await _saveSettings(settings.copyWith(enabled: enabled));
  }

  Future<void> setMediaEnabled(String mediaType, bool enabled) async {
    final settings = await loadSettings();
    final values = Map<String, bool>.from(settings.mediaEnabled)
      ..[mediaType] = enabled;
    await _saveSettings(settings.copyWith(mediaEnabled: values));
  }

  Future<void> setPreset(int preset) async {
    final settings = await loadSettings();
    await _saveSettings(settings.copyWith(preset: preset.clamp(0, 2).toInt()));
  }

  Future<void> resetSettings() async {
    await _saveSettings(ZenoraAutoDownloadSettings.defaults());
  }

  Future<void> schedule({
    required String cacheKey,
    required String mediaType,
    required int sizeBytes,
    required Future<void> Function() download,
    VoidCallback? cancel,
  }) async {
    if (!_initialized) await initialize();
    final key = cacheKey.trim();
    if (key.isEmpty || _manuallyCancelledKeys.contains(key)) return;

    final existing = _tasks[key];
    if (existing != null) {
      if (!existing.running && !existing.queued) {
        final retryAfter = existing.retryAfter;
        if (existing.failed &&
            retryAfter != null &&
            DateTime.now().isBefore(retryAfter)) {
          return;
        }
        existing.failed = false;
        existing.retryAfter = null;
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
      cancel: cancel,
    );
    _tasks[key] = task;
    await _enqueueIfAllowed(task);
  }

  Future<bool> _isAllowed(_ZenoraAutoDownloadTask task) async {
    final settings = await loadSettings();
    final reason =
        settings.rejectionReason(task.mediaType, task.sizeBytes, _networkType);
    if (reason != task.lastDecision) {
      task.lastDecision = reason;
      debugPrint(
        '[Zenora auto-download] decision key=${task.key} '
        'type=${task.mediaType} size=${task.sizeBytes} '
        'connectivity=$_networkType decision=$reason',
      );
    }
    return reason == 'allowed';
  }

  Future<void> _enqueueIfAllowed(_ZenoraAutoDownloadTask task) async {
    if (task.running || task.queued || !_tasks.containsKey(task.key)) return;
    final retryAfter = task.retryAfter;
    if (task.failed &&
        retryAfter != null &&
        DateTime.now().isBefore(retryAfter)) {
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
      if (task.cancelledByPolicy) {
        task.failed = false;
        task.lastDecision = 'cancelled_by_policy';
      } else if (error is DioException &&
          error.type == DioExceptionType.cancel) {
        task.failed = false;
        task.lastDecision = 'cancelled_by_user';
        _manuallyCancelledKeys.add(task.key);
        _tasks.remove(task.key);
        debugPrint('[Zenora auto-download] user cancelled key=${task.key}');
      } else {
        task.failed = true;
        task.retryCount++;
        final retryDelaySeconds = switch (task.retryCount) {
          1 => 5,
          2 => 10,
          3 => 20,
          4 => 40,
          5 => 80,
          _ => 300,
        };
        task.retryAfter =
            DateTime.now().add(Duration(seconds: retryDelaySeconds));
        task.lastDecision = 'download_failed';
        debugPrint(
          '[Zenora auto-download] download failed key=${task.key} '
          'type=${task.mediaType} connectivity=$_networkType '
          'retryIn=${retryDelaySeconds}s error=$error',
        );
      }
    } finally {
      task.running = false;
      _activeCount = (_activeCount - 1).clamp(0, _maxConcurrent).toInt();
      if (task.cancelledByPolicy) {
        task.cancelledByPolicy = false;
        unawaited(_enqueueIfAllowed(task));
      }
      _pumpQueue();
    }
  }

  Future<void> _reevaluateAll() async {
    if (!_initialized) return;
    final tasks = List<_ZenoraAutoDownloadTask>.from(_tasks.values);
    for (final task in tasks) {
      if (task.running) {
        if (!await _isAllowed(task)) {
          task.cancelledByPolicy = true;
          try {
            task.cancel?.call();
          } catch (_) {}
        }
      } else {
        await _enqueueIfAllowed(task);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(refreshNetworkType());
  }
}
