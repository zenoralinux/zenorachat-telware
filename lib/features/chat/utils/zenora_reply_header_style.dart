import 'package:flutter/material.dart';

/// Applies a restrained identity tint while preserving the active chat surface.
Color zenoraReplyHeaderBackgroundColor(
  Color accentColor, {
  required Color surfaceColor,
}) {
  return Color.alphaBlend(accentColor.withOpacity(0.12), surfaceColor);
}
