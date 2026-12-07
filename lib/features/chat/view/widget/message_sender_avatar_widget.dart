import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/view/widget/profile_avatar_widget.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';

class MessageSenderAvatarWidget extends ConsumerStatefulWidget {
  const MessageSenderAvatarWidget({
    super.key,
    required this.userId,
    this.size = 34,
  });

  final String userId;
  final double size;

  @override
  ConsumerState<MessageSenderAvatarWidget> createState() =>
      _MessageSenderAvatarWidgetState();
}

class _MessageSenderAvatarWidgetState
    extends ConsumerState<MessageSenderAvatarWidget> {
  late Future<_MessageAvatarData> _avatarFuture;

  @override
  void initState() {
    super.initState();
    _avatarFuture = _loadAvatar();
  }

  @override
  void didUpdateWidget(covariant MessageSenderAvatarWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId) {
      _avatarFuture = _loadAvatar();
    }
  }

  Future<_MessageAvatarData> _loadAvatar() async {
    try {
      final user = await ref
          .read(chatsViewModelProvider.notifier)
          .getUser(widget.userId);
      final name = <String>[
        user?.screenFirstName.trim() ?? '',
        user?.screenLastName.trim() ?? '',
      ].where((part) => part.isNotEmpty).join(' ').trim();
      final displayName = name.isNotEmpty
          ? name
          : ((user?.username ?? '').trim().isNotEmpty
              ? user!.username
              : 'User');

      Uint8List? bytes;
      final photo = user?.photo?.trim() ?? '';
      if (photo.isNotEmpty) {
        bytes = await ZenoraApiClient.instance.downloadAvatarBytes(photo);
      }
      return _MessageAvatarData(displayName, bytes);
    } catch (error) {
      debugPrint('Zenora sender avatar load failed: $error');
      return const _MessageAvatarData('User', null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_MessageAvatarData>(
      future: _avatarFuture,
      builder: (context, snapshot) {
        final data = snapshot.data;
        return ProfileAvatarWidget(
          text: data?.displayName ?? 'User',
          imageMemory: data?.bytes,
          imageWidth: widget.size,
          imageHeight: widget.size,
          radius: widget.size / 2,
          fontSize: 12,
        );
      },
    );
  }
}

class _MessageAvatarData {
  const _MessageAvatarData(this.displayName, this.bytes);

  final String displayName;
  final Uint8List? bytes;
}
