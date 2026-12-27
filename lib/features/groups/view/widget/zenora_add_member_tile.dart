import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/utils/presence_status_label.dart';
import 'package:telware_cross_platform/features/chat/view/widget/member_tile_widget.dart';

/// Add Members row built on the same visual component as Contacts and Members.
class ZenoraAddMemberTile extends StatelessWidget {
  final Map<String, dynamic> user;
  final bool selected;
  final bool showDivider;
  final VoidCallback onTap;

  const ZenoraAddMemberTile({
    super.key,
    required this.user,
    required this.selected,
    required this.showDivider,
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
    final status = presenceStatusLabel(
      isOnline: isOnline,
      lastSeenAt: lastSeenAt,
    );

    return MemberTileWidget(
      text: name,
      subtext: status,
      imagePath: (user['avatar_path'] ?? '').toString(),
      avatarIdentity: id > 0 ? id.toString() : null,
      isOnline: isOnline,
      isVerified: _asInt(user['is_verified']) == 1,
      subtextColor: isOnline ? Palette.valid : Palette.accentText,
      showSelected: false,
      showDivider: showDivider,
      onTap: onTap,
      trailing: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: selected ? Palette.primary : Colors.transparent,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? Palette.primary : Palette.accentText,
            width: 1.5,
          ),
        ),
        child: selected
            ? const Icon(Icons.check, color: Colors.white, size: 16)
            : null,
      ),
    );
  }
}
