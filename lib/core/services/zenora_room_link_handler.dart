import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';

class ZenoraRoomLinkTarget {
  final String? inviteToken;
  final int? roomId;
  final String? username;

  const ZenoraRoomLinkTarget.invite(this.inviteToken)
      : roomId = null,
        username = null;
  const ZenoraRoomLinkTarget.id(this.roomId)
      : inviteToken = null,
        username = null;
  const ZenoraRoomLinkTarget.username(this.username)
      : inviteToken = null,
        roomId = null;
}

/// Handles only links belonging to the configured Zenora web origin. All other
/// URLs remain under HighlightTextWidget's existing external-browser behavior.
class ZenoraRoomLinkHandler {
  static const String _chatRoute = '/chat';

  static ZenoraRoomLinkTarget? parseUri(
    Uri uri, {
    required String webBaseUrl,
  }) {
    final base = Uri.tryParse(webBaseUrl);
    if (base == null ||
        !base.hasAuthority ||
        !uri.hasAuthority ||
        uri.scheme != base.scheme ||
        uri.host.toLowerCase() != base.host.toLowerCase() ||
        uri.port != base.port) {
      return null;
    }

    final baseSegments = base.pathSegments.where((part) => part.isNotEmpty).toList();
    final pathSegments = uri.pathSegments.where((part) => part.isNotEmpty).toList();
    if (pathSegments.length < baseSegments.length) return null;
    for (var index = 0; index < baseSegments.length; index++) {
      if (pathSegments[index] != baseSegments[index]) return null;
    }

    final token = (uri.queryParameters['joinchat'] ?? '').trim();
    if (token.isNotEmpty) {
      return RegExp(r'^[a-f0-9]{48}$', caseSensitive: false).hasMatch(token)
          ? ZenoraRoomLinkTarget.invite(token)
          : null;
    }

    for (final key in const <String>[
      'room_id', 'group_id', 'channel_id', 'roomId', 'room',
    ]) {
      final value = (uri.queryParameters[key] ?? '').trim();
      final id = int.tryParse(value);
      if (id != null && id > 0) return ZenoraRoomLinkTarget.id(id);
      if (value.startsWith('@')) return _usernameTarget(value);
    }
    for (final key in const <String>[
      'username', 'room_username', 'room_chat_id', 'chat_id',
    ]) {
      final value = (uri.queryParameters[key] ?? '').trim();
      if (value.isNotEmpty) {
        final id = int.tryParse(value);
        if (id != null && id > 0) return ZenoraRoomLinkTarget.id(id);
        return _usernameTarget(value);
      }
    }

    final tail = pathSegments.skip(baseSegments.length).toList();
    if (tail.isEmpty) return null;
    if (tail.first.toLowerCase() == 'joinchat' && tail.length > 1) {
      final invite = tail[1].trim();
      return RegExp(r'^[a-f0-9]{48}$', caseSensitive: false).hasMatch(invite)
          ? ZenoraRoomLinkTarget.invite(invite)
          : null;
    }
    var candidate = tail.first;
    if (const <String>{'group', 'channel', 'room'}.contains(candidate.toLowerCase())) {
      if (tail.length < 2) return null;
      candidate = tail[1];
    }
    final id = int.tryParse(candidate);
    if (id != null && id > 0) return ZenoraRoomLinkTarget.id(id);
    return _usernameTarget(candidate);
  }

  static ZenoraRoomLinkTarget? _usernameTarget(String raw) {
    final username = raw.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();
    if (!RegExp(r'^[a-z][a-z0-9_]{3,31}$').hasMatch(username) ||
        username.endsWith('_')) {
      return null;
    }
    return ZenoraRoomLinkTarget.username(username);
  }

  static Future<bool> handleUri(BuildContext context, Uri uri) async {
    final target = parseUri(
      uri,
      webBaseUrl: ZenoraApiClient.instance.webBaseUrl,
    );
    if (target == null) return false;
    if (!context.mounted) return true;
    if (target.inviteToken != null) {
      await _openInvite(context, target.inviteToken!);
    } else {
      await _openPublicRoom(
        context,
        roomId: target.roomId,
        username: target.username,
      );
    }
    return true;
  }

  static Future<bool> openPublicUsername(
    BuildContext context,
    String username,
  ) async {
    final target = _usernameTarget(username);
    if (target == null) return false;
    await _openPublicRoom(context, username: target.username);
    return true;
  }

