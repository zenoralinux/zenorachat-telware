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

  /// Removes punctuation that commonly follows a URL in a message sentence.
  /// The message itself is left untouched.
  static Uri? uriFromTappedLink(String raw) {
    final value = _stripTrailingLinkPunctuation(raw);
    if (value.isEmpty) return null;
    return Uri.tryParse(value);
  }

  static String _stripTrailingLinkPunctuation(String value) =>
      value.trim().replaceFirst(RegExp(r'[.,!?;:،؛؟)\]}]+$'), '');

  static bool isZenoraRoomLinkCandidate(
    Uri uri, {
    String? webBaseUrl,
  }) {
    final base = Uri.tryParse(webBaseUrl ?? ZenoraApiClient.instance.webBaseUrl);
    if (base == null ||
        !base.hasAuthority ||
        !uri.hasAuthority ||
        !const <String>{'http', 'https'}.contains(uri.scheme.toLowerCase())) {
      return false;
    }

    final baseHost = base.host.toLowerCase();
    final uriHost = uri.host.toLowerCase();
    final trustedHost = uriHost == baseHost ||
        (!baseHost.startsWith('www.') && uriHost == 'www.$baseHost');
    if (!trustedHost ||
        uri.scheme.toLowerCase() != base.scheme.toLowerCase() ||
        uri.port != base.port) {
      return false;
    }

    final baseSegments = base.pathSegments
        .where((part) => part.isNotEmpty)
        .map((part) => part.toLowerCase())
        .toList();
    final pathSegments = uri.pathSegments
        .where((part) => part.isNotEmpty)
        .toList();
    if (pathSegments.length < baseSegments.length) return false;
    for (var index = 0; index < baseSegments.length; index++) {
      if (pathSegments[index].toLowerCase() != baseSegments[index]) {
        return false;
      }
    }

    const roomQueryKeys = <String>{
      'joinchat',
      'room_id',
      'group_id',
      'channel_id',
      'roomid',
      'room',
      'username',
      'room_username',
      'room_chat_id',
      'chat_id',
    };
    if (uri.queryParameters.keys.any(
      (key) => roomQueryKeys.contains(key.toLowerCase()),
    )) {
      return true;
    }

    final tail = pathSegments.skip(baseSegments.length).toList();
    if (tail.isEmpty) return false;
    final first = tail.first.toLowerCase();
    return const <String>{'joinchat', 'group', 'channel', 'room'}
            .contains(first) ||
        first.startsWith('@');
  }

  static String _queryParameter(Uri uri, String key) {
    for (final entry in uri.queryParameters.entries) {
      if (entry.key.toLowerCase() == key.toLowerCase()) {
        return entry.value;
      }
    }
    return '';
  }

  static ZenoraRoomLinkTarget? parseUri(
    Uri uri, {
    required String webBaseUrl,
  }) {
    final base = Uri.tryParse(webBaseUrl);
    if (base == null ||
        !base.hasAuthority ||
        !uri.hasAuthority ||
        !const <String>{'http', 'https'}.contains(uri.scheme.toLowerCase())) {
      return null;
    }

    final baseHost = base.host.toLowerCase();
    final uriHost = uri.host.toLowerCase();
    final trustedHost = uriHost == baseHost ||
        (!baseHost.startsWith('www.') && uriHost == 'www.$baseHost');
    if (!trustedHost ||
        uri.scheme.toLowerCase() != base.scheme.toLowerCase() ||
        uri.port != base.port) {
      return null;
    }

    final baseSegments = base.pathSegments
        .where((part) => part.isNotEmpty)
        .map((part) => part.toLowerCase())
        .toList();
    final pathSegments = uri.pathSegments.where((part) => part.isNotEmpty).toList();
    if (pathSegments.length < baseSegments.length) return null;
    for (var index = 0; index < baseSegments.length; index++) {
      if (pathSegments[index].toLowerCase() != baseSegments[index]) return null;
    }

    final token = _stripTrailingLinkPunctuation(
      _queryParameter(uri, 'joinchat'),
    );
    if (token.isNotEmpty) {
      return RegExp(r'^[a-f0-9]{48}$', caseSensitive: false).hasMatch(token)
          ? ZenoraRoomLinkTarget.invite(token)
          : null;
    }

    for (final key in const <String>[
      'room_id', 'group_id', 'channel_id', 'roomId', 'room',
    ]) {
      final value = _queryParameter(uri, key).trim();
      final id = int.tryParse(value);
      if (id != null && id > 0) return ZenoraRoomLinkTarget.id(id);
      if (value.startsWith('@')) return _usernameTarget(value);
    }
    for (final key in const <String>[
      'username', 'room_username', 'room_chat_id', 'chat_id',
    ]) {
      final value = _queryParameter(uri, key).trim();
      if (value.isNotEmpty) {
        final id = int.tryParse(value);
        if (id != null && id > 0) return ZenoraRoomLinkTarget.id(id);
        return _usernameTarget(value);
      }
    }

    final tail = pathSegments.skip(baseSegments.length).toList();
    if (tail.isEmpty) return null;
    if (tail.first.toLowerCase() == 'joinchat' && tail.length > 1) {
      final invite = _stripTrailingLinkPunctuation(tail[1]);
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

  /// Extracts the numeric user identity from a Telegram-style encoded mention.
  /// Parsing uses delimiters instead of a broad regex so malformed text is inert.
  static int? userIdFromMentionToken(String raw) {
    final token = raw.trim();
    if (!token.startsWith('@[') || !token.endsWith(')')) return null;
    final separator = token.lastIndexOf('](');
    if (separator <= 1 || separator + 2 >= token.length - 1) return null;
    final rawId = token.substring(separator + 2, token.length - 1);
    if (!RegExp(r'^[1-9][0-9]*  static ProviderContainer _container(BuildContext context) =>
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
      'DM_ROOM_REFRESH_FAILED' || 'DM_ROOM_NOT_IN_REFRESHED_CHAT_LIST' || 'DM_OPEN_FAILED' =>
        'Could not open this private chat. Please try again.',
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
        final memberChat = await _refreshMemberRoom(
          container,
          roomId,
          profile: profile,
        );
        // A room confirmed by the profile endpoint opens immediately. The
        // full chat list refresh is useful, but is no longer a prerequisite.
        unawaited(container.read(chattingControllerProvider).refreshRoomsConfirmed());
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
    int roomId, {
    Map<String, dynamic>? profile,
  }) async {
    final chats = container.read(chatsViewModelProvider.notifier);
    final cached = chats.getChatById(roomId.toString());
    if (cached != null) return cached;

    final resolvedProfile =
        profile ?? await ZenoraApiClient.instance.fetchRoomProfile(roomId: roomId);
    final type = (resolvedProfile['type'] ?? '').toString().toLowerCase();
    if (!const <String>{'group', 'channel'}.contains(type) ||
        (!_bool(resolvedProfile['is_member']) &&
            !_bool(resolvedProfile['can_manage']))) {
      throw const ZenoraApiException('ROOM_MEMBERSHIP_NOT_CONFIRMED', 403);
    }

    final currentUserId = _int(container.read(userProvider)?.id);
    final isOwner = _int(resolvedProfile['owner_user_id']) > 0 &&
        _int(resolvedProfile['owner_user_id']) == currentUserId;
    final canManage = _bool(resolvedProfile['can_manage']) || isOwner;
    final permissions = _map(resolvedProfile['chat_permissions']);
    final allowMessages = permissions.containsKey('allow_messages')
        ? _bool(permissions['allow_messages'])
        : true;
    final rawAvatar = (resolvedProfile['avatar_path'] ?? '').toString().trim();
    final client = ZenoraApiClient.instance;
    final photo = rawAvatar.isEmpty ? null : client.resolvePublicUrl(rawAvatar);
    final photoBytes = rawAvatar.isEmpty
        ? null
        : await client.downloadAvatarBytes(rawAvatar);

    return ChatModel(
      id: roomId.toString(),
      title: (resolvedProfile['name'] ?? '').toString(),
      userIds: <String>[],
      photo: photo,
      photoBytes: photoBytes,
      type: ChatType.getType(type),
      description: (resolvedProfile['bio'] ?? '').toString(),
      messages: <MessageModel>[],
      memberCount: _int(resolvedProfile['member_count']),
      isVerified: _bool(resolvedProfile['is_verified']),
      messagingPermission: allowMessages,
      canSendMessages: type == 'channel' ? canManage : (allowMessages || canManage),
      isOwner: isOwner,
    );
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

    // The invite resolver marks existing members and room managers. Confirm
    // this with the room profile and go straight to the native chat.
    if (alreadyMember) {
      final profile =
          await ZenoraApiClient.instance.fetchRoomProfile(roomId: roomId);
      if (_bool(profile['is_banned'])) {
        throw const ZenoraApiException('BANNED_FROM_ROOM', 403);
      }
      final memberChat = await _refreshMemberRoom(
        container,
        roomId,
        profile: profile,
      );
      unawaited(container.read(chattingControllerProvider).refreshRoomsConfirmed());
      if (context.mounted) await context.push(_chatRoute, extra: memberChat);
      return;
    }

    var joining = false;
    var requestSent = false;
    String? errorText;
    ChatModel? chatToOpen;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final actionLabel = requiresApproval ? 'Request to Join' : 'Join $kind';
          return Dialog(
            backgroundColor: Palette.secondary,
            surfaceTintColor: Colors.transparent,
            elevation: 12,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 28,
              vertical: 24,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: Palette.primary.withAlpha(26),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            type == 'channel'
                                ? Icons.campaign_outlined
                                : Icons.groups_outlined,
                            color: Palette.primary,
                            size: 23,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (room['name'] ?? kind).toString(),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Palette.primaryText,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  height: 1.2,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                kind +
                                    (_int(room['member_count']) > 0
                                        ? ' · ${_int(room['member_count'])} members'
                                        : ''),
                                style: const TextStyle(
                                  color: Palette.accentText,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if ((room['bio'] ?? '').toString().trim().isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        (room['bio'] ?? '').toString(),
                        style: const TextStyle(
                          color: Palette.primaryText,
                          fontSize: 14,
                          height: 1.45,
                        ),
                      ),
                    ],
                    if (requiresApproval) ...[
                      const SizedBox(height: 16),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Palette.trinary,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              color: Palette.accentText,
                              size: 18,
                            ),
                            SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                'A room administrator must approve your request.',
                                style: TextStyle(
                                  color: Palette.accentText,
                                  fontSize: 13,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (requestSent) ...[
                      const SizedBox(height: 16),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Palette.valid.withAlpha(18),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: Palette.valid.withAlpha(70),
                          ),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.check_circle_outline_rounded,
                              color: Palette.valid,
                              size: 18,
                            ),
                            SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                'Your request has been sent and is waiting for an administrator.',
                                style: TextStyle(
                                  color: Palette.primaryText,
                                  fontSize: 13,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (errorText != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        errorText!,
                        style: const TextStyle(
                          color: Palette.error,
                          fontSize: 13,
                        ),
                      ),
                    ],
                    const SizedBox(height: 22),
                    Row(
                      children: [
                        Expanded(
                          child: TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: Palette.accentText,
                              minimumSize: const Size.fromHeight(46),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: joining
                                ? null
                                : () => Navigator.of(dialogContext).pop(),
                            child: Text(requestSent ? 'Close' : 'Cancel'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: Palette.primary,
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: Palette.quaternary,
                              disabledForegroundColor: Palette.accentText,
                              elevation: 0,
                              minimumSize: const Size.fromHeight(46),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: joining || requestSent
                                ? null
                                : () async {
                                    setDialogState(() {
                                      joining = true;
                                      errorText = null;
                                    });
                                    try {
                                      final result =
                                          await ZenoraApiClient.instance.joinRoom(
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
                                      final profile =
                                          await ZenoraApiClient.instance.fetchRoomProfile(
                                        roomId: roomId,
                                      );
                                      chatToOpen = await _refreshMemberRoom(
                                        container,
                                        roomId,
                                        profile: profile,
                                      );
                                      unawaited(
                                        container
                                            .read(chattingControllerProvider)
                                            .refreshRoomsConfirmed(),
                                      );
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
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Text(requestSent ? 'Request sent' : actionLabel),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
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
).hasMatch(rawId)) return null;
    return int.tryParse(rawId);
  }

  static Future<void> _openPrivateUser(
    BuildContext context, {
    required int userId,
  }) async {
    final container = _container(context);
    try {
      final result = await ZenoraApiClient.instance.openDirectMessage(
        otherUserId: userId,
      );
      final roomId = _int(result['room_id']);
      if (roomId <= 0) {
        throw const ZenoraApiException('DM_OPEN_FAILED', 502);
      }
      final controller = container.read(chattingControllerProvider);
      final refreshed = await controller.refreshRoomsConfirmed();
      if (!refreshed) {
        throw const ZenoraApiException('DM_ROOM_REFRESH_FAILED', 502);
      }
      if (!context.mounted) return;
      final chat = container
          .read(chatsViewModelProvider.notifier)
          .getChatById(roomId.toString());
      if (chat == null) {
        throw const ZenoraApiException('DM_ROOM_NOT_IN_REFRESHED_CHAT_LIST', 502);
      }
      await context.push(_chatRoute, extra: chat);
    } catch (error) {
      _showError(context, error);
    }
  }

  static Future<bool> openPrivateUserById(
    BuildContext context,
    String rawUserId,
  ) async {
    final userId = int.tryParse(rawUserId.trim()) ?? 0;
    if (userId <= 0) return false;
    await _openPrivateUser(context, userId: userId);
    return true;
  }

  /// Resolve a username to a privacy-visible person first, then fall back to
  /// the existing group/channel route without allowing partial-match routing.
  static Future<bool> openPublicUsername(
    BuildContext context,
    String username,
  ) async {
    final target = _usernameTarget(username);
    if (target == null) return false;
    try {
      final user = await ZenoraApiClient.instance.searchUserByUsername(
        username: target.username!,
      );
      final userId = _int(user['id']);
      if (userId > 0) {
        await _openPrivateUser(context, userId: userId);
        return true;
      }
    } on ZenoraApiException catch (error) {
      if (error.message != 'USER_NOT_FOUND') {
        _showError(context, error);
        return true;
      }
    } catch (error) {
      _showError(context, error);
      return true;
    }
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
        final memberChat = await _refreshMemberRoom(
          container,
          roomId,
          profile: profile,
        );
        // A room confirmed by the profile endpoint opens immediately. The
        // full chat list refresh is useful, but is no longer a prerequisite.
        unawaited(container.read(chattingControllerProvider).refreshRoomsConfirmed());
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
    int roomId, {
    Map<String, dynamic>? profile,
  }) async {
    final chats = container.read(chatsViewModelProvider.notifier);
    final cached = chats.getChatById(roomId.toString());
    if (cached != null) return cached;

    final resolvedProfile =
        profile ?? await ZenoraApiClient.instance.fetchRoomProfile(roomId: roomId);
    final type = (resolvedProfile['type'] ?? '').toString().toLowerCase();
    if (!const <String>{'group', 'channel'}.contains(type) ||
        (!_bool(resolvedProfile['is_member']) &&
            !_bool(resolvedProfile['can_manage']))) {
      throw const ZenoraApiException('ROOM_MEMBERSHIP_NOT_CONFIRMED', 403);
    }

    final currentUserId = _int(container.read(userProvider)?.id);
    final isOwner = _int(resolvedProfile['owner_user_id']) > 0 &&
        _int(resolvedProfile['owner_user_id']) == currentUserId;
    final canManage = _bool(resolvedProfile['can_manage']) || isOwner;
    final permissions = _map(resolvedProfile['chat_permissions']);
    final allowMessages = permissions.containsKey('allow_messages')
        ? _bool(permissions['allow_messages'])
        : true;
    final rawAvatar = (resolvedProfile['avatar_path'] ?? '').toString().trim();
    final client = ZenoraApiClient.instance;
    final photo = rawAvatar.isEmpty ? null : client.resolvePublicUrl(rawAvatar);
    final photoBytes = rawAvatar.isEmpty
        ? null
        : await client.downloadAvatarBytes(rawAvatar);

    return ChatModel(
      id: roomId.toString(),
      title: (resolvedProfile['name'] ?? '').toString(),
      userIds: <String>[],
      photo: photo,
      photoBytes: photoBytes,
      type: ChatType.getType(type),
      description: (resolvedProfile['bio'] ?? '').toString(),
      messages: <MessageModel>[],
      memberCount: _int(resolvedProfile['member_count']),
      isVerified: _bool(resolvedProfile['is_verified']),
      messagingPermission: allowMessages,
      canSendMessages: type == 'channel' ? canManage : (allowMessages || canManage),
      isOwner: isOwner,
    );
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

    // The invite resolver marks existing members and room managers. Confirm
    // this with the room profile and go straight to the native chat.
    if (alreadyMember) {
      final profile =
          await ZenoraApiClient.instance.fetchRoomProfile(roomId: roomId);
      if (_bool(profile['is_banned'])) {
        throw const ZenoraApiException('BANNED_FROM_ROOM', 403);
      }
      final memberChat = await _refreshMemberRoom(
        container,
        roomId,
        profile: profile,
      );
      unawaited(container.read(chattingControllerProvider).refreshRoomsConfirmed());
      if (context.mounted) await context.push(_chatRoute, extra: memberChat);
      return;
    }

    var joining = false;
    var requestSent = false;
    String? errorText;
    ChatModel? chatToOpen;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final actionLabel = requiresApproval ? 'Request to Join' : 'Join $kind';
          return Dialog(
            backgroundColor: Palette.secondary,
            surfaceTintColor: Colors.transparent,
            elevation: 12,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 28,
              vertical: 24,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: Palette.primary.withAlpha(26),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            type == 'channel'
                                ? Icons.campaign_outlined
                                : Icons.groups_outlined,
                            color: Palette.primary,
                            size: 23,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (room['name'] ?? kind).toString(),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Palette.primaryText,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  height: 1.2,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                kind +
                                    (_int(room['member_count']) > 0
                                        ? ' · ${_int(room['member_count'])} members'
                                        : ''),
                                style: const TextStyle(
                                  color: Palette.accentText,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if ((room['bio'] ?? '').toString().trim().isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        (room['bio'] ?? '').toString(),
                        style: const TextStyle(
                          color: Palette.primaryText,
                          fontSize: 14,
                          height: 1.45,
                        ),
                      ),
                    ],
                    if (requiresApproval) ...[
                      const SizedBox(height: 16),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Palette.trinary,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              color: Palette.accentText,
                              size: 18,
                            ),
                            SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                'A room administrator must approve your request.',
                                style: TextStyle(
                                  color: Palette.accentText,
                                  fontSize: 13,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (requestSent) ...[
                      const SizedBox(height: 16),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Palette.valid.withAlpha(18),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: Palette.valid.withAlpha(70),
                          ),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.check_circle_outline_rounded,
                              color: Palette.valid,
                              size: 18,
                            ),
                            SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                'Your request has been sent and is waiting for an administrator.',
                                style: TextStyle(
                                  color: Palette.primaryText,
                                  fontSize: 13,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (errorText != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        errorText!,
                        style: const TextStyle(
                          color: Palette.error,
                          fontSize: 13,
                        ),
                      ),
                    ],
                    const SizedBox(height: 22),
                    Row(
                      children: [
                        Expanded(
                          child: TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: Palette.accentText,
                              minimumSize: const Size.fromHeight(46),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: joining
                                ? null
                                : () => Navigator.of(dialogContext).pop(),
                            child: Text(requestSent ? 'Close' : 'Cancel'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: Palette.primary,
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: Palette.quaternary,
                              disabledForegroundColor: Palette.accentText,
                              elevation: 0,
                              minimumSize: const Size.fromHeight(46),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: joining || requestSent
                                ? null
                                : () async {
                                    setDialogState(() {
                                      joining = true;
                                      errorText = null;
                                    });
                                    try {
                                      final result =
                                          await ZenoraApiClient.instance.joinRoom(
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
                                      final profile =
                                          await ZenoraApiClient.instance.fetchRoomProfile(
                                        roomId: roomId,
                                      );
                                      chatToOpen = await _refreshMemberRoom(
                                        container,
                                        roomId,
                                        profile: profile,
                                      );
                                      unawaited(
                                        container
                                            .read(chattingControllerProvider)
                                            .refreshRoomsConfirmed(),
                                      );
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
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Text(requestSent ? 'Request sent' : actionLabel),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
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
