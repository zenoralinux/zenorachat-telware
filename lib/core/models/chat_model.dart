import 'dart:convert';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:hive/hive.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/stories/utils/utils_functions.dart';

import '../constants/server_constants.dart';
import 'message_model.dart';

part 'chat_model.g.dart';

@HiveType(typeId: 4)
class ChatModel {
  /// Stored in [nextPage] after the server confirms there are no older text messages.
  static const String noMoreHistoryCursor = '__ZENORA_NO_MORE_HISTORY__';

  @HiveField(0)
  final String title;
  @HiveField(1)
  List<String> userIds;
  @HiveField(2)
  List<String>? admins;
  @HiveField(3)
  final List<String>? creators;
  @HiveField(4)
  final String? photo;
  @HiveField(5)
  final ChatType type;
  @HiveField(6)
  Uint8List? photoBytes;
  @HiveField(7)
  String? id;
  @HiveField(8)
  final String? description;
  @HiveField(9)
  final DateTime? lastMessageTimestamp;
  @HiveField(10)
  final bool isArchived;
  @HiveField(11)
  final bool isMuted;
  @HiveField(12)
  final String? draft;
  @HiveField(13)
  final bool isMentioned;
  @HiveField(14)
  List<MessageModel> messages;
  @HiveField(15)
  final DateTime? muteUntil; // Add this field
  @HiveField(16)
  final bool messagingPermission; //1->anyone   0->admins
  @HiveField(17)
  final String? encryptionKey;
  @HiveField(18)
  final String? initializationVector;
  @HiveField(19)
  final bool isFiltered;
  @HiveField(20)
  final bool downloadingPermission;
  @HiveField(21)
  final DateTime? createdAt;
  @HiveField(22)
  String? nextPage;
  @HiveField(23)
  int unreadMessagesCount;
  @HiveField(24)
  final bool isPinned;
  @HiveField(25)
  final int pinOrder;
  @HiveField(26)
  final bool isMarkedUnread;
  @HiveField(27)
  final bool isOnline;
  @HiveField(28)
  final String? lastSeenAt;
  @HiveField(29)
  final int onlineMemberCount;
  @HiveField(30)
  final String? typingText;
  @HiveField(31)
  final int lastReadId;
  @HiveField(32)
  final int lastMessageId;
  @HiveField(33)
  final int memberCount;
  @HiveField(34)
  final bool isVerified;
  @HiveField(35)
  final bool blockedByMe;
  @HiveField(36)
  final bool blockedMe;
  @HiveField(37)
  final bool canSendMessages;
  @HiveField(38)
  final int otherLastReadId;
  @HiveField(39)
  final bool presenceVisible;
  @HiveField(40)
  final int onlineRemainingSeconds;
  @HiveField(41)
  final int lastSeenUnix;
  @HiveField(42)
  final bool isSavedMessages;
  @HiveField(43)
  final bool isOwner;

  /// Refreshed peer type from the Zenora rooms endpoint; not persisted in Hive.
  final String accountType;

  /// Effective room permissions refreshed from rooms.php. These are transient
  /// API capabilities and deliberately are not persisted in Hive.
  final bool canDeleteMessages;
  final bool canEditMessages;
  final bool canPinMessages;

  /// Server-authoritative per-viewer DM history boundary. This is transient:
  /// it is refreshed from rooms.php before cached messages are merged.
  final int clearedBeforeMessageId;

  /// Transient chat-list counters from rooms.php; deliberately not Hive fields.
  final int unreadMentionsCount;
  final int unreadRepliesCount;
  final int unreadReactionCount;
  /// Whether this viewer may read the room's message history. Transient API state.
  final bool canAccessMessages;

  ChatModel({
    required this.title,
    required this.userIds,
    this.admins,
    this.creators,
    this.photo,
    required this.type,
    this.id,
    this.photoBytes,
    this.description,
    this.lastMessageTimestamp,
    this.isArchived = false,
    this.isMuted = false,
    this.isMentioned = false,
    this.draft,
    required this.messages,
    this.muteUntil, // Initialize this field
    this.messagingPermission = true,
    this.encryptionKey,
    this.initializationVector,
    this.createdAt,
    this.isFiltered = false,
    this.downloadingPermission = true,
    this.nextPage,
    this.unreadMessagesCount = 0,
    this.isPinned = false,
    this.pinOrder = 0,
    this.isMarkedUnread = false,
    this.isOnline = false,
    this.lastSeenAt,
    this.onlineMemberCount = 0,
    this.typingText,
    this.lastReadId = 0,
    this.lastMessageId = 0,
    this.memberCount = 0,
    this.isVerified = false,
    this.blockedByMe = false,
    this.blockedMe = false,
    this.canSendMessages = true,
    this.otherLastReadId = 0,
    this.presenceVisible = false,
    this.onlineRemainingSeconds = 0,
    this.lastSeenUnix = 0,
    this.isSavedMessages = false,
    this.isOwner = false,
    this.accountType = 'user',
    this.canDeleteMessages = false,
    this.canEditMessages = false,
    this.canPinMessages = false,
    this.clearedBeforeMessageId = 0,
    this.unreadMentionsCount = 0,
    this.unreadRepliesCount = 0,
    this.unreadReactionCount = 0,
    this.canAccessMessages = false,
  });

