import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/utils/presence_status_label.dart';
import 'package:telware_cross_platform/features/chat/view/widget/member_tile_widget.dart';

/// Add Members reuses the exact member row used by New Group. Selection is
/// rendered by MemberTileWidget's 20px avatar overlay, never by a trailing
/// control, so avatar size, spacing, typography and dividers stay identical.
class ZenoraAddMemberTile extends StatelessWidget {
  final Map<String, dynamic> user;
  final bool selected;
  final VoidCallback onTap;

  const ZenoraAddMemberTile({
    super.key,
    required this.user,
    required this.selected,
    required this.onTap,
  });

  static int _asInt(dynamic value) {
    if (value == true) return 1;
    if (value == false || value == null) return 0;
    return int.tryParse(value.toString()) ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    final id = _asInt(user['id']);
    final displayName = (user['display_name'] ?? '').toString().trim();
    final username = (user['username'] ?? '').toString().trim();
    final name = displayName.isNotEmpty
        ? displayName
        : username.isNotEmpty
            ? '@$username'
            : 'User $id';
    final isOnline = _asInt(user['is_online']) == 1;
    final lastSeenAt = parseLastSeenAt(null, value: user['last_seen_at']);

    return MemberTileWidget(
      text: name,
      subtext: presenceStatusLabel(
        isOnline: isOnline,
        lastSeenAt: lastSeenAt,
      ),
      imagePath: (user['avatar_path'] ?? '').toString(),
      avatarIdentity: id > 0 ? id.toString() : null,
      isOnline: isOnline,
      subtextColor: isOnline ? ZenoraThemeColors.of(context).success : ZenoraThemeColors.of(context).secondaryText,
      showSelected: selected,
      onTap: onTap,
    );
  }
}
