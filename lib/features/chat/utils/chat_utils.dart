import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:math';
import 'package:faker/faker.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../../core/services/zenora_api_client.dart';
import 'sticker_media_utils.dart';

bool _isZenoraProtectedUrl(Uri uri) {
  final client = ZenoraApiClient.instance;
  final apiOrigin = Uri.parse(client.apiBaseUrl).origin;
  final webOrigin = Uri.parse(client.webBaseUrl).origin;
  return uri.hasScheme && uri.origin == apiOrigin && uri.origin == webOrigin;
}

Future<Uint8List?> _downloadMediaBytes(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) return null;

  if (_isZenoraProtectedUrl(uri)) {
    // Zenora media endpoints can require the PHP session cookie. Never send
    // that cookie to an arbitrary host; the client validates the exact origin.
    return ZenoraApiClient.instance.downloadProtectedBytes(url);
  }

  final response = await http.get(uri);
  if (response.statusCode != 200) {
    debugPrint('Failed to download file. Status code: ${response.statusCode}');
    return null;
  }
  return response.bodyBytes;
}

Future<String?> downloadAndSaveFile(
    String? url, String? originalFileName) async {
  if (url == null || url.isEmpty) return null;

  // Resolve API-relative media paths while retaining the legacy public URL
  // fallback for Telware demo assets.
  if (!url.startsWith('http')) {
    final resolvedUrl = ZenoraApiClient.instance.resolvePublicUrl(url);
    if (resolvedUrl.isEmpty) return null;
    url = resolvedUrl;
  }

  try {
    final fileBytes = await _downloadMediaBytes(url);
    if (fileBytes == null || fileBytes.isEmpty) return null;

    final Directory directory = await getTemporaryDirectory();
    final parsed = Uri.parse(url);
    final rawName = originalFileName?.trim().isNotEmpty == true
        ? originalFileName!.trim()
        : parsed.pathSegments.isNotEmpty
            ? parsed.pathSegments.last
            : 'zenora-media';
    final safeName = rawName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final filePath = '${directory.path}/$safeName';
    await File(filePath).writeAsBytes(fileBytes, flush: true);

    debugPrint('File saved at: $filePath');
    return filePath;
  } catch (e) {
    debugPrint('Error downloading file: $e');
    return null;
  }
}


// Video Notes use a durable application-support cache and a disk-streamed
// authenticated download. This avoids holding large recordings in RAM.
final Map<String, Future<String?>> _videoNoteDownloadsInFlight =
    <String, Future<String?>>{};

