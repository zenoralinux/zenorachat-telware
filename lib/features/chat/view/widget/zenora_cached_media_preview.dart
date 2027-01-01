import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_data_usage_service.dart';

/// Durable disk cache for static media previews (photo thumbnails and video/GIF posters).
///
/// Full media files keep using ZenoraApiClient's existing media cache. This cache is
/// separate so a preview remains available even when the user has not downloaded
/// the original photo or video.
class ZenoraMediaPreviewCache {
  ZenoraMediaPreviewCache._();

  static final Map<String, Future<File?>> _inFlight = <String, Future<File?>>{};
  static const int _maxCacheBytes = 512 * 1024 * 1024;
  static const int _maxConcurrentDownloads = 4;
  static int _activeDownloads = 0;
  static final Queue<Completer<void>> _downloadWaiters = Queue<Completer<void>>();
  static DateTime? _lastPruneAt;
  static Future<void>? _pruneInFlight;

  static Future<void> _acquireDownloadSlot() async {
    if (_activeDownloads < _maxConcurrentDownloads) {
      _activeDownloads++;
      return;
    }
    final waiter = Completer<void>();
    _downloadWaiters.addLast(waiter);
    await waiter.future;
  }

  static void _releaseDownloadSlot() {
    while (_downloadWaiters.isNotEmpty) {
      final next = _downloadWaiters.removeFirst();
      if (next.isCompleted) continue;
      next.complete();
      return;
    }
    _activeDownloads = (_activeDownloads - 1).clamp(0, _maxConcurrentDownloads).toInt();
  }

  /// A stable, process-independent cache filename. URL participates in the key so
  /// refreshed derivatives cannot accidentally reuse pixels from an older URL.
  static String cacheFileNameFor({
    required String url,
    required String cacheKey,
  }) {
    final digest = _stableHash('${cacheKey.trim()}|${url.trim()}');
    final uri = Uri.tryParse(url.trim());
    final rawExtension = uri?.pathSegments.isNotEmpty == true
        ? uri!.pathSegments.last.split('.').last.toLowerCase()
        : '';
    const supported = <String>{
      'jpg', 'jpeg', 'png', 'webp', 'gif', 'avif', 'bmp', 'heic', 'heif',
    };
    final extension = supported.contains(rawExtension) ? rawExtension : 'img';
    final identity = cacheKey.toLowerCase();
    final prefix = identity.contains('sticker')
        ? 'sticker'
        : identity.contains('video')
            ? 'video'
            : identity.contains('gif')
                ? 'gif'
                : identity.contains('photo') || identity.contains('album')
                    ? 'photo'
                    : 'preview';
    return '$prefix-$digest.$extension';
  }

  static String _stableHash(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  static Future<File?> resolve({
    required String url,
    required String cacheKey,
  }) async {
    final normalizedUrl = url.trim();
    final uri = Uri.tryParse(normalizedUrl);
    if (normalizedUrl.isEmpty ||
        uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'https' && uri.scheme != 'http')) {
      return null;
    }

    try {
      final support = await getApplicationSupportDirectory();
      final directory = Directory('${support.path}/zenora-media-previews');
      await directory.create(recursive: true);
      final destination = File(
        '${directory.path}/${cacheFileNameFor(url: normalizedUrl, cacheKey: cacheKey)}',
      );
      if (await destination.exists() && await destination.length() > 0) {
        try {
          await destination.setLastModified(DateTime.now());
        } catch (_) {}
        return destination;
      }

      final pending = _inFlight.putIfAbsent(destination.path, () async {
        await _acquireDownloadSlot();
        try {
          try {
          final client = ZenoraApiClient.instance;
          final apiOrigin = Uri.parse(client.apiBaseUrl).origin;
          final webOrigin = Uri.parse(client.webBaseUrl).origin;
          List<int>? bytes;

          if (uri.origin == apiOrigin && uri.origin == webOrigin) {
            // Same-origin Zenora previews use the persisted PHP session cookie.
            bytes = await client.downloadProtectedBytes(normalizedUrl);
          } else {
            // Public third-party GIF posters are fetched without Zenora cookies.
            final response = await http.get(uri).timeout(
              const Duration(seconds: 25),
            );
            if (response.statusCode >= 200 && response.statusCode < 300) {
              bytes = response.bodyBytes;
              unawaited(ZenoraDataUsageService.instance.recordBytes(
                direction: 'received',
                category: ZenoraDataUsageService.categoryForMedia(
                  cacheKey: cacheKey,
                  fileName: uri.pathSegments.isEmpty ? '' : uri.pathSegments.last,
                ),
                bytes: response.bodyBytes.length,
              ));
            }
          }

          if (bytes == null || bytes.isEmpty || bytes.length > 8 * 1024 * 1024) {
            return null;
          }
          // Reject common authentication/error bodies before persisting them
          // under an image extension. Keep less common image formats supported.
          final prefix = String.fromCharCodes(bytes.take(16)).trimLeft();
          if (prefix.startsWith('<') || prefix.startsWith('{') ||
              prefix.startsWith('[')) {
            return null;
          }
          final temporary = File(
            '${destination.path}.${DateTime.now().microsecondsSinceEpoch}.part',
          );
          try {
            await temporary.writeAsBytes(bytes, flush: true);
            if (await destination.exists()) await destination.delete();
            final saved = await temporary.rename(destination.path);
            await _prune(directory, keepPath: saved.path);
            return saved;
          } catch (_) {
            if (await temporary.exists()) {
              try { await temporary.delete(); } catch (_) {}
            }
            rethrow;
          }
          } catch (error) {
            debugPrint('Zenora media preview cache download failed: $error');
            return null;
          }
        } finally {
          _releaseDownloadSlot();
        }
      });

      try {
        return await pending;
      } finally {
        if (identical(_inFlight[destination.path], pending)) {
          _inFlight.remove(destination.path);
        }
      }
    } catch (error) {
      debugPrint('Zenora media preview cache lookup failed: $error');
      return null;
    }
  }

