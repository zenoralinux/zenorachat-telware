import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/services/zenora_local_media_variant_service.dart';
import 'package:telware_cross_platform/core/view/widget/profile_avatar_widget.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';

class MessageSenderAvatarWidget extends ConsumerStatefulWidget {
  const MessageSenderAvatarWidget({
    super.key,
    required this.userId,
    this.senderDisplayName,
    this.avatarUrl,
    this.avatarIdentity,
    this.size = 34,
  });

  final String userId;
  final String? senderDisplayName;
  final String? avatarUrl;
  final String? avatarIdentity;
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
    if (oldWidget.userId != widget.userId ||
        oldWidget.senderDisplayName != widget.senderDisplayName ||
        oldWidget.avatarUrl != widget.avatarUrl) {
      _avatarFuture = _loadAvatar();
    }
  }

  Future<_MessageAvatarData> _loadAvatar() async {
    try {
      final providedName = widget.senderDisplayName?.trim() ?? '';
      final providedPhoto = widget.avatarUrl?.trim() ?? '';
      final hasHydratedIdentity =
          providedName.isNotEmpty || providedPhoto.isNotEmpty;

      final user = !hasHydratedIdentity &&
              widget.userId.trim().isNotEmpty &&
              widget.userId.trim() != '0'
          ? await ref
              .read(chatsViewModelProvider.notifier)
              .getUser(widget.userId)
          : null;
      final name = <String>[
        user?.screenFirstName.trim() ?? '',
        user?.screenLastName.trim() ?? '',
      ].where((part) => part.isNotEmpty).join(' ').trim();
      final displayName = providedName.isNotEmpty
          ? providedName
          : name.isNotEmpty
              ? name
              : ((user?.username ?? '').trim().isNotEmpty
                  ? user!.username
                  : 'User');

      final photo = providedPhoto.isNotEmpty
          ? providedPhoto
          : user?.photo?.trim() ?? '';
      final Uint8List? bytes = photo.isNotEmpty
          ? await ZenoraLocalMediaVariantService.instance.loadAvatarBytes(
              photo,
              edge: (widget.size * 3).ceil().clamp(48, 256).toInt(),
            )
          : null;
      return _MessageAvatarData(displayName, bytes);
    } catch (error) {
      debugPrint('Zenora sender avatar load failed: $error');
      final providedName = widget.senderDisplayName?.trim() ?? '';
      return _MessageAvatarData(
        providedName.isNotEmpty ? providedName : 'User',
        null,
      );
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
          avatarIdentity: widget.avatarIdentity,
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