  Future<void> _setPhotoBytes() async {
    if (photo == null || photo!.isEmpty) return;

    String url =
        photo!.startsWith('http') ? photo! : '$API_URL_PICTURES/$photo';

    if (url.isEmpty) return;

    Uint8List? tempImage;
    try {
      tempImage = await downloadImage(url);
      if (tempImage != null) {
        photoBytes = tempImage;
      }
    } catch (e) {
      photoBytes = null;
    }
  }

  @override
  bool operator ==(covariant ChatModel other) {
    if (identical(this, other)) return true;

    return other.title == title &&
        const DeepCollectionEquality().equals(other.userIds, userIds) &&
        other.type == type &&
        other.photo == photo &&
        other.id == id &&
        const DeepCollectionEquality().equals(other.admins, admins) &&
        const DeepCollectionEquality().equals(other.creators, creators) &&
        other.description == description &&
        other.lastMessageTimestamp == lastMessageTimestamp &&
        other.isArchived == isArchived &&
        other.isMuted == isMuted &&
        other.muteUntil == muteUntil &&
        other.draft == draft &&
        other.isMentioned == isMentioned &&
        const DeepCollectionEquality().equals(other.messages, messages) &&
        other.messagingPermission == messagingPermission &&
        other.encryptionKey == encryptionKey &&
        other.isFiltered == isFiltered &&
        other.downloadingPermission == downloadingPermission &&
        other.createdAt == createdAt &&
        other.initializationVector == initializationVector &&
        other.nextPage == nextPage &&
        other.unreadMessagesCount == unreadMessagesCount &&
        other.isPinned == isPinned &&
        other.pinOrder == pinOrder &&
        other.isMarkedUnread == isMarkedUnread &&
        other.isOnline == isOnline &&
        other.lastSeenAt == lastSeenAt &&
        other.onlineMemberCount == onlineMemberCount &&
        other.typingText == typingText &&
        other.lastReadId == lastReadId &&
        other.lastMessageId == lastMessageId &&
        other.memberCount == memberCount &&
        other.isVerified == isVerified &&
        other.blockedByMe == blockedByMe &&
        other.blockedMe == blockedMe &&
        other.canSendMessages == canSendMessages &&
        other.otherLastReadId == otherLastReadId &&
        other.presenceVisible == presenceVisible &&
        other.onlineRemainingSeconds == onlineRemainingSeconds &&
        other.lastSeenUnix == lastSeenUnix &&
        other.isSavedMessages == isSavedMessages &&
        other.isOwner == isOwner &&
        other.accountType == accountType &&
        other.canDeleteMessages == canDeleteMessages &&
        other.canEditMessages == canEditMessages &&
        other.canPinMessages == canPinMessages &&
        other.clearedBeforeMessageId == clearedBeforeMessageId &&
        other.unreadMentionsCount == unreadMentionsCount &&
        other.unreadRepliesCount == unreadRepliesCount &&
        other.unreadReactionCount == unreadReactionCount &&
        other.canAccessMessages == canAccessMessages
        ;
  }

  @override
  int get hashCode {
    return title.hashCode ^
        const DeepCollectionEquality().hash(userIds) ^
        type.hashCode ^
        photo.hashCode ^
        id.hashCode ^
        const DeepCollectionEquality().hash(admins) ^
        description.hashCode ^
        lastMessageTimestamp.hashCode ^
        isArchived.hashCode ^
        isMuted.hashCode ^
        draft.hashCode ^
        const DeepCollectionEquality().hash(creators) ^
        isMentioned.hashCode ^
        const DeepCollectionEquality().hash(messages) ^ // Include messages in hashCode
        messagingPermission.hashCode ^
        encryptionKey.hashCode ^
        isFiltered.hashCode ^
        downloadingPermission.hashCode ^
        createdAt.hashCode ^
        initializationVector.hashCode ^
        nextPage.hashCode ^
        unreadMessagesCount.hashCode ^
        isPinned.hashCode ^
        pinOrder.hashCode ^
        isMarkedUnread.hashCode ^
        isOnline.hashCode ^
        lastSeenAt.hashCode ^
        onlineMemberCount.hashCode ^
        typingText.hashCode ^
        lastReadId.hashCode ^
        lastMessageId.hashCode ^
        memberCount.hashCode ^
        isVerified.hashCode ^
        blockedByMe.hashCode ^
        blockedMe.hashCode ^
        canSendMessages.hashCode ^
        otherLastReadId.hashCode ^
        presenceVisible.hashCode ^
        onlineRemainingSeconds.hashCode ^
        lastSeenUnix.hashCode ^
        isSavedMessages.hashCode ^
        isOwner.hashCode ^
        accountType.hashCode ^
        canDeleteMessages.hashCode ^
        canEditMessages.hashCode ^
        canPinMessages.hashCode ^
        clearedBeforeMessageId.hashCode ^
        unreadMentionsCount.hashCode ^
        unreadRepliesCount.hashCode ^
        unreadReactionCount.hashCode ^
        canAccessMessages.hashCode
        ;
  }

