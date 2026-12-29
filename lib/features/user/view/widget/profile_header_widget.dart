
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/core/theme/zenora_avatar_accent.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';

class ProfileHeader extends ConsumerWidget {
  final BoxConstraints constraints;
  final Uint8List? photoBytes;
  final String displayName;
  final String? substring;
  final VoidCallback? onPhotoTap;
  final String? avatarIdentity;

  const ProfileHeader({
    super.key,
    this.constraints = const BoxConstraints(),
    required this.photoBytes,
    required this.displayName,
    this.substring,
    this.onPhotoTap,
    this.avatarIdentity,
  });

  double _calculateFactor(BoxConstraints constraints) {
    double maxExtent = 130.0;
    double scrollOffset = constraints.maxHeight - kToolbarHeight;
    double factor =
        scrollOffset > 0 ? (maxExtent - scrollOffset) / maxExtent * 90.0 : 60.0;
    return factor.clamp(0, 90.0);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeColors = ZenoraThemeColors.of(context);
    final double factor = _calculateFactor(constraints);
    final identity = avatarIdentity?.trim() ?? '';
    final avatarColor = identity.isEmpty
        ? getRandomColor(displayName)
        : ZenoraAvatarAccent.forIdentityKey(identity);

    return Padding(
      padding: EdgeInsets.fromLTRB(factor, 0, 0, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const SizedBox(width: 8),
          GestureDetector(
            onTap: onPhotoTap,
            child: CircleAvatar(
              radius: 20,
              backgroundImage:
                  photoBytes != null ? MemoryImage(photoBytes!) : null,
              backgroundColor: photoBytes == null ? avatarColor : null,
              child: photoBytes == null
                  ? Text(
                      getInitials(displayName),
                      style: TextStyle(
                        fontWeight: FontWeight.w500,
                        color: themeColors.drawerText,
                      ),
                    )
                  : null,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayName,
                  style: TextStyle(
                    fontSize: 14 + 6 * factor / 100,
                    fontWeight: FontWeight.bold,
                    color: themeColors.drawerText,
                  ),
                ),
                if (substring != null)
                  Text(
                    substring!,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.15,
                      color: <String>{'online', 'bot'}.contains(substring!.toLowerCase())
                          ? const Color(0xFF35C759)
                          : substring!.toLowerCase() == 'service notification'
                              ? const Color(0xFF3390EC)
                              : themeColors.drawerSecondaryText,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          )
        ],
      ),
    );
  }
}
