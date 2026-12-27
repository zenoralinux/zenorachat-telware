import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';
import 'package:telware_cross_platform/core/services/zenora_auto_download_coordinator.dart';

const List<String> zenoraUsageCategories = <String>[
  'messages', 'photos', 'videos', 'voice', 'music', 'files', 'gifs', 'stickers', 'other',
];

const Map<String, String> zenoraUsageCategoryLabels = <String, String>{
  'messages': 'Messages',
  'photos': 'Photos',
  'videos': 'Videos',
  'voice': 'Voice Messages',
  'music': 'Music',
  'files': 'Files',
  'gifs': 'GIFs',
  'stickers': 'Stickers',
  'other': 'Other',
};

class ZenoraDataUsageSnapshot {
  const ZenoraDataUsageSnapshot({required this.sentByNetwork, required this.receivedByNetwork});

  final Map<String, Map<String, int>> sentByNetwork;
  final Map<String, Map<String, int>> receivedByNetwork;

  Map<String, int> sentFor(String network) => _forNetwork(sentByNetwork, network);
  Map<String, int> receivedFor(String network) => _forNetwork(receivedByNetwork, network);
  int get totalSent => _sumNetworks(sentByNetwork);
  int get totalReceived => _sumNetworks(receivedByNetwork);
  int get totalBytes => totalSent + totalReceived;

  static Map<String, int> _forNetwork(Map<String, Map<String, int>> source, String network) {
    final result = <String, int>{for (final key in zenoraUsageCategories) key: 0};
    final networks = network == 'all' ? const <String>['mobile', 'wifi', 'roaming'] : <String>[network];
    for (final name in networks) {
      for (final entry in source[name]?.entries ?? const <MapEntry<String, int>>[]) {
        if (result.containsKey(entry.key)) result[entry.key] = result[entry.key]! + entry.value;
      }
    }
    return result;
  }

  static int _sumNetworks(Map<String, Map<String, int>> source) {
    var total = 0;
    for (final values in source.values) {
      for (final value in values.values) {
        total += value;
      }
    }
    return total;
  }

  factory ZenoraDataUsageSnapshot.fromMap(Map<dynamic, dynamic>? raw) {
    Map<String, Map<String, int>> parse(String direction) {
      final result = <String, Map<String, int>>{};
      final rawDirection = raw?[direction];
      if (rawDirection is! Map) return result;
      for (final network in <String>['mobile', 'wifi', 'roaming']) {
        final rawValues = rawDirection[network];
        final values = <String, int>{for (final key in zenoraUsageCategories) key: 0};
        if (rawValues is Map) {
          for (final key in zenoraUsageCategories) {
            final value = rawValues[key];
            values[key] = value is num ? value.toInt().clamp(0, 1 << 62).toInt() : int.tryParse(value?.toString() ?? '') ?? 0;
          }
        }
        result[network] = values;
      }
      return result;
    }
    return ZenoraDataUsageSnapshot(sentByNetwork: parse('sent'), receivedByNetwork: parse('received'));
  }
}

class ZenoraStorageUsageSnapshot {
  const ZenoraStorageUsageSnapshot({required this.bytesByCategory, required this.fileCount});
  final Map<String, int> bytesByCategory;
  final int fileCount;
  int get totalBytes => bytesByCategory.values.fold<int>(0, (total, value) => total + value);
}

class ZenoraStorageCachePolicy {
  const ZenoraStorageCachePolicy({this.keepDays = 0, this.maxCacheBytes = 0});
  final int keepDays;
  final int maxCacheBytes;
}

class _ZenoraCacheFile {
  const _ZenoraCacheFile({required this.file, required this.category, required this.bytes, required this.modified, required this.deletable});
  final File file;
  final String category;
  final int bytes;
  final DateTime modified;
  final bool deletable;
}

/// Local accounting and safe management of Zenora-owned media caches.
/// Only explicitly managed cache directories are scanned or deleted.
class ZenoraDataUsageService {
  ZenoraDataUsageService._();
  static final ZenoraDataUsageService instance = ZenoraDataUsageService._();

