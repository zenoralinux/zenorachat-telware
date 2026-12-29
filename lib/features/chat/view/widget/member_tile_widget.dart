import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/view/widget/profile_avatar_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/selection_check_indicator.dart';

class MemberTileWidget extends StatelessWidget {
  final String? imagePath;
  final String text;
  final String subtext;
  final String? moreInfo;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool showDivider;
  final bool showSelected;
  final bool isOnline;
  final bool isVerified;
  final String? avatarIdentity;
  final Color? subtextColor;
  final Widget? trailing;

  const MemberTileWidget({
    super.key,
    this.imagePath,
    required this.text,
    required this.subtext,
    this.moreInfo,
    this.onTap,
    this.onLongPress,
    this.showDivider = true,
    this.showSelected = false,
    this.isOnline = false,
    this.isVerified = false,
    this.avatarIdentity,
    this.subtextColor,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Dimensions.optionsHorizontalPad,
          vertical: 6.0,
        ),
        child: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                ProfileAvatarWidget(
                  text: text,
                  imagePath: imagePath,
                  authenticatedImage: true,
                  avatarIdentity: avatarIdentity,
                ),
                if (isOnline)
                  Positioned(
                    bottom: 0,
                    left: 0,
                    child: Container(
                      width: 13,
                      height: 13,
                      decoration: BoxDecoration(
                        color: ZenoraThemeColors.of(context).success,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: ZenoraThemeColors.of(context).surface,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                if (showSelected)
                  const Positioned(
                    bottom: 0,
                    right: 0,
                    child: SelectionCheckIndicator(),
                  ),
              ],
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            color: ZenoraThemeColors.of(context).primaryText,
                          ),
                        ),
                      ),
                      if (isVerified) ...[
                        const SizedBox(width: 4),
                        Icon(
                          Icons.verified_rounded,
                          size: 16,
                          color: ZenoraThemeColors.of(context).primaryAccent,
                        ),
                      ],
                      if (moreInfo != null) ...[
                        const SizedBox(width: 6),
                        Text(
                          moreInfo!,
                          style: TextStyle(
                            fontSize: 14,
                            color: ZenoraThemeColors.of(context).primaryAccent,
                          ),
                        ),
                      ],
                    ],
                  ),
                  Text(
                    subtext,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: subtextColor ?? ZenoraThemeColors.of(context).secondaryText,
                    ),
                    textAlign: TextAlign.left,
                  ),
                  if (showDivider) Divider(color: ZenoraThemeColors.of(context).surface),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 8),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}
