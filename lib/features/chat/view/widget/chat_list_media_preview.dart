import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

typedef ChatListPreviewBytesLoader = Future<Uint8List?> Function(String publicUrl);

/// Small, authenticated thumbnail renderer used only by the existing chat-list
/// row. It intentionally downloads the server-generated chat-list derivatives,
/// never the original media file or a message-sized poster.
class ChatListMediaPreview extends StatelessWidget {
  const ChatListMediaPreview({
    super.key,
    required this.imageUrls,
    this.totalCount = 0,
    this.isCircular = false,
    this.size = 18,
    this.loadBytes,
  });

  final List<String> imageUrls;
  final int totalCount;
  final bool isCircular;
  final double size;
  final ChatListPreviewBytesLoader? loadBytes;

  @override
  Widget build(BuildContext context) {
    // Keep empty slots: they render as placeholders rather than shifting
    // album positions when one attachment has no dedicated list derivative.
    final urls = imageUrls
        .map((url) => url.trim())
        .toList(growable: false);
    if (urls.isEmpty) return const SizedBox.shrink();

    if (isCircular || (totalCount <= 1 && urls.length == 1)) {
      return _ChatListPreviewThumbnail(
        imageUrl: urls.first,
        size: size,
        isCircular: isCircular,
        loadBytes: loadBytes,
      );
    }

    final count = totalCount > 0 ? totalCount : urls.length;
    final slotCount = count > 2 ? 3 : (urls.length < 2 ? urls.length : 2);
    return SizedBox(
      height: size,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: List<Widget>.generate(slotCount, (index) {
          final isOverflowSlot = count > 2 && index == 2;
          if (isOverflowSlot) {
            return Padding(
              padding: EdgeInsetsDirectional.only(start: index == 0 ? 0 : 2),
              child: _ChatListPreviewThumbnail(
                imageUrl: '',
                size: size,
                loadBytes: loadBytes,
                overlayText: '+${count - 2}',
              ),
            );
          }
          final url = index < urls.length ? urls[index] : '';
          return Padding(
            padding: EdgeInsetsDirectional.only(start: index == 0 ? 0 : 2),
            child: _ChatListPreviewThumbnail(
              imageUrl: url,
              size: size,
              loadBytes: loadBytes,
            ),
          );
        }),
      ),
    );
  }
}

class _ChatListPreviewThumbnail extends StatelessWidget {
  const _ChatListPreviewThumbnail({
    required this.imageUrl,
    required this.size,
    this.isCircular = false,
    this.overlayText,
    this.loadBytes,
  });

  final String imageUrl;
  final double size;
  final bool isCircular;
  final String? overlayText;
  final ChatListPreviewBytesLoader? loadBytes;

  @override
  Widget build(BuildContext context) {
    final child = SizedBox(
      width: size,
      height: size,
      child: overlayText != null
          ? Stack(
              fit: StackFit.expand,
              children: [
                _image(),
                ColoredBox(
                  color: Colors.black.withOpacity(0.56),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        overlayText!,
                        maxLines: 1,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 8,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            )
          : _image(),
    );

    if (isCircular) return ClipOval(child: child);
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: child,
    );
  }

  Widget _image() {
    if (imageUrl.trim().isEmpty) return _placeholder();
    final future = loadBytes?.call(imageUrl) ?? _loadCachedBytes(imageUrl);
    return FutureBuilder<Uint8List?>(
      future: future,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) return _placeholder();
        return Image.memory(
          bytes,
          width: size,
          height: size,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.low,
          gaplessPlayback: true,
          errorBuilder: (context, error, stackTrace) => _placeholder(),
        );
      },
    );
  }

  Widget _placeholder() => ColoredBox(
        color: Colors.black.withOpacity(0.10),
        child: const Center(
          child: Icon(
            Icons.image_outlined,
            size: 10,
            color: Colors.white70,
          ),
        ),
      );

  static final LinkedHashMap<String, Future<Uint8List?>> _bytesCache =
      LinkedHashMap<String, Future<Uint8List?>>();

  static Future<Uint8List?> _loadCachedBytes(String publicUrl) {
    try {
      final client = ZenoraApiClient.instance;
      final parsed = Uri.tryParse(publicUrl);
      final protectedUrl = parsed != null &&
              parsed.path.endsWith('/media_download.php')
          ? publicUrl
          : client.mediaDownloadUrlFromPublicUrl(publicUrl);
      if (protectedUrl.isEmpty) return Future<Uint8List?>.value(null);

      final cached = _bytesCache.remove(protectedUrl);
      if (cached != null) {
        _bytesCache[protectedUrl] = cached;
        return cached;
      }

      final pending = client.downloadProtectedBytes(protectedUrl).then(
        (bytes) {
          if (bytes == null) _bytesCache.remove(protectedUrl);
          return bytes;
        },
      ).catchError((Object error) {
        _bytesCache.remove(protectedUrl);
        debugPrint('Chat-list media thumbnail download failed: $error');
        return null;
      });
      _bytesCache[protectedUrl] = pending;
      while (_bytesCache.length > 192) {
        _bytesCache.remove(_bytesCache.keys.first);
      }
      return pending;
    } catch (error) {
      debugPrint('Chat-list media thumbnail URL rejected: $error');
      return Future<Uint8List?>.value(null);
    }
  }
}