  static const String _boxName = 'zenora-data-storage-usage';
  static const String _statsKey = 'network-stats-v1';
  static const String _policyKey = 'cache-policy-v1';

  Future<Box<Map>>? _boxFuture;
  Future<void> _writeTail = Future<void>.value();

  Future<Box<Map>> _box() {
    if (Hive.isBoxOpen(_boxName)) return Future<Box<Map>>.value(Hive.box<Map>(_boxName));
    return _boxFuture ??= Hive.openBox<Map>(_boxName).whenComplete(() { _boxFuture = null; });
  }

  Future<String> _activeNetwork() async {
    final coordinator = ZenoraAutoDownloadCoordinator.instance;
    // Usage metrics run from the global HTTP interceptor, including during
    // login and in tests before Hive is bootstrapped. Do not initialize the
    // auto-download engine here: that engine owns settings persistence and
    // must be initialized only by the app lifecycle.
    try {
      if (coordinator.currentNetworkType == 'offline') {
        await coordinator.refreshNetworkType(notify: false);
      }
    } catch (error) {
      debugPrint('[Zenora usage] network lookup failed: ' + error.toString());
    }
    final network = coordinator.currentNetworkType;
    return const <String>{'mobile', 'wifi', 'roaming'}.contains(network) ? network : 'offline';
  }

  Future<void> recordBytes({
    required String direction,
    required String category,
    required int bytes,
    String? network,
  }) async {
    if (bytes <= 0 || (direction != 'sent' && direction != 'received')) return;
    final safeCategory = zenoraUsageCategories.contains(category) ? category : 'other';
    final previous = _writeTail;
    final release = Completer<void>();
    _writeTail = release.future;
    try {
      await previous;
      final selectedNetwork = network == null || network.isEmpty ? await _activeNetwork() : network;
      if (!const <String>{'mobile', 'wifi', 'roaming'}.contains(selectedNetwork)) return;

      final box = await _box();
      final raw = box.get(_statsKey);
      final stats = raw == null ? <String, dynamic>{} : Map<String, dynamic>.from(raw);
      final directionMap = stats[direction] is Map
          ? Map<String, dynamic>.from(stats[direction] as Map)
          : <String, dynamic>{};
      final networkMap = directionMap[selectedNetwork] is Map
          ? Map<String, dynamic>.from(directionMap[selectedNetwork] as Map)
          : <String, dynamic>{};
      final current = networkMap[safeCategory] is num
          ? (networkMap[safeCategory] as num).toInt()
          : int.tryParse(networkMap[safeCategory]?.toString() ?? '') ?? 0;
      networkMap[safeCategory] = current + bytes;
      directionMap[selectedNetwork] = networkMap;
      stats[direction] = directionMap;
      await box.put(_statsKey, stats);
    } catch (error) {
      debugPrint('[Zenora usage] failed to persist network bytes: ' + error.toString());
    } finally {
      if (!release.isCompleted) release.complete();
    }
  }

  Future<void> recordPayload({required String direction, required String category, required Object? payload}) async {
    try {
      final encoded = jsonEncode(payload);
      await recordBytes(direction: direction, category: category, bytes: utf8.encode(encoded).length);
    } catch (_) {
      // A diagnostic counter must never interrupt a socket message.
    }
  }

  Future<ZenoraDataUsageSnapshot> loadDataUsage() async {
    final raw = (await _box()).get(_statsKey);
    return ZenoraDataUsageSnapshot.fromMap(raw);
  }

  Future<void> resetDataUsage() async {
    await (await _box()).delete(_statsKey);
  }

  Future<ZenoraStorageCachePolicy> loadCachePolicy() async {
    final raw = (await _box()).get(_policyKey);
    if (raw == null) return const ZenoraStorageCachePolicy();
    final map = Map<String, dynamic>.from(raw);
    final days = map['keepDays'] is num ? (map['keepDays'] as num).toInt() : 0;
    final maxBytes = map['maxCacheBytes'] is num ? (map['maxCacheBytes'] as num).toInt() : 0;
    return ZenoraStorageCachePolicy(keepDays: days.clamp(0, 3650).toInt(), maxCacheBytes: maxBytes < 0 ? 0 : maxBytes);
  }

