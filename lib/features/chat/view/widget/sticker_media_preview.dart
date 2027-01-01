import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_alpha_skeleton.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_picker_media_preview.dart';

/// Low-resolution renderer shared by Sticker Picker, pack selector and sheets.
/// Tile geometry remains controlled by the caller; only local decode/texture
/// dimensions are reduced.
class StickerMediaPreview extends StatelessWidget {
  const StickerMediaPreview({
    super.key,
    required this.url,
    this.animated = false,
    this.isActive = true,
    this.posterOnly = false,
    this.fit = BoxFit.contain,
    this.placeholderUrl,
    this.cacheKey,
    this.maxPixelDimension = 192,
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
      return ZenoraPickerVideoPreview(
        url: url,
        cacheKey: key,
        previewUrl: placeholderUrl,
        isActive: isActive,
        playbackEnabled: !posterOnly,
        maxTexturePixels: maxPixelDimension,
        priority: 20,
        fit: fit,
        placeholder: StickerAlphaSkeleton(
          previewUrl: placeholderUrl ?? '',
          animate: isActive,
        ),
      );
    }

    return ZenoraPickerImagePreview(
      url: url,
      cacheKey: key,
      isActive: isActive,
      isAnimated: isAnimatedImage,
      playbackEnabled: !posterOnly,
      maxPixelDimension: maxPixelDimension,
      fit: fit,
      placeholder: StickerAlphaSkeleton(
        previewUrl: placeholderUrl ?? '',
        animate: isActive,
      ),
    );
  }
}
