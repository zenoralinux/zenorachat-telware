import 'dart:convert';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';

import 'package:telware_cross_platform/features/chat/classes/message_content.dart';

part 'message_model.g.dart';

class MessageReactionAvatar {
  final int userId;
  final String url;

  const MessageReactionAvatar({required this.userId, required this.url});

  factory MessageReactionAvatar.fromMap(Map<String, dynamic> map) {
    return MessageReactionAvatar(
      userId: _reactionInt(map['user_id'] ?? map['userId']),
      url: (map['url'] ?? map['avatar_url'] ?? '').toString().trim(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MessageReactionAvatar &&
      other.userId == userId &&
      other.url == url;

  @override
  int get hashCode => Object.hash(userId, url);
}

class MessageReaction {
  final String emoji;
  final int count;
  final bool reacted;
  final List<MessageReactionAvatar> avatars;

  const MessageReaction({
    required this.emoji,
    required this.count,
    this.reacted = false,
    this.avatars = const <MessageReactionAvatar>[],
  });

  factory MessageReaction.fromMap(Map<String, dynamic> map) {
    final rawAvatars = map['avatars'];
    final seenAvatarIds = <int>{};
    final avatars = rawAvatars is List
        ? rawAvatars
            .whereType<Map>()
            .map((value) => MessageReactionAvatar.fromMap(
                  value.map((key, item) => MapEntry(key.toString(), item)),
                ))
            .where((avatar) =>
                avatar.userId > 0 &&
                avatar.url.isNotEmpty &&
                seenAvatarIds.add(avatar.userId))
            .take(3)
            .toList(growable: false)
        : const <MessageReactionAvatar>[];
    return MessageReaction(
      emoji: (map['emoji'] ?? '').toString().trim(),
      count: _reactionInt(map['count']),
      reacted: _reactionBool(map['reacted']),
      avatars: avatars,
    );
  }

  MessageReaction copyWith({int? count, bool? reacted}) => MessageReaction(
        emoji: emoji,
        count: count ?? this.count,
        reacted: reacted ?? this.reacted,
        avatars: avatars,
      );

  /// Uses a deterministic order so equal-count reactions do not jump around
  /// between server refreshes. The current user's selected reaction wins ties,
  /// then the emoji code-point order is the final stable tie-breaker.
  static int compareForDisplay(MessageReaction a, MessageReaction b) {
    final byCount = b.count.compareTo(a.count);
    if (byCount != 0) return byCount;
    if (a.reacted != b.reacted) return a.reacted ? -1 : 1;
    return a.emoji.compareTo(b.emoji);
  }

  static List<MessageReaction> sortedForDisplay(
    Iterable<MessageReaction> reactions,
  ) {
    final sorted = reactions.toList(growable: true)
      ..sort(compareForDisplay);
    return List<MessageReaction>.unmodifiable(sorted);
  }

  /// Mirrors Zenora Web's one-reaction-per-user toggle semantics.
  static List<MessageReaction> optimisticToggle(
    List<MessageReaction> current,
    String emoji,
  ) {
    final targetEmoji = emoji.trim();
    if (targetEmoji.isEmpty) return current;
    final next = List<MessageReaction>.from(current);
    final currentIndex = next.indexWhere((reaction) => reaction.reacted);
    final currentEmoji =
        currentIndex >= 0 ? next[currentIndex].emoji : '';

    if (currentEmoji == targetEmoji) {
      final currentReaction = next[currentIndex];
      final nextCount = currentReaction.count - 1;
      if (nextCount <= 0) {
        next.removeAt(currentIndex);
      } else {
        next[currentIndex] =
            currentReaction.copyWith(count: nextCount, reacted: false);
      }
    } else {
      if (currentIndex >= 0) {
        final currentReaction = next[currentIndex];
        final nextCount = currentReaction.count - 1;
        if (nextCount <= 0) {
          next.removeAt(currentIndex);
        } else {
          next[currentIndex] =
              currentReaction.copyWith(count: nextCount, reacted: false);
        }
      }
      final targetIndex =
          next.indexWhere((reaction) => reaction.emoji == targetEmoji);
      if (targetIndex >= 0) {
        next[targetIndex] = next[targetIndex].copyWith(
          count: next[targetIndex].count + 1,
          reacted: true,
        );
      } else {
        next.add(MessageReaction(
          emoji: targetEmoji,
          count: 1,
          reacted: true,
        ));
      }
    }

    next.removeWhere((reaction) => reaction.count <= 0 || reaction.emoji.isEmpty);
    return sortedForDisplay(next);
  }

  @override
  bool operator ==(Object other) =>
      other is MessageReaction &&
      other.emoji == emoji &&
      other.count == count &&
      other.reacted == reacted &&
      listEquals(other.avatars, avatars);

  @override
  int get hashCode => Object.hash(emoji, count, reacted, Object.hashAll(avatars));
}

int _reactionInt(dynamic value) {
  if (value is num) return value.toInt();
  return int.tryParse((value ?? '').toString().trim()) ?? 0;
}

bool _reactionBool(dynamic value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  final normalized = (value ?? '').toString().trim().toLowerCase();
  return normalized == '1' || normalized == 'true' || normalized == 'yes';
}

/// Server-provided identity of the original author or channel behind a forward.
/// Forward metadata is transient and is rehydrated from messages_fetch.php.
class ForwardOrigin {
  final String type;
  final int id;
  final int userId;
  final int roomId;
  final String name;
  final String username;
  final String avatarPath;
  final bool isVerified;
  final bool canOpen;

  const ForwardOrigin({
    this.type = 'user',
    this.id = 0,
    this.userId = 0,
    this.roomId = 0,
    this.name = '',
    this.username = '',
    this.avatarPath = '',
    this.isVerified = false,
    this.canOpen = false,
  });

  factory ForwardOrigin.fromMap(Map<String, dynamic> map) {
    return ForwardOrigin(
      type: (map['type'] ?? 'user').toString().trim().toLowerCase(),
      id: _reactionInt(map['id']),
      userId: _reactionInt(map['user_id'] ?? map['userId']),
      roomId: _reactionInt(map['room_id'] ?? map['roomId']),
      name: (map['name'] ?? '').toString().trim(),
      username: (map['username'] ?? '').toString().trim(),
      avatarPath: (map['avatar_path'] ?? map['avatarPath'] ?? '').toString().trim(),
      isVerified: _reactionBool(map['is_verified'] ?? map['isVerified']),
      canOpen: _reactionBool(map['can_open'] ?? map['canOpen']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ForwardOrigin &&
      other.type == type &&
      other.id == id &&
      other.userId == userId &&
      other.roomId == roomId &&
      other.name == name &&
      other.username == username &&
      other.avatarPath == avatarPath &&
      other.isVerified == isVerified &&
      other.canOpen == canOpen;

  @override
  int get hashCode => Object.hash(
        type,
        id,
        userId,
        roomId,
        name,
        username,
        avatarPath,
        isVerified,
        canOpen,
      );
}

@HiveType(typeId: 6)
class MessageModel {
  @HiveField(0)
  final String senderId;
  @HiveField(1)
  final MessageType messageType;
  @HiveField(2)
  final MessageContentType messageContentType;
  @HiveField(3)
  final MessageContent? content;
  @HiveField(4)
  final DateTime? autoDeleteTimestamp;
  @HiveField(5)
  final DateTime timestamp;
  @HiveField(6)
  String? id;
  @HiveField(7)
  final Map<String, MessageState> userStates; // userID -> state of the message
  @HiveField(8)
  final bool isPinned;
  @HiveField(9)
  final String? parentMessage;
  @HiveField(10)
  final String localId;
  @HiveField(11)
  final bool isForward;
  @HiveField(12)
  final bool isAnnouncement;
  @HiveField(13)
  List<String> threadMessages;
  @HiveField(14)
  final bool isEdited;
  @HiveField(15)
  final bool isAppropriate;
  @HiveField(16)
  final int editVersion;
  @HiveField(17)
  final bool editPending;
  @HiveField(18)
  final String? editOperationId;
  @HiveField(19)
  final String? editOriginalText;
  @HiveField(20)
  final int readByCount;
  @HiveField(21)
  final bool isReadBySomeone;
  @HiveField(22)
  final int viewCount;

  /// Server-hydrated reaction aggregates are transient and are intentionally
  /// not added to the legacy Hive schema. They refresh from messages_fetch.php.
  final List<MessageReaction> reactions;
  final bool reactionIdentitiesHidden;

  /// True only when the latest server row actually contained a reaction
  /// snapshot. Update-only rows that omit the key must not clear live state.
  /// This marker is transient too; a cold start obtains a fresh snapshot.
  final bool reactionSnapshotAvailable;

  /// Hydrated identity from global search or a channel-to-group mirror. These
  /// values are cached by Hive for stable offline sender rendering and remain
  /// outside the network message JSON contract.
  @HiveField(23)
  final String? searchSenderDisplayName;
  @HiveField(24)
  final String? searchSenderUsername;
  @HiveField(25)
  final String? searchSenderAvatarUrl;
  @HiveField(26)
  final String? searchSenderType;
  @HiveField(27)
  final String? searchSenderRoomId;

  /// A linked-channel mirror renders as the channel, not the original poster.
  @HiveField(28, defaultValue: false)
  final bool isChannelGroupMirror;

  /// A room-list row is a preview, not authoritative message history.
  @HiveField(29, defaultValue: false)
  final bool isPreviewOnly;

  /// Forward-origin label and total media count are transient chat-list metadata.
  /// They deliberately stay outside the persisted Hive schema and message JSON.
  final int channelCommentsCount;
  final int channelCommentsGroupRoomId;
  final int channelCommentsRootMessageId;
  final List<Map<String, dynamic>> channelCommentParticipants;

  final String? forwardedFromName;
  final int mediaAttachmentCount;

  /// Canonical source message and source room identifiers from the Web API.
  /// These fields stay outside Hive and are hydrated from messages_fetch.php.
  final int forwardedFromMessageId;
  final int forwardedFromSourceRoomId;
  final String forwardedFromSourceRoomType;
  final String? forwardContent;
  final ForwardOrigin? forwardOrigin;

  /// Server-hydrated snapshot for the parent of this message. It is transient:
  /// message history refreshes this preview and the legacy Hive schema is unchanged.
  final Map<String, dynamic>? replyPreview;

//<editor-fold desc="Data Methods">
  MessageModel({
    this.autoDeleteTimestamp,
    required this.senderId,
    required this.messageType,
    required this.messageContentType,
    this.content,
    required this.timestamp,
    this.id,
    required this.userStates,
    this.parentMessage,
    this.localId = '',
    this.isPinned = false,
    this.isEdited = false,
    this.isForward = false,
    this.isAnnouncement = false,
    this.isAppropriate = true,
    this.editVersion = 1,
    this.editPending = false,
    this.editOperationId,
    this.editOriginalText,
    this.readByCount = 0,
    this.isReadBySomeone = false,
    this.viewCount = 0,
    this.reactions = const <MessageReaction>[],
    this.reactionIdentitiesHidden = false,
    this.reactionSnapshotAvailable = false,
    this.searchSenderDisplayName,
    this.searchSenderUsername,
    this.searchSenderAvatarUrl,
    this.searchSenderType,
    this.searchSenderRoomId,
    this.isChannelGroupMirror = false,
    this.isPreviewOnly = false,
    this.channelCommentsCount = 0,
    this.channelCommentsGroupRoomId = 0,
    this.channelCommentsRootMessageId = 0,
    this.channelCommentParticipants = const <Map<String, dynamic>>[],
    this.forwardedFromName,
    this.mediaAttachmentCount = 0,
    this.forwardedFromMessageId = 0,
    this.forwardedFromSourceRoomId = 0,
    this.forwardedFromSourceRoomType = '',
    this.forwardContent,
    this.forwardOrigin,
    this.replyPreview,
    List<String>? threadMessages,
  }) : threadMessages = threadMessages ?? [];

  void updateUserState(String userId, MessageState state) {
    userStates[userId] = state;
  }

  bool isReadByAll() {
    // An empty state map is not evidence that anybody has read a message.
    return userStates.isNotEmpty &&
        userStates.values.every((state) => state == MessageState.read);
  }

  bool get hasReadReceipt =>
      isReadBySomeone ||
      userStates.values.any((state) => state == MessageState.read);

  @override
  bool operator ==(covariant MessageModel other) {
    if (identical(this, other)) return true;

    return other.messageType == messageType &&
        other.messageContentType == messageContentType &&
        other.parentMessage == parentMessage &&
        other.senderId == senderId &&
        const DeepCollectionEquality().equals(other.content?.toJson(), content?.toJson()) &&
        other.timestamp == timestamp &&
        other.autoDeleteTimestamp == autoDeleteTimestamp &&
        other.id == id &&
        const DeepCollectionEquality().equals(other.threadMessages, threadMessages) &&
        other.isAnnouncement == isAnnouncement &&
        other.isPinned == isPinned &&
        other.localId == localId &&
        other.isForward == isForward &&
        other.isEdited == isEdited &&
        other.isAppropriate == isAppropriate &&
        other.editVersion == editVersion &&
        other.editPending == editPending &&
        other.editOperationId == editOperationId &&
        other.editOriginalText == editOriginalText &&
        const DeepCollectionEquality().equals(other.userStates, userStates) &&
        other.readByCount == readByCount &&
        other.isReadBySomeone == isReadBySomeone &&
        other.viewCount == viewCount &&
        other.reactionIdentitiesHidden == reactionIdentitiesHidden &&
        other.reactionSnapshotAvailable == reactionSnapshotAvailable &&
        other.searchSenderDisplayName == searchSenderDisplayName &&
        other.searchSenderUsername == searchSenderUsername &&
        other.searchSenderAvatarUrl == searchSenderAvatarUrl &&
        other.searchSenderType == searchSenderType &&
        other.searchSenderRoomId == searchSenderRoomId &&
        other.isChannelGroupMirror == isChannelGroupMirror &&
        other.isPreviewOnly == isPreviewOnly &&
        other.channelCommentsCount == channelCommentsCount &&
        other.channelCommentsGroupRoomId == channelCommentsGroupRoomId &&
        other.channelCommentsRootMessageId == channelCommentsRootMessageId &&
        const DeepCollectionEquality().equals(other.channelCommentParticipants, channelCommentParticipants) &&
        other.forwardedFromName == forwardedFromName &&
        other.mediaAttachmentCount == mediaAttachmentCount &&
        other.forwardedFromMessageId == forwardedFromMessageId &&
        other.forwardedFromSourceRoomId == forwardedFromSourceRoomId &&
        other.forwardedFromSourceRoomType == forwardedFromSourceRoomType &&
        other.forwardContent == forwardContent &&
        other.forwardOrigin == forwardOrigin &&
        const DeepCollectionEquality().equals(other.replyPreview, replyPreview) &&
        listEquals(other.reactions, reactions);
  }

  @override
  int get hashCode {
    return messageType.hashCode ^
        messageContentType.hashCode ^
        autoDeleteTimestamp.hashCode ^
        senderId.hashCode ^
        const DeepCollectionEquality().hash(content?.toJson()) ^
        timestamp.hashCode ^
        id.hashCode ^
        isAnnouncement.hashCode ^
        isPinned.hashCode ^
        parentMessage.hashCode ^
        isEdited.hashCode ^
        const DeepCollectionEquality().hash(threadMessages) ^
        isForward.hashCode ^
        localId.hashCode ^
        isAppropriate.hashCode ^
        editVersion.hashCode ^
        editPending.hashCode ^
        editOperationId.hashCode ^
        editOriginalText.hashCode ^
        const DeepCollectionEquality().hash(userStates) ^
        readByCount.hashCode ^
        isReadBySomeone.hashCode ^
        viewCount.hashCode ^
        Object.hashAll(reactions) ^
        reactionIdentitiesHidden.hashCode ^
        reactionSnapshotAvailable.hashCode ^
        searchSenderDisplayName.hashCode ^
        searchSenderUsername.hashCode ^
        searchSenderAvatarUrl.hashCode ^
        searchSenderType.hashCode ^
        searchSenderRoomId.hashCode ^
        isChannelGroupMirror.hashCode ^
        isPreviewOnly.hashCode ^
        channelCommentsCount.hashCode ^
        channelCommentsGroupRoomId.hashCode ^
        channelCommentsRootMessageId.hashCode ^
        const DeepCollectionEquality().hash(channelCommentParticipants) ^
        forwardedFromName.hashCode ^
        mediaAttachmentCount.hashCode ^
        forwardedFromMessageId.hashCode ^
        forwardedFromSourceRoomId.hashCode ^
        forwardedFromSourceRoomType.hashCode ^
        forwardContent.hashCode ^
        forwardOrigin.hashCode ^
        const DeepCollectionEquality().hash(replyPreview);
  }

  @override
  String toString() {
    return ('MessageModel(\n'
        'senderId: $senderId,\n'
        'content: $content,\n'
        'timestamp: $timestamp,\n'
        'autoDeleteTimestamp: $autoDeleteTimestamp,\n'
        'id: $id,\n'
        'userStates: $userStates,\n'
        'messageType: ${messageType.name},\n'
        'messageContentType: ${messageContentType.name},\n'
        'localId: $localId\n'
        'isAnnouncement: $isAnnouncement\n'
        'isForward: $isForward\n'
        'isPinned: $isPinned\n'
        'isEdited: $isEdited\n'
        'threadMessages: $threadMessages\n'
        'isAppropriate: $isAppropriate\n'
        'parentMessage: $parentMessage\n'
        ')');
  }

  MessageModel copyWith({
    String? senderId,
    MessageContent? content,
    DateTime? timestamp,
    DateTime? autoDeleteTimestamp,
    String? id,
    String? photo,
    Uint8List? photoBytes,
    Map<String, MessageState>? userStates,
    MessageType? messageType,
    MessageContentType? messageContentType,
    String? localId,
    bool? isForward,
    bool? isPinned,
    bool? isAnnouncement,
    bool? isEdited,
    bool? isAppropriate,
    String? parentMessage,
    List<String>? threadMessages,
    int? editVersion,
    bool? editPending,
    String? editOperationId,
    String? editOriginalText,
    int? readByCount,
    bool? isReadBySomeone,
    int? viewCount,
    List<MessageReaction>? reactions,
    bool? reactionIdentitiesHidden,
    bool? reactionSnapshotAvailable,
    String? searchSenderDisplayName,
    String? searchSenderUsername,
    String? searchSenderAvatarUrl,
    String? searchSenderType,
    String? searchSenderRoomId,
    bool? isChannelGroupMirror,
    bool? isPreviewOnly,
    int? channelCommentsCount,
    int? channelCommentsGroupRoomId,
    int? channelCommentsRootMessageId,
    List<Map<String, dynamic>>? channelCommentParticipants,
    String? forwardedFromName,
    int? mediaAttachmentCount,
    int? forwardedFromMessageId,
    int? forwardedFromSourceRoomId,
    String? forwardedFromSourceRoomType,
    String? forwardContent,
    ForwardOrigin? forwardOrigin,
    Map<String, dynamic>? replyPreview,
    bool clearEditOperation = false,
  }) {
    return MessageModel(
      senderId: senderId ?? this.senderId,
      content: content ?? this.content,
      timestamp: timestamp ?? this.timestamp,
      autoDeleteTimestamp: autoDeleteTimestamp ?? this.autoDeleteTimestamp,
      id: id ?? this.id,
      userStates: userStates ?? Map.from(this.userStates),
      messageType: messageType ?? this.messageType,
      messageContentType: messageContentType ?? this.messageContentType,
      localId: localId ?? this.localId,
      isForward: isForward ?? this.isForward,
      isPinned: isPinned ?? this.isPinned,
      isAnnouncement: isAnnouncement ?? this.isAnnouncement,
      threadMessages: threadMessages ?? this.threadMessages,
      parentMessage: parentMessage ?? this.parentMessage,
      isAppropriate: isAppropriate ?? this.isAppropriate,
      isEdited: isEdited ?? this.isEdited,
      editVersion: editVersion ?? this.editVersion,
      editPending: editPending ?? this.editPending,
      editOperationId: clearEditOperation
          ? null
          : editOperationId ?? this.editOperationId,
      editOriginalText: clearEditOperation
          ? null
          : editOriginalText ?? this.editOriginalText,
      readByCount: readByCount ?? this.readByCount,
      isReadBySomeone: isReadBySomeone ?? this.isReadBySomeone,
      viewCount: viewCount ?? this.viewCount,
      reactions: reactions ?? this.reactions,
      reactionIdentitiesHidden:
          reactionIdentitiesHidden ?? this.reactionIdentitiesHidden,
      reactionSnapshotAvailable:
          reactionSnapshotAvailable ?? this.reactionSnapshotAvailable,
      searchSenderDisplayName:
          searchSenderDisplayName ?? this.searchSenderDisplayName,
      searchSenderUsername:
          searchSenderUsername ?? this.searchSenderUsername,
      searchSenderAvatarUrl:
          searchSenderAvatarUrl ?? this.searchSenderAvatarUrl,
      searchSenderType: searchSenderType ?? this.searchSenderType,
      searchSenderRoomId: searchSenderRoomId ?? this.searchSenderRoomId,
      isChannelGroupMirror: isChannelGroupMirror ?? this.isChannelGroupMirror,
      isPreviewOnly: isPreviewOnly ?? this.isPreviewOnly,
      channelCommentsCount: channelCommentsCount ?? this.channelCommentsCount,
      channelCommentsGroupRoomId: channelCommentsGroupRoomId ?? this.channelCommentsGroupRoomId,
      channelCommentsRootMessageId: channelCommentsRootMessageId ?? this.channelCommentsRootMessageId,
      channelCommentParticipants: channelCommentParticipants ?? this.channelCommentParticipants,
      forwardedFromName: forwardedFromName ?? this.forwardedFromName,
      mediaAttachmentCount: mediaAttachmentCount ?? this.mediaAttachmentCount,
      forwardedFromMessageId:
          forwardedFromMessageId ?? this.forwardedFromMessageId,
      forwardedFromSourceRoomId:
          forwardedFromSourceRoomId ?? this.forwardedFromSourceRoomId,
      forwardedFromSourceRoomType:
          forwardedFromSourceRoomType ?? this.forwardedFromSourceRoomType,
      forwardContent: forwardContent ?? this.forwardContent,
      forwardOrigin: forwardOrigin ?? this.forwardOrigin,
      replyPreview: replyPreview ?? this.replyPreview,
    );
  }

  /// Keeps the last known transient reaction state when a partial remote
  /// row replaces a message but does not contain a reactions field. An
  /// explicitly supplied empty snapshot is authoritative and is never kept.
  MessageModel preserveReactionSnapshotFrom(MessageModel existing) {
    if (reactionSnapshotAvailable) return this;
    return copyWith(
      reactions: existing.reactions,
      reactionIdentitiesHidden:
          existing.reactionIdentitiesHidden || reactionIdentitiesHidden,
      reactionSnapshotAvailable: existing.reactionSnapshotAvailable,
    );
  }

  Map<String, dynamic> toMap({bool forSender = false}) {
    final map = <String, dynamic>{
      'senderId': senderId,
      'content': content,
      'timestamp': timestamp.toIso8601String(),
      'autoDeleteTimestamp': autoDeleteTimestamp?.microsecondsSinceEpoch,
      'id': id,
      'userStates': forSender
          ? userStates.map(
              (key, value) => MapEntry(key, value.toString().split('.').last))
          : null,
      'messageType': messageType.name,
      'messageContentType': messageContentType.name,
      'localId': localId,
      'isForward': isForward,
      'isPinned': isPinned,
      'isEdited': isEdited,
      'isAnnouncement': isAnnouncement,
      'isAppropriate': isAppropriate,
      'editVersion': editVersion,
      'editPending': editPending,
      'editOperationId': editOperationId,
      'editOriginalText': editOriginalText,
      'threadMessages': threadMessages,
      'parentMessage': parentMessage,
      'readByCount': readByCount,
      'isReadBySomeone': isReadBySomeone,
      'viewCount': viewCount,
    };

    return map;
  }

  static Future<MessageModel> fromMap(Map<String, dynamic> map) async {
    return MessageModel(
        senderId: map['senderId'] as String,
        content: map['content'] as MessageContent?,
        timestamp: DateTime.parse(map['timestamp'] as String),
        id: map['messageId'] as String?,
        messageType: MessageType.getType(map['messageType']),
        messageContentType:
            MessageContentType.getType(map['messageContentType']),
        autoDeleteTimestamp: map['autoDeleteTimeStamp'] != null
            ? DateTime.parse(map['autoDeleteTimeStamp'])
            : null,
        userStates: (map['userStates'] as Map<String, dynamic>?)!.map(
          (key, value) => MapEntry(
            key,
            MessageState.values.firstWhere(
              (e) => e.toString().split('.').last == value,
              orElse: () => MessageState.sent,
            ),
          ),
        ),
        isForward: map['isForward'] ?? false,
        isPinned: map['isPinned'] ?? false,
        isAnnouncement: map['isAnnouncement'] ?? false,
        isEdited: map['isEdited'] ?? false,
        isAppropriate: map['isAppropriate'] ?? true,
        editVersion: (map['editVersion'] as num?)?.toInt() ?? 1,
        editPending: map['editPending'] ?? false,
        editOperationId: map['editOperationId'] as String?,
        editOriginalText: map['editOriginalText'] as String?,
        readByCount: (map['readByCount'] as num?)?.toInt() ?? 0,
        isReadBySomeone: map['isReadBySomeone'] == true,
        viewCount: (map['viewCount'] as num?)?.toInt() ?? 0,
        parentMessage: map['parentMessageId'] ?? '');
  }

  String toJson({bool forSender = false}) =>
      json.encode(toMap(forSender: forSender));
}