  Future<void> saveCachePolicy({required int keepDays, required int maxCacheBytes}) async {
    await (await _box()).put(_policyKey, <String, dynamic>{
      'keepDays': keepDays.clamp(0, 3650).toInt(),
      'maxCacheBytes': maxCacheBytes < 0 ? 0 : maxCacheBytes,
    });
    await pruneCache();
  }

  Future<List<Directory>> _managedCacheRoots() async {
    final documents = await getApplicationDocumentsDirectory();
    final support = await getApplicationSupportDirectory();
    return <Directory>[
      Directory(documents.path + '/zenora-voice-cache'),
      Directory(support.path + '/zenora-media-previews'),
      Directory(support.path + '/zenora_media_derivatives_v3'),
      Directory(support.path + '/zenora-video-notes'),
      Directory(support.path + '/zenora-stickers'),
    ];
  }

  static String categoryForCachePath(String path) {
    final normalized = path.replaceAll('\\', '/').toLowerCase();
    final name = normalized.split('/').last;
    if (normalized.contains('/stickers/') || name.startsWith('sticker')) return 'stickers';
    if (name.startsWith('voice-') || name.startsWith('voice_')) return 'voice';
    if (name.startsWith('music-') || name.startsWith('music_')) return 'music';
    if (name.startsWith('video-note') || name.startsWith('video_note')) return 'videos';
    if (name.startsWith('video_') || name.startsWith('video-')) return 'videos';
    if (name.startsWith('photo_') || name.startsWith('photo-') || name.startsWith('image_')) return 'photos';
    if (name.startsWith('gif-') || name.startsWith('gif_')) return 'gifs';
    if (name.startsWith('document_') || name.startsWith('file_')) return 'files';

    final extension = name.contains('.') ? name.substring(name.lastIndexOf('.') + 1) : '';
    if (const <String>{'jpg', 'jpeg', 'png', 'webp', 'avif', 'heic', 'heif', 'bmp'}.contains(extension)) return 'photos';
    if (const <String>{'mp4', 'mov', 'm4v', 'mkv', 'webm', '3gp'}.contains(extension)) return 'videos';
    if (const <String>{'m4a', 'aac', 'amr', 'ogg', 'opus', 'wav'}.contains(extension)) return 'voice';
    if (const <String>{'mp3', 'flac', 'alac', 'wma'}.contains(extension)) return 'music';
    if (extension == 'gif') return 'gifs';
    if (const <String>{'pdf', 'doc', 'docx', 'xls', 'xlsx', 'zip', 'txt', 'ppt', 'pptx'}.contains(extension)) return 'files';
    return 'other';
  }

  Future<List<_ZenoraCacheFile>> _cacheFiles() async {
    final result = <_ZenoraCacheFile>[];
    for (final root in await _managedCacheRoots()) {
      if (!await root.exists()) continue;
      try {
        await for (final entity in root.list(recursive: true, followLinks: false)) {
          if (entity is! File || entity.path.endsWith('.part')) continue;
          try {
            final stat = await entity.stat();
            if (stat.type != FileSystemEntityType.file || stat.size <= 0) continue;
            result.add(_ZenoraCacheFile(
              file: entity,
              category: entity.path.replaceAll('\\\\', '/').contains('/zenora_media_derivatives_v3/')
                  ? 'other'
                  : categoryForCachePath(entity.path),
              bytes: stat.size,
              modified: stat.modified,
              // Processor derivatives may be streamed by an active upload.
              // Count them, but never let cache eviction delete an in-use source.
              deletable: !entity.path.replaceAll('\\\\', '/').contains('/zenora_media_derivatives_v3/'),
            ));
          } catch (_) {}
        }
      } catch (error) {
        debugPrint('[Zenora storage] cache scan skipped ' + root.path + ': ' + error.toString());
      }
    }
    return result;
  }

