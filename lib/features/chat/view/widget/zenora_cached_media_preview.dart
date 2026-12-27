import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_offline_cache_utils.dart';
import 'package:telware_cross_platform/core/services/zenora_data_storage_manager.dart';

/// Durable disk cache for static media previews (photo thumbnails and video/GIF posters).
///
/// Full media files keep using ZenoraApiClient's existing media cache. This cache is
/// separate so a preview remains available even when the user has not downloaded
/// the original photo or video.
class ZenoraMediaPreviewCache {
  ZenoraMediaPreviewCache._();

  static final Map<String, Future<File?>> _inFlight = <String, Future<File?>>{};
  static const int _maxCacheBytes = 512 * 1024 * 1024;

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
    return '$digest.$extension';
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
      final accountScope =
          await ZenoraApiClient.instance.offlineCacheScope();
      final directory = Directory(
        '${support.path}/zenora-media-previews/$accountScope',
      );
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
        try {
          final client = ZenoraApiClient.instance;
          final apiOrigin = Uri.parse(client.apiBaseUrl).origin;
          final webOrigin = Uri.parse(client.webBaseUrl).origin;
          final temporary = File(
            '${destination.path}.${DateTime.now().microsecondsSinceEpoch}.part',
          );
          try {
            if (uri.origin == apiOrigin && uri.origin == webOrigin) {
              // Same-origin Zenora previews use the persisted PHP session cookie.
              final bytes = await client.downloadProtectedBytes(normalizedUrl);
              if (bytes == null || bytes.isEmpty || bytes.length > 8 * 1024 * 1024) {
                return null;
              }
              final prefix = String.fromCharCodes(bytes.take(16)).trimLeft();
              if (prefix.startsWith('<') || prefix.startsWith('{') ||
                  prefix.startsWith('[')) {
                return null;
              }
              await temporary.writeAsBytes(bytes, flush: true);
            } else {
              // Third-party posters use the isolated unauthenticated downloader,
              // so the configured HTTP proxy is respected without leaking PHP cookies.
              final response = await client.downloadMediaFile(
                url: normalizedUrl,
                savePath: temporary.path,
              ).timeout(const Duration(seconds: 25));
              final contentType = (response.headers.value('content-type') ?? '')
                  .split(';').first.trim().toLowerCase();
              if (contentType == 'text/html' ||
                  contentType == 'application/json' ||
                  contentType == 'text/json') {
                return null;
              }
              if (!await temporary.exists() ||
                  await temporary.length() <= 0 ||
                  await temporary.length() > 8 * 1024 * 1024) {
                return null;
              }
              final prefixBytes = await temporary.openRead(0, 16).fold<List<int>>(
                <int>[],
                (all, part) => all..addAll(part),
              );
              final prefix = String.fromCharCodes(prefixBytes).trimLeft();
              if (prefix.startsWith('<') || prefix.startsWith('{') ||
                  prefix.startsWith('[')) {
                return null;
              }
            }
            if (!await temporary.exists() || await temporary.length() <= 0) {
              return null;
            }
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
  }) async {
    await pruneZenoraDiskCache(
      directory: directory,
      maxBytes: _maxCacheBytes,
      keepPath: keepPath,
    );
    await ZenoraDataStorageManager.instance.enforceGlobalCacheLimit(keepPath: keepPath);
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
  });

  final String url;
  final String cacheKey;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Widget? placeholder;
  final Widget? errorPlaceholder;
  final bool fallbackToNetwork;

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
            errorBuilder: (_, __, ___) => _errorPlaceholder(),
          );
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return _placeholder();
        }
        // Chat-list previews fetch through the authenticated cache resolver.
        // Do not retry with Image.network, which cannot attach the Zenora session.
        if (!widget.fallbackToNetwork) return _errorPlaceholder();
        // All network preview requests pass through the authenticated/proxy-aware
        // cache resolver above. Avoid Image.network here because it cannot attach
        // the Zenora session or consistently honor the app proxy.
        return _errorPlaceholder();
      },
    );
  }
}