  static Future<void> _prune(
    Directory directory, {
    required String keepPath,
  }) {
    final current = _pruneInFlight;
    if (current != null) return current;
    final last = _lastPruneAt;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 1)) {
      return Future<void>.value();
    }

    final task = _pruneNow(directory, keepPath: keepPath).whenComplete(() {
      _lastPruneAt = DateTime.now();
      _pruneInFlight = null;
    });
    _pruneInFlight = task;
    return task;
  }

  static Future<void> _pruneNow(
    Directory directory, {
    required String keepPath,
  }) async {
    try {
      final files = <File>[];
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is File && !entity.path.endsWith('.part')) files.add(entity);
      }
      final entries = <({File file, int size, DateTime modified})>[];
      var total = 0;
      for (final file in files) {
        try {
          final stat = await file.stat();
          entries.add((file: file, size: stat.size, modified: stat.modified));
          total += stat.size;
        } catch (_) {}
      }
      if (total <= _maxCacheBytes) return;
      entries.sort((a, b) => a.modified.compareTo(b.modified));
      for (final entry in entries) {
        if (total <= _maxCacheBytes || entry.file.path == keepPath) continue;
        try {
          await entry.file.delete();
          total -= entry.size;
        } catch (_) {}
      }
    } catch (error) {
      debugPrint('Zenora media preview cache pruning skipped: $error');
    }
  }
}

/// Resolves a preview to the shared durable cache, then paints the local file.
/// The network is used only on a cache miss; subsequent builds and app launches
/// reuse the same file.
class ZenoraCachedMediaPreview extends StatefulWidget {
  const ZenoraCachedMediaPreview({
    super.key,
    required this.url,
    required this.cacheKey,
    this.fit = BoxFit.contain,
    this.width,
    this.height,
    this.placeholder,
    this.errorPlaceholder,
    this.fallbackToNetwork = true,
    this.cacheWidth,
    this.cacheHeight,
  });

  final String url;
  final String cacheKey;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Widget? placeholder;
  final Widget? errorPlaceholder;
  final bool fallbackToNetwork;
  final int? cacheWidth;
  final int? cacheHeight;

  @override
  State<ZenoraCachedMediaPreview> createState() =>
      _ZenoraCachedMediaPreviewState();
}

class _ZenoraCachedMediaPreviewState extends State<ZenoraCachedMediaPreview> {
  late Future<File?> _fileFuture;

  @override
  void initState() {
    super.initState();
    _fileFuture = _resolve();
  }

  Future<File?> _resolve() => ZenoraMediaPreviewCache.resolve(
        url: widget.url,
        cacheKey: widget.cacheKey,
      );

  @override
  void didUpdateWidget(covariant ZenoraCachedMediaPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.cacheKey != widget.cacheKey) {
      _fileFuture = _resolve();
    }
  }

  Widget _placeholder() => widget.placeholder ??
      const ColoredBox(color: Color(0xFF24262C));

  Widget _errorPlaceholder() => widget.errorPlaceholder ??
      const ColoredBox(
        color: Color(0xFF24262C),
        child: Center(
          child: Icon(
            Icons.broken_image_outlined,
            color: Colors.white38,
            size: 34,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<File?>(
      future: _fileFuture,
      builder: (context, snapshot) {
        final file = snapshot.data;
        if (file != null && file.existsSync()) {
          return Image.file(
            file,
            width: widget.width,
            height: widget.height,
            fit: widget.fit,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            cacheWidth: widget.cacheWidth,
            cacheHeight: widget.cacheHeight,
            errorBuilder: (_, __, ___) => _errorPlaceholder(),
          );
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return _placeholder();
        }
        // Chat-list previews fetch through the authenticated cache resolver.
        // Do not retry with Image.network, which cannot attach the Zenora session.
        if (!widget.fallbackToNetwork) return _errorPlaceholder();
        // Keep a visible fallback for transient cache/network failures. A later
        // rebuild/reopen retries the durable cache path with the same stable key.
        return widget.url.trim().isEmpty
            ? _errorPlaceholder()
            : Image.network(
                widget.url,
                width: widget.width,
                height: widget.height,
                fit: widget.fit,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
                cacheWidth: widget.cacheWidth,
                cacheHeight: widget.cacheHeight,
                errorBuilder: (_, __, ___) => _errorPlaceholder(),
              );
      },
    );
  }
}