  Future<ZenoraStorageUsageSnapshot> loadStorageUsage() async {
    final files = await _cacheFiles();
    final totals = <String, int>{
      for (final category in zenoraUsageCategories.where((value) => value != 'messages')) category: 0,
    };
    for (final item in files) {
      totals[item.category] = (totals[item.category] ?? 0) + item.bytes;
    }
    return ZenoraStorageUsageSnapshot(bytesByCategory: totals, fileCount: files.length);
  }

  Future<int> clearCache(Set<String> categories) async {
    final selected = categories.where((category) => zenoraUsageCategories.contains(category) && category != 'messages').toSet();
    if (selected.isEmpty) return 0;
    var deletedBytes = 0;
    for (final item in await _cacheFiles()) {
      if (!item.deletable || !selected.contains(item.category)) continue;
      try {
        await item.file.delete();
        deletedBytes += item.bytes;
      } catch (error) {
        debugPrint('[Zenora storage] unable to clear ' + item.file.path + ': ' + error.toString());
      }
    }
    return deletedBytes;
  }

  Future<void> pruneCache() async {
    final policy = await loadCachePolicy();
    if (policy.keepDays <= 0 && policy.maxCacheBytes <= 0) return;
    final files = (await _cacheFiles()).where((item) => item.deletable).toList();
    if (files.isEmpty) return;
    final expiry = policy.keepDays > 0 ? DateTime.now().subtract(Duration(days: policy.keepDays)) : null;
    var remaining = 0;
    for (final item in files) {
      final expired = expiry != null && item.modified.isBefore(expiry);
      if (expired) {
        try {
          await item.file.delete();
        } catch (_) {
          remaining += item.bytes;
        }
      } else {
        remaining += item.bytes;
      }
    }
    if (policy.maxCacheBytes <= 0 || remaining <= policy.maxCacheBytes) return;
    final candidates = files.where((item) => expiry == null || !item.modified.isBefore(expiry)).toList()
      ..sort((a, b) => a.modified.compareTo(b.modified));
    for (final item in candidates) {
      if (remaining <= policy.maxCacheBytes) break;
      try {
        if (await item.file.exists()) {
          await item.file.delete();
          remaining -= item.bytes;
        }
      } catch (_) {}
    }
  }

  static int estimateBodyBytes(dynamic data) {
    try {
      if (data == null) return 0;
      if (data is Uint8List) return data.length;
      if (data is List<int>) return data.length;
      if (data is String) return utf8.encode(data).length;
      if (data is FormData) return data.length;
      return utf8.encode(jsonEncode(data)).length;
    } catch (_) {
      return 0;
    }
  }

  static String _formField(FormData? form, String name) {
    if (form == null) return '';
    for (final entry in form.fields) {
      if (entry.key.toLowerCase() == name) return entry.value.toLowerCase();
    }
    return '';
  }

  static String categoryForMediaKind(String mediaKind) {
    switch (mediaKind.trim().toLowerCase()) {
      case 'photo':
      case 'image':
        return 'photos';
      case 'video':
      case 'video_note':
      case 'video-note':
        return 'videos';
      case 'voice':
        return 'voice';
      case 'music':
        return 'music';
      case 'gif':
        return 'gifs';
      case 'sticker':
        return 'stickers';
      case 'document':
      case 'file':
        return 'files';
      default:
        return '';
    }
  }

  static String _registeredUploadCategory(String token) {
    final normalizedToken = token.trim().toLowerCase();
    if (normalizedToken.isEmpty || !Hive.isBoxOpen('zenora-session')) return '';
    try {
      final raw = Hive.box<String>('zenora-session').get('active_upload_sessions');
      if (raw == null || raw.isEmpty) return '';
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return '';
      final record = decoded[normalizedToken];
      if (record is! Map) return '';
      return categoryForMediaKind((record['media_kind'] ?? '').toString());
    } catch (error) {
      debugPrint('[Zenora usage] upload category lookup failed: ' + error.toString());
      return '';
    }
  }