int _videoNoteCacheHash(String value) {
  var hash = 0x811c9dc5;
  for (final unit in value.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash;
}

Future<String?> cachedVideoNotePath({
  required String url,
  required String? originalFileName,
}) async {
  final normalizedUrl = url.trim();
  if (normalizedUrl.isEmpty || Uri.tryParse(normalizedUrl)?.hasScheme != true) {
    return null;
  }
  final supportDirectory = await getApplicationSupportDirectory();
  final cacheDirectory = Directory('${supportDirectory.path}/zenora-video-notes');
  final original = (originalFileName ?? '').trim();
  final rawExtension = original.contains('.')
      ? original.substring(original.lastIndexOf('.')).toLowerCase()
      : '';
  const supportedExtensions = <String>{
    '.mp4', '.webm', '.mov', '.mkv', '.ogv', '.3gp', '.m4v',
  };
  final extension = supportedExtensions.contains(rawExtension) ? rawExtension : '.mp4';
  final cacheKey = _videoNoteCacheHash('$normalizedUrl|$original').toRadixString(16);
  final cached = File('${cacheDirectory.path}/video_note_$cacheKey$extension');
  if (!await cached.exists() || await cached.length() <= 0) return null;
  return cached.path;
}

Future<String?> downloadAndCacheVideoNote({
  required String url,
  required String? originalFileName,
  required CancelToken cancelToken,
  required void Function(int received, int total) onReceiveProgress,
}) async {
  final normalizedUrl = url.trim();
  if (normalizedUrl.isEmpty) return null;
  final existingTask = _videoNoteDownloadsInFlight[normalizedUrl];
  if (existingTask != null) return existingTask;

  final task = _downloadAndCacheVideoNoteFile(
    normalizedUrl, originalFileName, cancelToken, onReceiveProgress,
  );
  _videoNoteDownloadsInFlight[normalizedUrl] = task;
  try {
    return await task;
  } finally {
    if (identical(_videoNoteDownloadsInFlight[normalizedUrl], task)) {
      _videoNoteDownloadsInFlight.remove(normalizedUrl);
    }
  }
}

Future<String?> _downloadAndCacheVideoNoteFile(
  String url,
  String? originalFileName,
  CancelToken cancelToken,
  void Function(int received, int total) onReceiveProgress,
) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) return null;

  final supportDirectory = await getApplicationSupportDirectory();
  final cacheDirectory = Directory('${supportDirectory.path}/zenora-video-notes');
  await cacheDirectory.create(recursive: true);

  final original = (originalFileName ?? '').trim();
  final rawExtension = original.contains('.')
      ? original.substring(original.lastIndexOf('.')).toLowerCase()
      : '';
  const supportedExtensions = <String>{
    '.mp4', '.webm', '.mov', '.mkv', '.ogv', '.3gp', '.m4v',
  };
  final extension =
      supportedExtensions.contains(rawExtension) ? rawExtension : '.mp4';
  final cacheKey = _videoNoteCacheHash('$url|$original').toRadixString(16);
  final destination = File(
    '${cacheDirectory.path}/video_note_$cacheKey$extension',
  );
  if (await destination.exists() && await destination.length() > 0) {
    return destination.path;
  }

  final temporary = File(
    '${destination.path}.${DateTime.now().microsecondsSinceEpoch}.part',
  );
  try {
    final response = await ZenoraApiClient.instance.downloadProtectedFile(
      url: url,
      savePath: temporary.path,
      cancelToken: cancelToken,
      onReceiveProgress: onReceiveProgress,
    );
    final contentType = (response.headers.value('content-type') ?? '')
        .split(';').first.trim().toLowerCase();
    if (contentType.isNotEmpty &&
        !contentType.startsWith('video/') &&
        contentType != 'application/octet-stream') {
      throw const ZenoraApiException(
        'The downloaded asset is not a video message.',
        415,
      );
    }
    if (!await temporary.exists() || await temporary.length() <= 0) {
      throw const ZenoraApiException('The video message download is empty.', 502);
    }
    if (await destination.exists()) await destination.delete();
    final saved = await temporary.rename(destination.path);
    return saved.path;
  } catch (_) {
    if (await temporary.exists()) {
      try { await temporary.delete(); } catch (_) {}
    }
    rethrow;
  }
}

// Sticker media is downloaded through one process-wide queue so chat bubbles,
// picker cells, pack tabs and poster requests share concurrency and in-flight work.
class StickerMediaTransferException implements Exception {
  const StickerMediaTransferException(
    this.message, {
    this.statusCode,
    this.retryable = false,
  });

  final String message;
  final int? statusCode;
  final bool retryable;

  @override
  String toString() => 'StickerMediaTransferException($statusCode): $message';
}

const int _maxStickerMediaBytes = 20 * 1024 * 1024;
const int _stickerCacheSoftLimitBytes = 256 * 1024 * 1024;

