import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_members_repository.dart';

class SenderNameWidget extends ConsumerStatefulWidget {
  final bool showInfo, isSentByMe;
  final bool physicalLeftAlignment;
  final bool isGroup;
  final bool isChannelGroupMirror;
  final int roomId;
  final String userId;
  final String? senderDisplayName;
  final dynamic keyValue;
  final Color nameColor;

  const SenderNameWidget(
    this.keyValue,
    this.nameColor, {
    super.key,
    required this.showInfo,
    required this.isSentByMe,
    this.physicalLeftAlignment = false,
    this.isGroup = false,
    this.isChannelGroupMirror = false,
    this.roomId = 0,
    required this.userId,
    this.senderDisplayName,
  });

  @override
  ConsumerState<SenderNameWidget> createState() => _SenderNameWidgetState();

  /// A channel post mirrored into a group must never inherit the original
  /// author's group role or custom administrator title.
  bool get canShowAdminTitle =>
      isGroup && !isChannelGroupMirror && roomId > 0;
}

class _SenderNameWidgetState extends ConsumerState<SenderNameWidget> {
  String otherUserName = '';
  String adminTitle = '';

  @override
  void initState() {
    super.initState();
    _getName();
  }

  @override
  void didUpdateWidget(covariant SenderNameWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId ||
        oldWidget.senderDisplayName != widget.senderDisplayName ||
        oldWidget.isSentByMe != widget.isSentByMe ||
        oldWidget.showInfo != widget.showInfo ||
        oldWidget.isGroup != widget.isGroup ||
        oldWidget.isChannelGroupMirror != widget.isChannelGroupMirror ||
        oldWidget.roomId != widget.roomId) {
      otherUserName = '';
      adminTitle = '';
      _getName();
    }
  }

  Future<void> _getName() async {
    if (!widget.showInfo || widget.isSentByMe) return;

    if (widget.canShowAdminTitle) {
      _loadAdminTitle();
    }

    final providedName = widget.senderDisplayName?.trim() ?? '';
    if (providedName.isNotEmpty) {
      if (!mounted) return;
      setState(() => otherUserName = providedName);
      return;
    }

    if (widget.userId.trim().isEmpty || widget.userId.trim() == '0') {
      if (!mounted) return;
      setState(() => otherUserName = 'Unknown user');
      return;
    }

    try {
      final user = await ref
          .read(chatsViewModelProvider.notifier)
          .getUser(widget.userId);
      if (!mounted) return;
      final name = <String>[
        user?.screenFirstName.trim() ?? '',
        user?.screenLastName.trim() ?? '',
      ].where((part) => part.isNotEmpty).join(' ').trim();
      setState(() {
        otherUserName = name.isNotEmpty ? name : (user?.username ?? 'User');
      });
    } catch (error) {
      if (!mounted) return;
      debugPrint('Zenora message sender name load failed: $error');
      setState(() => otherUserName = 'User');
    }
  }

  Future<void> _loadAdminTitle() async {
    try {
      final titles = await ZenoraRoomMembersRepository.instance
          .fetchAdminTitles(roomId: widget.roomId);
      if (!mounted) return;
      final nextTitle = titles[int.tryParse(widget.userId) ?? 0] ?? '';
      if (nextTitle != adminTitle) {
        setState(() => adminTitle = nextTitle);
      }
    } catch (error) {
      // The sender name remains visible if the optional role snapshot fails.
      debugPrint('Zenora message admin title load failed: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isSentByMe || !widget.showInfo) {
      return const SizedBox.shrink();
    }
    return SenderNameHeader(
      key: ValueKey(
          '${widget.keyValue}${MessageKeys.messageSenderPostfix.value}'),
      name: otherUserName,
      adminTitle: adminTitle,
      nameColor: widget.nameColor,
      physicalLeftAlignment: widget.physicalLeftAlignment,
    );
  }
}

/// Telegram-style sender row: the sender stays at the physical left edge and
/// a custom group-admin title is pinned to the physical right edge.
class SenderNameHeader extends StatelessWidget {
  final String name;
  final String adminTitle;
  final Color nameColor;
  final bool physicalLeftAlignment;

  const SenderNameHeader({
    super.key,
    required this.name,
    this.adminTitle = '',
    required this.nameColor,
    this.physicalLeftAlignment = false,
  });

  @override
  Widget build(BuildContext context) {
    final title = adminTitle.trim();
    final themeColors = ZenoraThemeColors.of(context);
    return Row(
      textDirection: TextDirection.ltr,
      mainAxisSize: MainAxisSize.max,
      children: [
        Expanded(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign:
                physicalLeftAlignment ? TextAlign.left : TextAlign.start,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: nameColor,
              fontSize: 12,
            ),
          ),
        ),
        if (title.isNotEmpty) ...[
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: themeColors.incomingMetadata,
                fontSize: 11,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