  static ProviderContainer _container(BuildContext context) =>
      ProviderScope.containerOf(context, listen: false);

  static int _int(dynamic value) =>
      int.tryParse((value ?? '').toString()) ?? 0;

  static bool _bool(dynamic value) =>
      value == true ||
      value.toString().trim() == '1' ||
      value.toString().trim().toLowerCase() == 'true';

  static Map<String, dynamic> _map(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  static void _showError(BuildContext context, Object error) {
    if (!context.mounted) return;
    final raw = error is ZenoraApiException ? error.message : error.toString();
    final label = switch (raw) {
      'ROOM_NOT_FOUND' || 'INVITE_NOT_FOUND' => 'This group or channel could not be found.',
      'INVITE_REVOKED' => 'This invitation has been revoked.',
      'INVITE_EXPIRED' => 'This invitation has expired.',
      'INVITE_LIMIT_REACHED' => 'This invitation has reached its usage limit.',
      'BANNED_FROM_ROOM' => 'You cannot join this group or channel.',
      'ROOM_BLOCKED' => 'This group or channel is currently unavailable.',
      'FORBIDDEN' || 'INVITE_REQUIRED' => 'You do not have permission to open this private room.',
      _ => 'Could not open this Zenora link. Please try again.',
    };
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(label)),
    );
  }

  static Future<void> _openPublicRoom(
    BuildContext context, {
    int? roomId,
    String? username,
  }) async {
    final container = _container(context);
    final client = ZenoraApiClient.instance;
    try {
      if (roomId == null) {
        if (username == null || username.isEmpty) return;
        final result = await client.searchPublicRoomByUsername(username: username);
        roomId = _int(result['id']);
      }
      if (roomId == null || roomId <= 0) {
        throw const ZenoraApiException('ROOM_ID_REQUIRED', 422);
      }

      final profile = await client.fetchRoomProfile(roomId: roomId);
      final type = (profile['type'] ?? '').toString().toLowerCase();
      if (!const <String>{'group', 'channel'}.contains(type)) {
        throw const ZenoraApiException('ROOM_NOT_FOUND', 404);
      }
      final isMember = _bool(profile['is_member']);
      final isOwner = _int(profile['owner_user_id']) > 0 &&
          _int(profile['owner_user_id']) ==
              _int(container.read(userProvider)?.id);
      if (!_bool(profile['is_banned']) && (isMember || isOwner)) {
        final memberChat = await _refreshMemberRoom(container, roomId);
        if (context.mounted) await context.push(_chatRoute, extra: memberChat);
        return;
      }
      if ((profile['visibility'] ?? 'private').toString().toLowerCase() != 'public') {
        throw const ZenoraApiException('ROOM_NOT_FOUND', 404);
      }
      if (_bool(profile['is_banned'])) {
        throw const ZenoraApiException('BANNED_FROM_ROOM', 403);
      }

      final rawAvatar = (profile['avatar_path'] ?? '').toString().trim();
      final photo = rawAvatar.isEmpty ? null : client.resolvePublicUrl(rawAvatar);
      final photoBytes = rawAvatar.isEmpty
          ? null
          : await client.downloadAvatarBytes(rawAvatar);
      final chat = ChatModel(
        id: roomId.toString(),
        title: (profile['name'] ?? '').toString(),
        userIds: <String>[],
        photo: photo,
        photoBytes: photoBytes,
        type: ChatType.getType(type),
        description: (profile['bio'] ?? '').toString(),
        messages: <MessageModel>[],
        memberCount: _int(profile['member_count']),
        isVerified: _bool(profile['is_verified']),
        messagingPermission: false,
        canSendMessages: false,
        isOwner: false,
      );
      final controller = container.read(chattingControllerProvider);
      controller.registerPublicRoomPreview(chat);
      try {
        if (context.mounted) {
          await context.push(_chatRoute, extra: <String, dynamic>{
            'chat': chat,
            'is_room_preview': true,
          });
        }
      } finally {
        controller.closePublicRoomPreview(roomId.toString());
      }
    } catch (error) {
      _showError(context, error);
    }
  }

  static Future<ChatModel> _refreshMemberRoom(
    ProviderContainer container,
    int roomId,
  ) async {
    final controller = container.read(chattingControllerProvider);
    final refreshed = await controller.refreshRoomsConfirmed();
    if (!refreshed) {
      throw const ZenoraApiException('ROOMS_REFRESH_FAILED', 502);
    }
    final chat = container.read(chatsViewModelProvider.notifier)
        .getChatById(roomId.toString());
    if (chat == null) {
      throw const ZenoraApiException('ROOM_MEMBERSHIP_CHAT_MISSING', 502);
    }
    return chat;
  }

  static Future<void> _openInvite(BuildContext context, String token) async {
    final container = _container(context);
    try {
      final room = await ZenoraApiClient.instance.resolveRoomInvite(token: token);
      if (!context.mounted) return;
      await _showInviteDialog(context, container, room, token);
    } catch (error) {
      _showError(context, error);
    }
  }

  static Future<void> _showInviteDialog(
    BuildContext context,
    ProviderContainer container,
    Map<String, dynamic> room,
    String token,
  ) async {
    final roomId = _int(room['id']);
    if (roomId <= 0) {
      throw const ZenoraApiException('ROOM_INVITE_RESOLVE_FAILED', 502);
    }
    final type = (room['type'] ?? '').toString().toLowerCase();
    final kind = type == 'channel' ? 'Channel' : 'Group';
    final alreadyMember = _bool(room['is_member']);
    final requiresApproval = _bool(room['requires_approval']);
    var joining = false;
    var requestSent = false;
    String? errorText;
    ChatModel? chatToOpen;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final actionLabel = requestSent
              ? 'Request sent'
              : alreadyMember
                  ? 'Open $kind'
                  : requiresApproval
                      ? 'Request to Join'
                      : 'Join $kind';
          return AlertDialog(
            backgroundColor: Palette.secondary,
            title: Row(
              children: [
                Icon(
                  type == 'channel' ? Icons.campaign_outlined : Icons.groups_outlined,
                  color: Palette.primary,
                ),
                const SizedBox(width: 10),
                Expanded(child: Text((room['name'] ?? kind).toString())),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(kind),
                if (_int(room['member_count']) > 0) ...[
                  const SizedBox(height: 4),
                  Text('${_int(room['member_count'])} members'),
                ],
                if ((room['bio'] ?? '').toString().trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text((room['bio'] ?? '').toString()),
                ],
                if (requiresApproval && !alreadyMember)
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: Text('A room administrator must approve your request.'),
                  ),
                if (requestSent)
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: Text('Your request has been sent and is waiting for an administrator.'),
                  ),
                if (errorText != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      errorText!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: joining ? null : () => Navigator.of(dialogContext).pop(),
                child: Text(requestSent ? 'Close' : 'Cancel'),
              ),
              FilledButton(
                onPressed: joining || requestSent
                    ? null
                    : () async {
                        setDialogState(() {
                          joining = true;
                          errorText = null;
                        });
                        try {
                          if (alreadyMember) {
                            chatToOpen = await _refreshMemberRoom(container, roomId);
                          } else {
                            final result = await ZenoraApiClient.instance.joinRoom(
                              roomId: roomId,
                              inviteToken: token,
                            );
                            if (result['join_request_pending'] == true) {
                              setDialogState(() {
                                requestSent = true;
                                joining = false;
                              });
                              return;
                            }
                            chatToOpen = await _refreshMemberRoom(container, roomId);
                          }
                          if (dialogContext.mounted) {
                            Navigator.of(dialogContext).pop();
                          }
                        } catch (error) {
                          setDialogState(() {
                            joining = false;
                            errorText = error is ZenoraApiException
                                ? error.message
                                : 'Could not complete the request.';
                          });
                        }
                      },
                child: joining
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(actionLabel),
              ),
            ],
          );
        },
      ),
    );
    if (chatToOpen != null && context.mounted) {
      await context.push(_chatRoute, extra: chatToOpen);
    }
  }
}

/// HomeScreen remains the visible page; this small host only forwards the
/// incoming HTTPS URL to the same in-app handler used by message hyperlinks.
class ZenoraRoomLinkHomeHost extends StatefulWidget {
  final Uri uri;
  final Widget child;

  const ZenoraRoomLinkHomeHost({
    super.key,
    required this.uri,
    required this.child,
  });

  @override
  State<ZenoraRoomLinkHomeHost> createState() => _ZenoraRoomLinkHomeHostState();
}

class _ZenoraRoomLinkHomeHostState extends State<ZenoraRoomLinkHomeHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(ZenoraRoomLinkHandler.handleUri(context, widget.uri));
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
