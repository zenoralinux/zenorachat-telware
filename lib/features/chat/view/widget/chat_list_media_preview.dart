import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_cached_media_preview.dart';

typedef ChatListPreviewBytesLoader = Future<Uint8List?> Function(String publicUrl);

/// Small, authenticated thumbnail renderer used only by the existing chat-list
/// row. It downloads server-generated chat-list derivatives, never originals.
class ChatListMediaPreview extends StatelessWidget {
  const ChatListMediaPreview({
    super.key,
    required this.imageUrls,
    this.cacheKeys,
    this.totalCount = 0,
    this.isCircular = false,
    this.size = 18,
    this.loadBytes,
  });

  final List<String> imageUrls;
  final List<String>? cacheKeys;
  final int totalCount;
  final bool isCircular;
  final double size;

  /// Optional in-memory loader retained for isolated widget tests.
  final ChatListPreviewBytesLoader? loadBytes;

  String _cacheKey(int index, String url) {
    final explicit = cacheKeys != null && index < cacheKeys!.length
        ? cacheKeys![index].trim()
        : '';
    return explicit.isNotEmpty ? explicit : 'chat-list-preview:$url';
  }

  @override
  Widget build(BuildContext context) {
    final entries = <({String url, String cacheKey})>[];
    for (var index = 0; index < imageUrls.length; index++) {
      final url = imageUrls[index].trim();
      if (url.isEmpty) continue;
      entries.add((url: url, cacheKey: _cacheKey(index, url)));
    }
    if (entries.isEmpty) return const SizedBox.shrink();

    if (isCircular || (totalCount <= 1 && entries.length == 1)) {
      return _ChatListPreviewThumbnail(
        imageUrl: entries.first.url,
        cacheKey: entries.first.cacheKey,
        size: size,
        isCircular: isCircular,
        loadBytes: loadBytes,
      );
    }

    final count = totalCount > 0 ? totalCount : entries.length;
    final slotCount = count > 2 ? 3 : (entries.length < 2 ? entries.length : 2);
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
                cacheKey: '',
                size: size,
                loadBytes: loadBytes,
                overlayText: '+${count - 2}',
              ),
            );
          }
          final entry = index < entries.length ? entries[index] : null;
          return Padding(
            padding: EdgeInsetsDirectional.only(start: index == 0 ? 0 : 2),
            child: _ChatListPreviewThumbnail(
              imageUrl: entry?.url ?? '',
              cacheKey: entry?.cacheKey ?? '',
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
    required this.cacheKey,
    required this.size,
    this.isCircular = false,
    this.overlayText,
    this.loadBytes,
  });

  final String imageUrl;
  final String cacheKey;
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

  String _protectedUrl() {
    try {
      final raw = imageUrl.trim();
      final parsed = Uri.tryParse(raw);
      if (parsed == null) return '';
      if (parsed.path.endsWith('/media_download.php')) return raw;
      return ZenoraApiClient.instance.mediaDownloadUrlFromPublicUrl(raw);
    } catch (error) {
      // Widget tests and the brief pre-auth shell can build before dotenv/auth
      // is initialized. Keep a safe placeholder instead of throwing in build().
      debugPrint('Chat-list media preview URL is not ready: $error');
      return '';
    }
  }

  Widget _image() {
    if (imageUrl.trim().isEmpty) return _placeholder();

    final testLoader = loadBytes;
    if (testLoader != null) {
      return FutureBuilder<Uint8List?>(
        future: testLoader(imageUrl),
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

    final protectedUrl = _protectedUrl();
    if (protectedUrl.isEmpty) return _placeholder();

    return ZenoraCachedMediaPreview(
      key: ValueKey<String>('$cacheKey|$protectedUrl'),
      url: protectedUrl,
      cacheKey: cacheKey,
      width: size,
      height: size,
      fit: BoxFit.cover,
      fallbackToNetwork: false,
      placeholder: _placeholder(),
      errorPlaceholder: _placeholder(),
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
}