  @override
  String toString() {
    return ('ChatModel(\n'
        'title: $title,\n'
        'userIds: $userIds,\n'
        'type: $type,\n'
        'photo: $photo,\n'
        'id: $id,\n'
        'admins: $admins,\n'
        'creators: $creators,\n'
        'description: $description,\n'
        'lastMessageTimestamp: $lastMessageTimestamp,\n'
        'isArchived: $isArchived,\n'
        'isMuted: $isMuted,\n'
        'draft: $draft,\n'
        'isMentioned: $isMentioned,\n'
        'messages: $messages,\n' // Add messages to the string representation
        'messagingPermission: $messagingPermission,\n'
        'encryptionKey: $encryptionKey,\n'
        'isFiltered: $isFiltered,\n'
        'downloadingPermission: $downloadingPermission,\n'
        'createdAt: $createdAt,\n'
        'initializationVecot: $initializationVector,\n'
        'nextPage: $nextPage,\n'
        'unreadMessagesCount: $unreadMessagesCount,\n'
        'isPinned: $isPinned, pinOrder: $pinOrder, isMarkedUnread: $isMarkedUnread,\n'
        'isOnline: $isOnline, lastSeenAt: $lastSeenAt, onlineMemberCount: $onlineMemberCount,\n'
        'typingText: $typingText, lastReadId: $lastReadId, lastMessageId: $lastMessageId,\n'
        'memberCount: $memberCount, isVerified: $isVerified, blockedByMe: $blockedByMe, blockedMe: $blockedMe,\n'
        ')');
  }