int _stableStickerHash32(String value, int seed) {
  var hash = seed;
  for (final unit in value.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash;
}

String _legacyStickerCacheFileNameFor(String url, String? originalFileName) {
  final cacheIdentity = '${url.trim()}|${originalFileName?.trim() ?? ''}';
  var hash = 0x811c9dc5;
  for (final unit in cacheIdentity.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return 'sticker_${hash.toRadixString(16)}';
}

/// Stable, 64-bit cache key. The lookup path below also recognizes the old
/// 31-bit filename so previously downloaded stickers remain available.
String stickerCacheFileNameFor(String url, String? originalFileName) {
  final cacheIdentity = '${url.trim()}|${originalFileName?.trim() ?? ''}';
  final first = _stableStickerHash32(cacheIdentity, 0x811c9dc5);
  final second = _stableStickerHash32(cacheIdentity, 0x9747b28c);
  return 'sticker_${first.toRadixString(16).padLeft(8, '0')}${second.toRadixString(16).padLeft(8, '0')}';
}

const List<String> _stickerCacheExtensions = <String>[
  'webm', 'tgs', 'png', 'webp', 'gif', 'jpg', 'json',
];

Future<String> _stickerCacheDirectoryPath() async =>
    '${(await getApplicationSupportDirectory()).path}/zenora-stickers';

Future<bool> _hasValidStickerSignature(File file, String expectedExtension) async {
  try {
    if (!await file.exists() || await file.length() <= 0) return false;
    final handle = await file.open(mode: FileMode.read);
    try {
      final header = await handle.read(4096);
      return detectStickerExtension(header) == expectedExtension;
    } finally {
      await handle.close();
    }
  } catch (_) {
    return false;
  }
}

Future<String?> _resolveStickerMediaUrl(String? rawUrl) async {
  if (rawUrl == null || rawUrl.trim().isEmpty) return null;
  final raw = rawUrl.trim();
  final parsed = Uri.tryParse(raw);
  if (parsed != null && parsed.hasScheme) return raw;
  try {
    final resolved = ZenoraApiClient.instance.resolvePublicUrl(raw);
    return resolved.isEmpty ? null : resolved;
  } catch (_) {
    return null;
  }
}

/// Finds a verified sticker file without making a network request. Legacy
/// cache names are checked after the stronger key to keep existing installs
/// fully usable after the cache-key upgrade.
Future<String?> findCachedStickerFile(
  String? url,
  String? originalFileName,
) async {
  final resolvedUrl = await _resolveStickerMediaUrl(url);
  if (resolvedUrl == null) return null;

  final directory = Directory(await _stickerCacheDirectoryPath());
  final bases = <String>[
    stickerCacheFileNameFor(resolvedUrl, originalFileName),
    _legacyStickerCacheFileNameFor(resolvedUrl, originalFileName),
  ];

  for (final base in bases.toSet()) {
    for (final extension in _stickerCacheExtensions) {
      final cached = File('${directory.path}/$base.$extension');
      if (!await cached.exists()) continue;
      if (await _hasValidStickerSignature(cached, extension)) {
        // lastModified is our disk LRU signal. Touching a cache hit ensures
        // active/recently-used stickers are not considered old cache entries.
        try {
          await cached.setLastModified(DateTime.now());
        } catch (_) {}
        return cached.path;
      }
      try {
        await cached.delete();
      } catch (_) {}
    }
  }
  return null;
}

/// Removes a corrupt cache entry after an image/video decoder rejects it.
Future<void> invalidateCachedStickerFile(
  String? url,
  String? originalFileName,
) async {
  final resolvedUrl = await _resolveStickerMediaUrl(url);
  if (resolvedUrl == null) return;
  final directory = Directory(await _stickerCacheDirectoryPath());
  final bases = <String>[
    stickerCacheFileNameFor(resolvedUrl, originalFileName),
    _legacyStickerCacheFileNameFor(resolvedUrl, originalFileName),
  ];
  for (final base in bases.toSet()) {
    for (final extension in _stickerCacheExtensions) {
      final file = File('${directory.path}/$base.$extension');
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }
}

bool _isRetryableStickerError(Object error) {
  if (error is StickerMediaTransferException) return error.retryable;
  return error is SocketException ||
      error is HttpException ||
      error is TimeoutException ||
      error is HandshakeException;
}

Future<void> _downloadStickerToFile(String url, File destination) async {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      !uri.hasScheme ||
      (uri.scheme != 'https' && uri.scheme != 'http')) {
    throw const StickerMediaTransferException(
      'Invalid sticker media URL.',
    );
  }

  // Authenticated media_download.php is streamed with the persisted Zenora
  // cookie by the API client. Public pack assets use a cookie-free HttpClient.
  var protectedEndpoint = false;
  try {
    final client = ZenoraApiClient.instance;
    final expectedPath = Uri.parse(client.apiBaseUrl)
        .resolve('media_download.php')
        .path;
    protectedEndpoint = uri.path == expectedPath &&
        _isZenoraProtectedUrl(uri);
  } catch (_) {
    protectedEndpoint = false;
  }

  if (protectedEndpoint) {
    final response = await ZenoraApiClient.instance.downloadProtectedFile(
      url: url,
      savePath: destination.path,
    );
    final contentType = (response.headers.value('content-type') ?? '')
        .split(';')
        .first
        .trim()
        .toLowerCase();
    if (contentType.isNotEmpty &&
        !contentType.startsWith('image/') &&
        !contentType.startsWith('video/') &&
        contentType != 'application/octet-stream' &&
        contentType != 'application/gzip' &&
        contentType != 'application/x-gzip' &&
        contentType != 'application/json') {
      throw StickerMediaTransferException(
        'Unexpected sticker media content type: $contentType',
        statusCode: response.statusCode,
      );
    }
  } else {
    final httpClient = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..maxConnectionsPerHost = 3;
    try {
      final request = await httpClient.getUrl(uri).timeout(
            const Duration(seconds: 20),
          );
      request.maxRedirects = 5;
      request.headers.set(
        HttpHeaders.acceptHeader,
        'image/*,video/webm,application/octet-stream,application/gzip,application/json',
      );
      final response = await request.close().timeout(
            const Duration(seconds: 45),
          );
      if (response.statusCode != HttpStatus.ok) {
        final status = response.statusCode;
        await response.drain<void>();
        throw StickerMediaTransferException(
          'Sticker download returned HTTP $status.',
          statusCode: status,
          retryable: status == 408 ||
              status == 425 ||
              status == 429 ||
              status >= 500,
        );
      }

      final contentType = (response.headers.contentType?.mimeType ?? '')
          .toLowerCase();
      if (contentType.isNotEmpty &&
          !contentType.startsWith('image/') &&
          !contentType.startsWith('video/') &&
          contentType != 'application/octet-stream' &&
          contentType != 'application/gzip' &&
          contentType != 'application/x-gzip' &&
          contentType != 'application/json') {
        await response.drain<void>();
        throw StickerMediaTransferException(
          'Unexpected sticker media content type: $contentType',
          statusCode: response.statusCode,
        );
      }

      if (response.contentLength > _maxStickerMediaBytes) {
        await response.drain<void>();
        throw const StickerMediaTransferException(
          'Sticker exceeds the 20 MiB client safety limit.',
          statusCode: 413,
        );
      }

      final sink = destination.openWrite();
      var received = 0;
      try {
        await for (final chunk in response.timeout(
          const Duration(seconds: 45),
        )) {
          received += chunk.length;
          if (received > _maxStickerMediaBytes) {
            throw const StickerMediaTransferException(
              'Sticker exceeds the 20 MiB client safety limit.',
              statusCode: 413,
            );
          }
          sink.add(chunk);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
    } finally {
      httpClient.close(force: true);
    }
  }

  if (!await destination.exists() || await destination.length() <= 0) {
    throw const StickerMediaTransferException(
      'Sticker download produced an empty file.',
      statusCode: 502,
      retryable: true,
    );
  }
  if (await destination.length() > _maxStickerMediaBytes) {
    throw const StickerMediaTransferException(
      'Sticker exceeds the 20 MiB client safety limit.',
      statusCode: 413,
    );
  }
}

Future<void> _pruneStickerMediaCache(
  Directory directory, {
  required String preservePath,
}) async {
  try {
    if (!await directory.exists()) return;
    final entries = <({File file, int bytes, DateTime modified})>[];
    var totalBytes = 0;
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File ||
          !entity.uri.pathSegments.last.startsWith('sticker_') ||
          entity.path == preservePath ||
          entity.path.endsWith('.part')) {
        continue;
      }
      try {
        final stat = await entity.stat();
        if (stat.type != FileSystemEntityType.file) continue;
        entries.add((
          file: entity,
          bytes: stat.size,
          modified: stat.modified,
        ));
        totalBytes += stat.size;
      } catch (_) {}
    }
    if (totalBytes <= _stickerCacheSoftLimitBytes) return;

    entries.sort((a, b) => a.modified.compareTo(b.modified));
    for (final entry in entries) {
      if (totalBytes <= _stickerCacheSoftLimitBytes) break;
      try {
        await entry.file.delete();
        totalBytes -= entry.bytes;
      } catch (_) {}
    }
  } catch (error) {
    debugPrint('Sticker cache cleanup skipped: $error');
  }
}

Future<String?> _downloadAndCacheSticker(
  String url,
  String? originalFileName,
) async {
  final existing = await findCachedStickerFile(url, originalFileName);
  if (existing != null) return existing;

  final directory = Directory(await _stickerCacheDirectoryPath());
  await directory.create(recursive: true);
  final cacheBaseName = stickerCacheFileNameFor(url, originalFileName);
  final temporary = File(
    '${directory.path}/$cacheBaseName.${DateTime.now().microsecondsSinceEpoch}.part',
  );

  try {
    await _downloadStickerToFile(url, temporary);
    final handle = await temporary.open(mode: FileMode.read);
    String? extension;
    try {
      extension = detectStickerExtension(await handle.read(4096));
    } finally {
      await handle.close();
    }
    if (extension == null) {
      throw const StickerMediaTransferException(
        'Downloaded sticker has an unsupported or invalid payload.',
      );
    }

    final destination = File('${directory.path}/$cacheBaseName.$extension');
    if (await _hasValidStickerSignature(destination, extension)) {
      await temporary.delete();
      return destination.path;
    }
    if (await destination.exists()) await destination.delete();
    final savedFile = await temporary.rename(destination.path);
    await savedFile.setLastModified(DateTime.now());
    unawaited(_pruneStickerMediaCache(
      directory,
      preservePath: savedFile.path,
    ));
    return savedFile.path;
  } catch (_) {
    try {
      if (await temporary.exists()) await temporary.delete();
    } catch (_) {}
    rethrow;
  }
}

class _StickerDownloadJob {
  _StickerDownloadJob({
    required this.key,
    required this.url,
    required this.identity,
    required this.priority,
    required this.sequence,
  });

  final String key;
  final String url;
  final String identity;
  final int sequence;
  final Completer<String?> completer = Completer<String?>();
  double priority;
  bool started = false;
}

/// One bounded queue for every sticker consumer. Identical URL/identity pairs
/// share one future, while not-yet-started requests can be reprioritized by
/// their current viewport position.
class _StickerDownloadScheduler {
  static const int _maxConcurrentDownloads = 3;
  static const List<Duration> _retryDelays = <Duration>[
    Duration(milliseconds: 350),
    Duration(milliseconds: 900),
  ];

  static final Map<String, _StickerDownloadJob> _jobs =
      <String, _StickerDownloadJob>{};
  static final List<_StickerDownloadJob> _pending =
      <_StickerDownloadJob>[];
  static int _active = 0;
  static int _sequence = 0;

  static String _key(String url, String identity) =>
      '$url|${identity.trim()}';

  static Future<String?> schedule({
    required String url,
    required String identity,
    required double priority,
  }) {
    final key = _key(url, identity);
    final existing = _jobs[key];
    if (existing != null) {
      if (!existing.started && priority < existing.priority) {
        existing.priority = priority;
        _pump();
      }
      return existing.completer.future;
    }

    final normalizedPriority = priority.isNaN ? double.infinity : priority;
    final job = _StickerDownloadJob(
      key: key,
      url: url,
      identity: identity,
      priority: normalizedPriority,
      sequence: _sequence++,
    );
    _jobs[key] = job;
    _pending.add(job);
    _pump();
    return job.completer.future;
  }

  static void updatePriority({
    required String url,
    required String identity,
    required double priority,
  }) {
    final job = _jobs[_key(url, identity)];
    if (job == null || job.started || priority.isNaN) return;
    job.priority = priority;
    _pump();
  }

  static void _pump() {
    while (_active < _maxConcurrentDownloads && _pending.isNotEmpty) {
      _pending.sort((a, b) {
        final byPriority = a.priority.compareTo(b.priority);
        return byPriority != 0
            ? byPriority
            : a.sequence.compareTo(b.sequence);
      });
      final job = _pending.removeAt(0);
      if (!identical(_jobs[job.key], job)) continue;
      job.started = true;
      _active++;
      unawaited(_run(job));
    }
  }

  static Future<void> _run(_StickerDownloadJob job) async {
    String? path;
    try {
      for (var attempt = 0; attempt <= _retryDelays.length; attempt++) {
        try {
          path = await _downloadAndCacheSticker(job.url, job.identity);
          if (path != null && await File(path).exists()) break;
          path = null;
        } catch (error) {
          debugPrint(
            'Sticker download attempt ${attempt + 1} failed: $error',
          );
          if (!_isRetryableStickerError(error) ||
              attempt >= _retryDelays.length) {
            break;
          }
        }
        if (attempt < _retryDelays.length) {
          await Future<void>.delayed(_retryDelays[attempt]);
        }
      }
    } finally {
      if (identical(_jobs[job.key], job)) _jobs.remove(job.key);
      if (!job.completer.isCompleted) job.completer.complete(path);
      _active = (_active - 1).clamp(0, _maxConcurrentDownloads).toInt();
      _pump();
    }
  }
}

void updateStickerDownloadPriority(
  String? url,
  String? identity,
  double priority,
) {
  unawaited(() async {
    final resolved = await _resolveStickerMediaUrl(url);
    if (resolved == null) return;
    _StickerDownloadScheduler.updatePriority(
      url: resolved,
      identity: identity ?? '',
      priority: priority,
    );
  }());
}

/// Downloads a sticker once, streams it to a temporary file, validates its
/// signature and atomically moves it into the durable application-support cache.
Future<String?> downloadAndSaveStickerFile(
  String? url,
  String? originalFileName, {
  double priority = 100,
}) async {
  final resolvedUrl = await _resolveStickerMediaUrl(url);
  if (resolvedUrl == null) return null;

  try {
    final cached = await findCachedStickerFile(
      resolvedUrl,
      originalFileName,
    );
    if (cached != null) return cached;
    return await _StickerDownloadScheduler.schedule(
      url: resolvedUrl,
      identity: originalFileName ?? '',
      priority: priority,
    );
  } catch (error) {
    debugPrint('Sticker download/cache failed: $error');
    return null;
  }
}

Future<void> downloadFile(String url, String fileName) async {
  final status = await Permission.storage.request();
  if (!status.isGranted) {
    debugPrint('Permission denied');
    return;
  }

  try {
    final Directory? directory = await getExternalStorageDirectory();
    if (directory == null) {
      debugPrint('Download directory is unavailable.');
      return;
    }
    final filePath = '${directory.path}/$fileName';
    final uri = Uri.tryParse(url);
    if (uri != null && uri.hasScheme && _isZenoraProtectedUrl(uri)) {
      final bytes = await ZenoraApiClient.instance.downloadProtectedBytes(url);
      if (bytes == null || bytes.isEmpty) {
        debugPrint('Authenticated Zenora media download failed.');
        return;
      }
      await File(filePath).writeAsBytes(bytes, flush: true);
    } else {
      final dio = Dio();
      await dio.download(
        url,
        filePath,
        onReceiveProgress: (received, total) {
          if (total > 0) {
            debugPrint('${(received / total * 100).toStringAsFixed(0)}%');
          }
        },
      );
    }
    debugPrint('File downloaded to: $filePath');
  } catch (e) {
    debugPrint('Download error: $e');
  }
}

bool doesFileExistSync(String filePath) {
  final file = File(filePath);
  return file.existsSync();
}

/////////////////////////////////////
// update file path
//TODO MUST BE UPDATED WHEN ADDING OTHER CHAT TYPES

List<ChatModel> updateMessagesFilePath(List<ChatModel> chats,
    {String? filePath}) {
  // Iterate through each chat and update messages if the file path is invalid
  return chats.map((chat) {
    List<MessageModel> updatedMessages = chat.messages.map((message) {
      return updateMessageIfFileMissing(message, filePath);
    }).toList();

    return chat.copyWith(messages: updatedMessages);
  }).toList();
}

MessageModel updateMessageIfFileMissing(
    MessageModel message, String? filePath) {
  final content = message.content;

  // Check if the file exists
  bool fileExists(String? path) => path != null && doesFileExistSync(path);

  switch (message.messageContentType) {
    case MessageContentType.image:
      return updateContent<ImageContent>(
          message, content as ImageContent, fileExists, filePath);

    case MessageContentType.video:
      return updateContent<VideoContent>(
          message, content as VideoContent, fileExists, filePath);

    case MessageContentType.audio:
      return updateContent<AudioContent>(
          message, content as AudioContent, fileExists, filePath);

    case MessageContentType.file:
      return updateContent<DocumentContent>(
          message, content as DocumentContent, fileExists, filePath);

    case MessageContentType.sticker:
      return updateContent<StickerContent>(
          message, content as StickerContent, fileExists, filePath);

    case MessageContentType.GIF:
      return updateContent<GIFContent>(
          message, content as GIFContent, fileExists, filePath);

    case MessageContentType.emoji:
      return updateContent<EmojiContent>(
          message, content as EmojiContent, fileExists, filePath);

    default:
      return message;
  }
}

// Generic function to handle content updates based on file existence
MessageModel updateContent<T>(MessageModel message, T content,
    bool Function(String?) fileExists, String? newFilePath) {
  final filePath = (content as dynamic).filePath;
  if (!fileExists(filePath)) {
    return message.copyWith(content: content.copyWith(filePath: newFilePath));
  }
  return message;
}

/////////////////////////////////////

// TODO: ADD OTHER CHAT TYPES
MessageContent createMessageContent({
  required MessageContentType contentType,
  String? filePath,
  String? fileName,
  String? mediaUrl,
  int? duration,
  String text = '',
  bool isMusic = false,
}) {
  switch (contentType) {
    case MessageContentType.text || MessageContentType.link:
      return TextContent(text);
    case MessageContentType.image:
      return ImageContent(
        filePath: filePath,
        fileName: fileName,
        mediaUrl: mediaUrl,
        caption: text,
      );
    case MessageContentType.video:
      return VideoContent(
        filePath: filePath,
        fileName: fileName,
        mediaUrl: mediaUrl,
        duration: duration,
      );
    case MessageContentType.audio:
      return AudioContent(
        filePath: filePath,
        fileName: fileName,
        mediaUrl: mediaUrl,
        duration: duration,
        isMusic: isMusic,
      );
    case MessageContentType.file:
      return DocumentContent(
        mediaUrl: mediaUrl,
        filePath: filePath,
        fileName: fileName ??
            (filePath != null ? filePath.split('/').last : "Untitled"),
      );
    case MessageContentType.sticker:
      return StickerContent(
        filePath: filePath,
        fileName: fileName,
        mediaUrl: mediaUrl,
      );
    case MessageContentType.GIF:
      return GIFContent(
        filePath: filePath,
        fileName: fileName,
        mediaUrl: mediaUrl,
      );
    case MessageContentType.emoji:
      return EmojiContent(
        filePath: filePath,
        fileName: fileName,
        mediaUrl: mediaUrl,
      );
    default:
      return TextContent('This is a text message for unknown content type');
  }
}

String getUniqueMessageId() {
  return faker.guid.guid();
}

String getRandomLottieAnimation() {
  // List of Lottie animation paths
  List<String> lottieAnimations = [
    'assets/tgs/curious_pigeon.tgs',
    'assets/tgs/fruity_king.tgs',
    'assets/tgs/graceful_elmo.tgs',
    'assets/tgs/hello_anteater.tgs',
    'assets/tgs/hello_astronaut.tgs',
    'assets/tgs/hello_badger.tgs',
    'assets/tgs/hello_bee.tgs',
    'assets/tgs/hello_cat.tgs',
    'assets/tgs/hello_clouds.tgs',
    'assets/tgs/hello_duck.tgs',
    'assets/tgs/hello_elmo.tgs',
    'assets/tgs/hello_fish.tgs',
    'assets/tgs/hello_flower.tgs',
    'assets/tgs/hello_food.tgs',
    'assets/tgs/hello_fridge.tgs',
    'assets/tgs/hello_ghoul.tgs',
    'assets/tgs/hello_king.tgs',
    'assets/tgs/hello_lama.tgs',
    'assets/tgs/hello_monkey.tgs',
    'assets/tgs/hello_pigeon.tgs',
    'assets/tgs/hello_possum.tgs',
    'assets/tgs/hello_rat.tgs',
    'assets/tgs/hello_seal.tgs',
    'assets/tgs/hello_shawn_sheep.tgs',
    'assets/tgs/hello_snail_rabbit.tgs',
    'assets/tgs/hello_virus.tgs',
    'assets/tgs/hello_water_animal.tgs',
    'assets/tgs/hello_whales.tgs',
    'assets/tgs/muscles_wizard.tgs',
    'assets/tgs/plague_doctor.tgs',
    'assets/tgs/screaming_elmo.tgs',
    'assets/tgs/shy_elmo.tgs',
    'assets/tgs/sick_wizard.tgs',
    'assets/tgs/snowman.tgs',
    'assets/tgs/spinny_jelly.tgs',
    'assets/tgs/sus_moon.tgs',
    'assets/tgs/toiletpaper.tgs',
  ];

  // Generate a random index
  Random random = Random();
  int randomIndex =
      random.nextInt(lottieAnimations.length); // Gets a random index

  // Return the randomly chosen Lottie animation path
  return lottieAnimations[randomIndex];
}
