import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/theme/zenora_avatar_accent.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

import 'package:telware_cross_platform/core/utils.dart';
import '../../../user/view/widget/avatar_generator.dart';

class SettingsOptionWidget extends StatelessWidget {
  final IconData? icon;
  final GlobalKey? trailingIconKey;
  final GlobalKey? tileKey;
  final String? imagePath;
  final Uint8List? imageMemory;
  final String? avatarUrl;
  final double imageWidth;
  final double imageHeight;
  final double imageRadius;
  final String text;
  final String subtext;
  final String? avatarIdentity;
  final String trailing;
  final IconData? trailingIcon;
  final VoidCallback? trailingIconAction;
  final double fontSize;
  final FontWeight? fontWeight;
  final double? subtextFontSize;
  final double? trailingFontSize;
  final EdgeInsets? trailingPadding;
  final Color iconColor;
  final Color color;
  final Color? subtextColor;
  final Color? trailingColor;
  final bool showDivider;
  final bool? avatar;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const SettingsOptionWidget({
    super.key,
    this.trailingIconKey,
    this.tileKey,
    this.icon,
    required this.text,
    this.imagePath,
    this.imageMemory,
    this.avatarUrl,
    this.avatar,
    this.imageWidth = 45,
    this.imageHeight = 45,
    this.imageRadius = 50,
    this.subtext = "",
    this.avatarIdentity,
    this.fontSize = 14,
    this.fontWeight = FontWeight.normal,
    this.subtextFontSize,
    this.trailingFontSize,
    this.iconColor = ZenoraThemeColors.of(context).secondaryText,
    this.color = ZenoraThemeColors.of(context).primaryText,
    this.trailing = "",
    this.trailingIcon,
    this.trailingIconAction,
    this.trailingPadding,
    this.trailingColor = ZenoraThemeColors.of(context).primaryAccent,
    this.subtextColor = ZenoraThemeColors.of(context).secondaryText,
    this.showDivider = true,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: Dimensions.optionsHorizontalPad,
            vertical: Dimensions.optionsVerticalPad),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon,
                  key: key != null
                      ? ValueKey("${(key as ValueKey).value}-icon")
                      : null,
                  color: iconColor),
              const SizedBox(width: 16),
            ] else if (imagePath != null) ...[
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(imageRadius),
                  child: Image.asset(
                    imagePath!,
                    width: imageWidth,
                    height: imageHeight,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            ] else if (imageMemory != null) ...[
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(imageRadius),
                  child: Image.memory(
                    imageMemory!,
                    width: imageWidth,
                    height: imageHeight,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            ] else if (avatarUrl?.trim().isNotEmpty == true) ...[
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: FutureBuilder<Uint8List?>(
                  future: ZenoraApiClient.instance.downloadAvatarBytes(avatarUrl),
                  builder: (context, snapshot) {
                    final bytes = snapshot.data;
                    if (bytes == null || bytes.isEmpty) {
                      return AvatarGenerator(
                        name: text,
                        backgroundColor:
                            (avatarIdentity?.trim().isNotEmpty ?? false)
                                ? ZenoraAvatarAccent.forIdentityKey(
                                    avatarIdentity!.trim(),
                                  )
                                : getRandomColor(text),
                        size: imageWidth,
                      );
                    }
                    return ClipOval(
                      child: Image.memory(
                        bytes,
                        width: imageWidth,
                        height: imageHeight,
                        fit: BoxFit.cover,
                      ),
                    );
                  },
                ),
              ),
            ] else if (avatar != null) ...[
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: AvatarGenerator(
                  name: text,
                  backgroundColor:
                      (avatarIdentity?.trim().isNotEmpty ?? false)
                          ? ZenoraAvatarAccent.forIdentityKey(avatarIdentity!.trim())
                          : getRandomColor(text),
                  size: imageWidth,
                ),
              ),
            ],
            Expanded(
              child: Column(
                children: [
                  ListTile(
                    key: tileKey,
                    title: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          text,
                          style: TextStyle(
                            color: color,
                            fontSize: fontSize,
                            fontWeight: fontWeight ?? FontWeight.normal,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                        if (subtext != "") ...[
                          Text(
                            subtext,
                            style: TextStyle(
                              color: subtextColor ?? ZenoraThemeColors.of(context).secondaryText,
                              fontSize: subtextFontSize ?? fontSize * 0.8,
                            ),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          )
                        ]
                      ],
                    ),
                    trailing: trailing.isNotEmpty
                        ? Padding(
                            padding: trailingPadding ?? const EdgeInsets.all(0),
                            child: Text(
                              trailing,
                              key: key != null
                                  ? ValueKey(
                                      "${(key as ValueKey).value}-trailing")
                                  : null,
                              style: TextStyle(
                                fontSize: trailingFontSize ?? fontSize * 0.9,
                                color: trailingColor ?? ZenoraThemeColors.of(context).primaryAccent,
                              ),
                            ),
                          )
                        : trailingIcon != null
                            ? IconButton(
                                key: trailingIconKey,
                                icon: Icon(
                                  trailingIcon,
                                  color: trailingColor ?? ZenoraThemeColors.of(context).primaryAccent,
                                ),
                                onPressed: trailingIconAction,
                              )
                            : null,
                    onTap: onTap,
                    onLongPress: onLongPress,
                  ),
                  if (showDivider) Divider(),
                ],
              ),
            )
          ],
        ));
  }
}