  ChatModel copyWith(
      {String? title,
      List<String>? userIds,
      String? photo,
      ChatType? type,
      String? id,
      Uint8List? photoBytes,
      List<String>? admins,
      List<String>? creators,
      String? description,
      DateTime? lastMessageTimestamp,
      bool? isArchived,
      bool? isMuted,
      DateTime? muteUntil, // Add this parameter
      String? draft,
      bool? isMentioned,
      List<MessageModel>? messages,
      bool? messagingPermission,
      String? encryptionKey,
      bool? isFiltered,
      bool? downloadingPermission,
      DateTime? createdAt,
      String? initializationVector,
      String? nextPage,
      int? unreadMessagesCount,
      bool? isPinned,
      int? pinOrder,
      bool? isMarkedUnread,
      bool? isOnline,
      String? lastSeenAt,
      int? onlineMemberCount,
      String? typingText,
      int? lastReadId,
      int? lastMessageId,
      int? memberCount,
      bool? isVerified,
      bool? blockedByMe,
      bool? blockedMe,
      bool? canSendMessages,
      int? otherLastReadId,
      bool? presenceVisible,
      int? onlineRemainingSeconds,
      int? lastSeenUnix,
      bool? isSavedMessages,
      bool? isOwner,
      String? accountType,
      bool? canDeleteMessages,
      bool? canEditMessages,
      bool? canPinMessages,
      int? clearedBeforeMessageId,
      int? unreadMentionsCount,
      int? unreadRepliesCount,
      int? unreadReactionCount,
      bool? canAccessMessages,
      }) {
    return ChatModel(
        title: title ?? this.title,
        userIds: userIds ?? this.userIds,
        photo: photo ?? this.photo,
        type: type ?? this.type,
        id: id ?? this.id,
        photoBytes: photoBytes ?? this.photoBytes,
        admins: admins ?? this.admins,
        creators: creators ?? this.creators,
        description: description ?? this.description,
        lastMessageTimestamp: lastMessageTimestamp ?? this.lastMessageTimestamp,
        isArchived: isArchived ?? this.isArchived,
        isMuted: isMuted ?? this.isMuted,
        muteUntil: muteUntil ?? this.muteUntil,
        // Copy this field
        draft: draft ?? this.draft,
        isMentioned: isMentioned ?? this.isMentioned,
        messages: messages ?? this.messages,
        messagingPermission: messagingPermission ?? this.messagingPermission,
        encryptionKey: encryptionKey ?? this.encryptionKey,
        isFiltered: isFiltered ?? this.isFiltered,
        downloadingPermission:
            downloadingPermission ?? this.downloadingPermission,
        createdAt: createdAt ?? this.createdAt,
        initializationVector:
            initializationVector ?? this.initializationVector,
        nextPage: nextPage ?? this.nextPage,
        unreadMessagesCount: unreadMessagesCount ?? this.unreadMessagesCount,
        isPinned: isPinned ?? this.isPinned,
        pinOrder: pinOrder ?? this.pinOrder,
        isMarkedUnread: isMarkedUnread ?? this.isMarkedUnread,
        isOnline: isOnline ?? this.isOnline,
        lastSeenAt: lastSeenAt ?? this.lastSeenAt,
        onlineMemberCount: onlineMemberCount ?? this.onlineMemberCount,
        typingText: typingText ?? this.typingText,
        lastReadId: lastReadId ?? this.lastReadId,
        lastMessageId: lastMessageId ?? this.lastMessageId,
        memberCount: memberCount ?? this.memberCount,
        isVerified: isVerified ?? this.isVerified,
        blockedByMe: blockedByMe ?? this.blockedByMe,
        blockedMe: blockedMe ?? this.blockedMe,
        canSendMessages: canSendMessages ?? this.canSendMessages,
        otherLastReadId: otherLastReadId ?? this.otherLastReadId,
        presenceVisible: presenceVisible ?? this.presenceVisible,
        onlineRemainingSeconds:
            onlineRemainingSeconds ?? this.onlineRemainingSeconds,
        lastSeenUnix: lastSeenUnix ?? this.lastSeenUnix,
        isSavedMessages: isSavedMessages ?? this.isSavedMessages,
        isOwner: isOwner ?? this.isOwner,
        accountType: accountType ?? this.accountType,
        canDeleteMessages: canDeleteMessages ?? this.canDeleteMessages,
        canEditMessages: canEditMessages ?? this.canEditMessages,
        canPinMessages: canPinMessages ?? this.canPinMessages,
        clearedBeforeMessageId:
            clearedBeforeMessageId ?? this.clearedBeforeMessageId,
        unreadMentionsCount: unreadMentionsCount ?? this.unreadMentionsCount,
        unreadRepliesCount: unreadRepliesCount ?? this.unreadRepliesCount,
        unreadReactionCount: unreadReactionCount ?? this.unreadReactionCount,
        canAccessMessages: canAccessMessages ?? this.canAccessMessages
        );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'title': title,
      'userIds': userIds,
      'type': type.toString().split('.').last,
      'photo': photo,
      'id': id,
      'admins': admins,
      'creators': creators,
      'description': description,
      'lastMessageTimestamp': lastMessageTimestamp?.toIso8601String(),
      'isArchived': isArchived,
      'isMuted': isMuted,
      'muteUntil': muteUntil?.toIso8601String(), // Add this field
      'draft': draft,
      'isMentioned': isMentioned,
      'messagingPermission': messagingPermission,
      'messages': messages.map((message) => message.toMap()).toList(),
      'encryptionKey': encryptionKey,
      'isFiltered': isFiltered,
      'downloadingPermission': downloadingPermission,
      'createdAt': createdAt,
      'initializationVector': initializationVector,
      'nextPage': nextPage,
      'unreadMessagesCount': unreadMessagesCount,
      'isPinned': isPinned,
      'pinOrder': pinOrder,
      'isMarkedUnread': isMarkedUnread,
      'isOnline': isOnline,
      'lastSeenAt': lastSeenAt,
      'onlineMemberCount': onlineMemberCount,
      'typingText': typingText,
      'lastReadId': lastReadId,
      'lastMessageId': lastMessageId,
      'memberCount': memberCount,
      'isVerified': isVerified,
      'blockedByMe': blockedByMe,
      'blockedMe': blockedMe,
      'canSendMessages': canSendMessages,
      'otherLastReadId': otherLastReadId,
      'presenceVisible': presenceVisible,
      'onlineRemainingSeconds': onlineRemainingSeconds,
      'lastSeenUnix': lastSeenUnix,
      'isSavedMessages': isSavedMessages,
      'isOwner': isOwner,
      'accountType': accountType,
      'canDeleteMessages': canDeleteMessages,
      'clearedBeforeMessageId': clearedBeforeMessageId,
      'unreadMentionsCount': unreadMentionsCount,
      'unreadRepliesCount': unreadRepliesCount,
      'unreadReactionCount': unreadReactionCount,
      'canAccessMessages': canAccessMessages
    };
  }

  String toJson() => json.encode(toMap());

  String getChatTypeString() {
    switch (type) {
      case ChatType.private:
        return 'private';
      case ChatType.group:
        return 'group';
      case ChatType.channel:
        return 'channel';
      default:
        return 'unknown';
    }
  }
}