  static String categoryForRequest(String path, dynamic data) {
    final normalized = path.toLowerCase();
    final form = data is FormData ? data : null;
    final mime = _formField(form, 'file_type');
    final filename = _formField(form, 'file_name');
    if (normalized.contains('upload') || normalized.contains('album_upload')) {
      if (mime.startsWith('image/')) return mime == 'image/gif' ? 'gifs' : 'photos';
      if (mime.startsWith('video/')) return 'videos';
      if (mime.startsWith('audio/')) return filename.contains('music') ? 'music' : 'voice';
      final explicitKind = categoryForMediaKind(_formField(form, 'media_kind'));
      if (explicitKind.isNotEmpty) return explicitKind;
      final token = _formField(form, 'token');
      final registeredKind = _registeredUploadCategory(token);
      if (registeredKind.isNotEmpty) return registeredKind;
      return categoryForCachePath(filename);
    }
    if (normalized.contains('sticker')) return 'stickers';
    if (normalized.contains('gif')) return 'gifs';
    if (normalized.contains('profile_photo') || normalized.contains('avatar') || normalized.contains('thumbnail')) return 'photos';
    if (normalized.contains('messages') || normalized.contains('message_') ||
        normalized.contains('rooms') || normalized.contains('room_') ||
        normalized.contains('typing') || normalized.contains('search')) return 'messages';
    return 'other';
  }

  static String categoryForMedia({required String cacheKey, required String fileName}) {
    final key = cacheKey.toLowerCase();
    if (key.startsWith('voice-')) return 'voice';
    if (key.startsWith('music-')) return 'music';
    if (key.startsWith('gif-')) return 'gifs';
    if (key.startsWith('photo_')) return 'photos';
    if (key.startsWith('video-note:') || key.startsWith('video_')) return 'videos';
    if (key.startsWith('document_')) return 'files';
    return categoryForCachePath(fileName);
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = <String>['B', 'KB', 'MB', 'GB', 'TB'];
    var value = bytes.toDouble();
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    final decimals = value >= 100 || unit == 0 ? 0 : 1;
    return value.toStringAsFixed(decimals) + ' ' + units[unit];
  }
}

class ZenoraUsageDioInterceptor extends Interceptor {
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final path = options.uri.path.toLowerCase();
    final isMediaDownload = path.endsWith('/media_download.php');
    options.extra['zenora_usage_skip_response'] = isMediaDownload;
    options.extra['zenora_usage_category'] = ZenoraDataUsageService.categoryForRequest(path, options.data);
    if (!isMediaDownload) {
      final bodyBytes = ZenoraDataUsageService.estimateBodyBytes(options.data);
      final overhead = utf8.encode(options.uri.toString()).length +
          options.headers.entries.fold<int>(0, (total, entry) =>
              total + utf8.encode(entry.key + ': ' + entry.value.toString() + '\r\n').length);
      unawaited(ZenoraDataUsageService.instance.recordBytes(
        direction: 'sent',
        category: options.extra['zenora_usage_category'] as String,
        bytes: bodyBytes + overhead,
      ));
    }
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    if (response.requestOptions.extra['zenora_usage_skip_response'] != true) {
      final contentLength = int.tryParse(response.headers.value('content-length') ?? '') ?? 0;
      final bodyBytes = ZenoraDataUsageService.estimateBodyBytes(response.data);
      final headerBytes = response.headers.map.entries.fold<int>(0, (total, entry) =>
          total + utf8.encode(entry.key + ': ' + entry.value.join(', ') + '\r\n').length);
      unawaited(ZenoraDataUsageService.instance.recordBytes(
        direction: 'received',
        category: response.requestOptions.extra['zenora_usage_category'] as String? ?? 'other',
        bytes: contentLength > 0 ? contentLength + headerBytes : bodyBytes + headerBytes,
      ));
    }
    handler.next(response);
  }
}
