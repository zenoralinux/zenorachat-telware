
import 'dart:async';
import 'dart:collection';

import 'package:dio/dio.dart';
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
    'mobile': false,
    'wifi': false,
    'roaming': false,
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

  /// Existing users must opt in again after the safe-default change. Preserve
  /// media-type preferences and presets; reset only the network master switches.
  factory ZenoraAutoDownloadSettings.migrateLegacy(Map<dynamic, dynamic>? raw) {
    final previous = ZenoraAutoDownloadSettings.fromMap(raw);
    return previous.copyWith(
      networkEnabled: <String, bool>{
        for (final network in _defaultNetworks.keys) network: false,
      },
    );
  }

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

  String rejectionReason(String mediaType, int sizeBytes, String network) {
    if (network == 'offline' || network.isEmpty) return 'network_offline';
    if (networkEnabled[network] != true) return 'network_disabled';
    if (mediaEnabled[network]?[mediaType] != true) return 'media_disabled';
    if (mediaType == 'photo') return 'allowed';

    final maxBytes = maxBytesFor(mediaType, network);
    if (maxBytes <= 0) return 'media_type_unsupported';

    // Voice messages are small and remain eligible when the API omits size.
    // Unknown-size videos and documents stay manual to avoid unexpected data.
    if (sizeBytes <= 0) {
      return mediaType == 'voice' ? 'allowed' : 'unknown_size';
    }
    if (sizeBytes > maxBytes) return 'size_over_limit';
    return 'allowed';
  }

  bool allows(String mediaType, int sizeBytes, String network) =>
      rejectionReason(mediaType, sizeBytes, network) == 'allowed';
}

class _ZenoraAttachedDownload {
  const _ZenoraAttachedDownload({
    required this.download,
    required this.isMounted,
  });

  final Future<void> Function() download;
  final bool Function() isMounted;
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
  final List<_ZenoraAttachedDownload> attachedDownloads =
      <_ZenoraAttachedDownload>[];
  bool queued = false;
  bool running = false;
  bool failed = false;
  int retryCount = 0;
  DateTime? retryAfter;
  bool cancelledByPolicy = false;
  String lastDecision = '';
}

/// App-wide automatic download coordinator with local policy, network
/// observation, a bounded queue and re-evaluation after connectivity changes.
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
    final settingsBox = Hive.box<Map>(_settingsBoxName);
    if (!settingsBox.containsKey(_settingsKey)) {
      final legacy = settingsBox.get(_legacySettingsKey);
      final migrated = legacy == null
          ? ZenoraAutoDownloadSettings.defaults()
          : ZenoraAutoDownloadSettings.migrateLegacy(legacy);
      await settingsBox.put(_settingsKey, migrated.toMap());
    }
    WidgetsBinding.instance.addObserver(this);
    await refreshNetworkType(notify: false);
    _networkSubscription = _networkEvents.receiveBroadcastStream().listen(
      (dynamic value) {
        final next = _normalizeNetwork(value);
        if (next != _networkType) {
          _networkType = next;
          _networkDiagnostic = 'Native network event: $next';
          _lastNetworkCheck = DateTime.now();
          debugPrint('[Zenora auto-download] network changed: $next');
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
      // Re-read native connectivity and retry failed/previously blocked
      // tasks. This also covers OEMs that occasionally omit network callbacks.
      unawaited(refreshNetworkType());
    });
    debugPrint('[Zenora auto-download] initialized: $diagnosticSnapshot');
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
      _networkDiagnostic = 'Native connectivity returned $_networkType';
      _lastNetworkCheck = DateTime.now();
    } catch (error) {
      // Fail closed rather than silently treating an unknown network as Wi-Fi.
      _networkType = 'offline';
      _networkDiagnostic = 'Network inspection failed: $error';
      _lastNetworkCheck = DateTime.now();
      debugPrint('[Zenora auto-download] $_networkDiagnostic');
    }
    if (notify) await _reevaluateAll();
  }

  /// Records a concrete skip reason from the central message scanner.
  void reportSkipped({
    required String roomId,
    required String messageId,
    required String mediaType,
    required String reason,
  }) {
    debugPrint(
      '[Zenora auto-download] skipped room=$roomId message=$messageId '
      'type=$mediaType reason=$reason network=$_networkType',
    );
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
    bool attachToExisting = true,
  }) async {
    if (!_initialized) await initialize();
    final key = cacheKey.trim();
    if (key.isEmpty || !isMounted() || _manuallyCancelledKeys.contains(key)) {
      return;
    }

    final existing = _tasks[key];
    if (existing != null) {
      if (attachToExisting) {
        final observer = _ZenoraAttachedDownload(
          download: download,
          isMounted: isMounted,
        );
        if (existing.running) {
          if (isMounted()) _attachToRunningTask(existing, observer);
        } else {
          existing.attachedDownloads.add(observer);
        }
      }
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
      isMounted: isMounted,
      cancel: cancel,
    );
    _tasks[key] = task;
    await _enqueueIfAllowed(task);
  }

  Future<bool> _isAllowed(_ZenoraAutoDownloadTask task) async {
    if (!task.isMounted()) {
      task.lastDecision = 'task_owner_unavailable';
      return false;
    }
    final settings = await loadSettings();
    final reason =
        settings.rejectionReason(task.mediaType, task.sizeBytes, _networkType);
    if (reason != task.lastDecision) {
      task.lastDecision = reason;
      debugPrint(
        '[Zenora auto-download] decision key=${task.key} '
        'type=${task.mediaType} size=${task.sizeBytes} '
        'network=$_networkType decision=$reason',
      );
    }
    return reason == 'allowed';
  }

  Future<void> _enqueueIfAllowed(_ZenoraAutoDownloadTask task) async {
    if (task.running || task.queued || !_tasks.containsKey(task.key)) return;
    if (!task.isMounted()) {
      _tasks.remove(task.key);
      return;
    }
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

  void _attachToRunningTask(
    _ZenoraAutoDownloadTask task,
    _ZenoraAttachedDownload observer,
  ) {
    if (!observer.isMounted()) return;
    unawaited(observer.download().catchError((Object error) {
      debugPrint(
        '[Zenora auto-download] widget progress attachment failed '
        'key=${task.key}: $error',
      );
    }));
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
      final primaryDownload = task.download();
      final observers = List<_ZenoraAttachedDownload>.from(
        task.attachedDownloads,
      );
      task.attachedDownloads.clear();
      for (final observer in observers) {
        _attachToRunningTask(task, observer);
      }
      await primaryDownload;
      if (!task.cancelledByPolicy) _tasks.remove(task.key);
    } catch (error) {
      if (task.cancelledByPolicy) {
        task.failed = false;
        task.lastDecision = 'cancelled_by_policy';
      } else if (error is DioException &&
          error.type == DioExceptionType.cancel) {
        // A user pressed the cancel control. Do not retry this transfer in
        // the periodic retry sweep unless a fresh task is scheduled later.
        task.failed = false;
        task.lastDecision = 'cancelled_by_user';
        _manuallyCancelledKeys.add(task.key);
        _tasks.remove(task.key);
        debugPrint(
          '[Zenora auto-download] user cancelled key=${task.key}',
        );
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
          'type=${task.mediaType} network=$_networkType '
          'retryIn=${retryDelaySeconds}s error=$error',
        );
      }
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
        await _enqueueIfAllowed(task);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(refreshNetworkType());
  }
}
