import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

/// Small, defensive avatar renderer for reaction chips and reactor lists.
///
/// The Web API intentionally exposes a public, tiny thumbnail URL for
/// reactions. Resolve its app-subfolder-relative path with Zenora's configured
/// base URL, keep the low-bandwidth reaction derivative, and provide a safe
/// placeholder when a profile has no avatar or the thumbnail is unavailable.
class ZenoraReactionAvatar extends StatelessWidget {
  const ZenoraReactionAvatar({
    super.key,
    required this.avatarPath,
    this.radius = 16,
    this.fallbackLabel = '',
  });

  final String avatarPath;
  final double radius;
  final String fallbackLabel;

  @override
  Widget build(BuildContext context) {
    final raw = avatarPath.trim();
    final client = ZenoraApiClient.instance;
    final url = raw.isEmpty ? '' : client.resolvePublicUrl(raw);
    final diameter = radius * 2;

    Widget placeholder() {
      final label = fallbackLabel.trim();
      return CircleAvatar(
        radius: radius,
        backgroundColor: Palette.trinary,
        child: label.isEmpty
            ? Icon(
                Icons.person_outline_rounded,
                size: mathMax(10, radius * 1.05),
                color: Palette.accentText,
              )
            : Text(
                label.substring(0, 1).toUpperCase(),
                style: TextStyle(
                  color: Palette.primaryText,
                  fontSize: mathMax(9, radius * 0.9),
                  fontWeight: FontWeight.w600,
                ),
              ),
      );
    }

    if (url.isEmpty) return placeholder();

    return ClipOval(
      child: Image.network(
        url,
        width: diameter,
        height: diameter,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.low,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => placeholder(),
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          return SizedBox(
            width: diameter,
            height: diameter,
            child: placeholder(),
          );
        },
      ),
    );
  }

  static double mathMax(double a, double b) => a > b ? a : b;
}
