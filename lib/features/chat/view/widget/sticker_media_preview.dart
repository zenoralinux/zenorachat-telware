import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_picker_media_preview.dart';

/// Sticker media renderer shared by the picker, pack sheet and pack navigation.
/// Regular sticker tiles stay blank until the original is ready; navigation
/// icons may opt into a static poster to remain identifiable.
class StickerMediaPreview extends StatelessWidget {
  const StickerMediaPreview({
    super.key,
    required this.url,
    required this.animated,
    required this.isActive,
    this.posterOnly = false,
    this.fit = BoxFit.contain,
    this.placeholderUrl,
    this.cacheKey,
    this.maxPixelDimension = 176,
  });

  final String url;
  final bool animated;
  final bool isActive;
  final bool posterOnly;
  final BoxFit fit;
  final String? placeholderUrl;
  final String? cacheKey;
  final int maxPixelDimension;

  @override
  Widget build(BuildContext context) {
    final normalized = url.trim().toLowerCase();
    final isWebm = normalized.split('?').first.endsWith('.webm');
    final isAnimatedImage = normalized.split('?').first.endsWith('.webp');
    final key = cacheKey ?? 'sticker-preview:' + url;

    if (isWebm || animated) {
      return SizedBox.expand(
        child: ZenoraPickerVideoPreview(
          url: url,
          cacheKey: key,
          previewUrl: placeholderUrl,
          isActive: isActive,
          playbackEnabled: !posterOnly,
          maxTexturePixels: maxPixelDimension,
          priority: 20,
          fit: fit,
          showPreviewWhileLoading: posterOnly,
          placeholder: const SizedBox.expand(),
        ),
      );
    }

    return SizedBox.expand(
      child: ZenoraPickerImagePreview(
        url: url,
        cacheKey: key,
        isActive: isActive,
        isAnimated: isAnimatedImage,
        playbackEnabled: !posterOnly,
        maxPixelDimension: maxPixelDimension,
        fit: fit,
        showPreviewWhileLoading: posterOnly,
        placeholder: const SizedBox.expand(),
      ),
    );
  }
}
