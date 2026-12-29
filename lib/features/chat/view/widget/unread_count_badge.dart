import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

/// Shared unread-count badge used by chat rows and the archive folder row.
class UnreadCountBadge extends StatelessWidget {
  const UnreadCountBadge({
    super.key,
    required this.count,
    this.isMuted = false,
    this.textKey,
  });

  final int count;
  final bool isMuted;
  final Key? textKey;

  @override
  Widget build(BuildContext context) {
    Palette.bind(context);
    return Padding(
      padding: const EdgeInsets.only(left: 4.0),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6.0, vertical: 2.0),
        decoration: BoxDecoration(
          color: isMuted ? const Color(0xFF8E8E93) : Palette.accent,
          borderRadius: BorderRadius.circular(12.0),
        ),
        child: Text(
          key: textKey,
          count.toString(),
          style: TextStyle(
            color: isMuted ? Colors.white : Palette.primaryText,
            fontSize: 10,
          ),
        ),
      ),
    );
  }
}
