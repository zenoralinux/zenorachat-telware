import 'package:flutter/foundation.dart';
import 'package:flutter/cupertino.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:telware_cross_platform/core/mock/constants_mock.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';

import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';

import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/services/encryption_service.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';

part 'chats_view_model.g.dart';

@Riverpod(keepAlive: true)
class ChatsViewModel extends _$ChatsViewModel {
  /// The state of the class, resembles a sorted list
  /// of chats, based on the timestamp of the latest msg
  /// in them

  Map<String, UserModel> _otherUsers = <String, UserModel>{};
  final Map<String, Future<UserModel?>> _userRequests =
      <String, Future<UserModel?>>{};
  int _userCacheGeneration = 0;

  @override
  List<ChatModel> build() {
    return [];
  }

  void clear() {
    state = [];
    _otherUsers = {};
    _userCacheGeneration++;
    _userRequests.clear();
  }

  bool _sameUserSnapshot(UserModel a, UserModel b) {
    return a.id == b.id &&
        a.username == b.username &&
        a.screenFirstName == b.screenFirstName &&
        a.screenLastName == b.screenLastName &&
        a.email == b.email &&
        a.photo == b.photo &&
        listEquals(a.photoBytes, b.photoBytes) &&
        a.status == b.status &&
        a.accountStatus == b.accountStatus &&
        a.bio == b.bio &&
        a.maxFileSize == b.maxFileSize &&
        a.automaticDownloadEnable == b.automaticDownloadEnable &&
        a.lastSeenPrivacy == b.lastSeenPrivacy &&
        a.readReceiptsEnablePrivacy == b.readReceiptsEnablePrivacy &&
        a.storiesPrivacy == b.storiesPrivacy &&
        a.picturePrivacy == b.picturePrivacy &&
        a.invitePermissionsPrivacy == b.invitePermissionsPrivacy &&
        a.phone == b.phone &&
        a.isAdmin == b.isAdmin &&
        a.publicUsername == b.publicUsername &&
        a.lastSeenAt == b.lastSeenAt &&
        listEquals(a.blockedUsers, b.blockedUsers);
  }

  bool setOtherUsers(Map<String, UserModel> otherUsers) {
    final stableUsers = <String, UserModel>{};
    var changed = _otherUsers.length != otherUsers.length;
    for (final entry in otherUsers.entries) {
      final existing = _otherUsers[entry.key];
      if (existing != null && _sameUserSnapshot(existing, entry.value)) {
        stableUsers[entry.key] = existing;
      } else {
        stableUsers[entry.key] = entry.value;
        changed = true;
      }
    }
    if (!changed) return false;

    _userCacheGeneration++;
    _userRequests.clear();
    _otherUsers = stableUsers;
    return true;
  }

  Map<String, UserModel> getOtherUsers() {
    return _otherUsers;
  }

  List<ChatModel> getGroupChats() {
    return state.where((chat) => chat.type == ChatType.group).toList();
  }

  List<ChatModel> getPrivateChats() {
    return state.where((chat) => chat.type == ChatType.private).toList();
  }

  List<UserModel?> getChatUsers(String chatId) {
    return state
        .firstWhere((chat) => chat.id == chatId)
        .userIds
        .map((userId) => _otherUsers[userId])
        .toList();
  }

  UserModel getLocalUser(String id) {
    if (id == ref.read(userProvider)!.id) {
      // debugPrint('!!!** returning the current user');
      return ref.read(userProvider)!;
    }
    return _otherUsers[id]!;
  }
  
  Future<UserModel?> getUser(String id) async {
    final currentUser = ref.read(userProvider);
    if (id == currentUser?.id) return currentUser;

    final cachedUser = _otherUsers[id];
    if (cachedUser != null) return cachedUser;

    // Several message-result tiles may request the same sender at once.
    // Share one in-flight API call and cache its successful result.
    final inFlight = _userRequests[id];
    if (inFlight != null) return inFlight;

    if (USE_MOCK_DATA) {
      debugPrint("!!!** can't find a mocked user: $id");
    }

    final generation = _userCacheGeneration;
    late final Future<UserModel?> request;
    request = ref
        .read(chattingControllerProvider)
        .getOtherUser(id)
        .then((user) {
          if (user != null && generation == _userCacheGeneration) {
            _otherUsers[id] = user;
            // Keep the existing persisted user cache behavior.
            ref.read(chattingControllerProvider).restoreOtherUsers(_otherUsers);
          }
          return user;
        })
        .whenComplete(() {
          if (identical(_userRequests[id], request)) {
            _userRequests.remove(id);
          }
        });

    _userRequests[id] = request;
    return request;
  }

  bool setChats(List<ChatModel> chats) {
    final nextChats = updateMessagesFilePath(chats);
    final currentById = <String, ChatModel>{
      for (final chat in state)
        if (chat.id != null && chat.id!.isNotEmpty) chat.id!: chat,
    };
    final stableChats = nextChats.map((chat) {
      final existing = chat.id == null ? null : currentById[chat.id];
      return existing != null && existing == chat ? existing : chat;
    }).toList(growable: false);

    if (listEquals(state, stableChats)) return false;
    state = stableChats;
    return true;
  }

  void addChat(ChatModel chat) {
    state = [chat, ...state];
  }

  List<MessageModel> _mergeZenoraMessages(
    List<MessageModel> existing,
    List<MessageModel> incoming,
  ) {
    final merged = List<MessageModel>.from(existing);
    for (final message in incoming) {
      final index = merged.indexWhere((candidate) =>
          (message.id != null && candidate.id == message.id) ||
          (message.localId?.isNotEmpty == true &&
              candidate.localId == message.localId));
      if (index < 0) {
        merged.add(message);
      } else if (!merged[index].editPending) {
        // Prefer authoritative server content unless this local message has a
        // durable edit operation waiting for its server acknowledgement.
        // Keep local photo files across history refreshes; a server snapshot
        // intentionally contains URLs/metadata but never device-local paths.
        final existing = merged[index];
        if (existing.content is ImageContent && message.content is ImageContent) {
          final oldContent = existing.content as ImageContent;
          final newContent = message.content as ImageContent;
          final oldItems = oldContent.mediaItems ?? <Map<String, dynamic>>[];
          final localPathsByUploadId = <String, String>{};
          for (final item in oldItems) {
            final uploadId = (item['uploadId'] ?? item['upload_id'] ?? '').toString();
            final path = (item['filePath'] ?? item['file_path'] ?? '').toString();
            if (uploadId.isNotEmpty && path.isNotEmpty) {
              localPathsByUploadId[uploadId] = path;
            }
          }
          final nextItems = (newContent.mediaItems ?? <Map<String, dynamic>>[])
              .map((item) {
            final next = Map<String, dynamic>.from(item);
            final uploadId = (next['uploadId'] ?? next['upload_id'] ?? '').toString();
            final currentPath = (next['filePath'] ?? next['file_path'] ?? '').toString();
            if (currentPath.isEmpty && uploadId.isNotEmpty) {
              final localPath = localPathsByUploadId[uploadId];
              if (localPath != null && localPath.isNotEmpty) next['filePath'] = localPath;
            }
            return next;
          }).toList();
          if (nextItems.length == 1 && (nextItems.first['filePath'] ?? '').toString().isEmpty) {
            final localPath = (oldContent.filePath ?? '').trim();
            if (localPath.isNotEmpty) nextItems.first['filePath'] = localPath;
          }
          final mergedMessage = message.copyWith(
            localId: existing.localId.isNotEmpty ? existing.localId : message.localId,
            content: newContent.copyWith(
              filePath: (oldContent.filePath ?? '').trim().isNotEmpty
                  ? oldContent.filePath
                  : newContent.filePath,
              mediaItems: nextItems.isNotEmpty ? nextItems : newContent.mediaItems,
            ),
          );
          merged[index] = mergedMessage.preserveReactionSnapshotFrom(existing);
        } else {
          final mergedMessage = message.copyWith(
            localId: existing.localId.isNotEmpty ? existing.localId : message.localId,
          );
          merged[index] = mergedMessage.preserveReactionSnapshotFrom(existing);
        }
      }
    }
    // The Zenora history API paginates by message ID and returns each page
    // in ascending ID order. Keep persisted messages on that same canonical
    // order instead of re-sorting them by created_at (which may have only
    // second-level precision and can tie across several messages).
    final persistedMessages = <MessageModel>[];
    final pendingMessages = <MessageModel>[];
    for (final message in merged) {
      final id = int.tryParse(message.id ?? '');
      if (id != null && id > 0) {
        persistedMessages.add(message);
      } else {
        // Optimistic / not-yet-acknowledged messages have no server ID yet.
        // Keep them after persisted history and order them deterministically.
        pendingMessages.add(message);
      }
    }

    persistedMessages.sort((a, b) {
      final aId = int.tryParse(a.id ?? '') ?? 0;
      final bId = int.tryParse(b.id ?? '') ?? 0;
      return aId.compareTo(bId);
    });
    pendingMessages.sort((a, b) {
      final byTimestamp = a.timestamp.compareTo(b.timestamp);
      if (byTimestamp != 0) return byTimestamp;
      return a.localId.compareTo(b.localId);
    });

    return <MessageModel>[...persistedMessages, ...pendingMessages];
  }

  void setInitialMsgs(
    String chatId,
    List<MessageModel> messages, {
    required bool hasMoreOlder,
    required String? oldestMessageId,
  }) {
    final chatIndex = getChatIndex(chatId);
    if (chatIndex < 0) return;
    final chat = state[chatIndex];
    final merged = _mergeZenoraMessages(chat.messages, messages);
    final nextPage = hasMoreOlder && oldestMessageId != null
        ? oldestMessageId
        : ChatModel.noMoreHistoryCursor;
    if (listEquals(chat.messages, merged) && chat.nextPage == nextPage) return;
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(messages: merged, nextPage: nextPage),
      ...state.sublist(chatIndex + 1),
    ];
  }


  void setAroundMsgs(
    String chatId,
    List<MessageModel> messages, {
    required bool hasMoreOlder,
    required String? oldestMessageId,
  }) {
    final chatIndex = getChatIndex(chatId);
    if (chatIndex < 0) return;
    final chat = state[chatIndex];
    final merged = _mergeZenoraMessages(chat.messages, messages);
    final nextPage = hasMoreOlder && oldestMessageId != null
        ? oldestMessageId
        : ChatModel.noMoreHistoryCursor;
    var newestId = chat.lastMessageId;
    var newestTimestamp = chat.lastMessageTimestamp;
    for (final message in messages) {
      final id = int.tryParse(message.id ?? '') ?? 0;
      if (id > newestId) {
        newestId = id;
        newestTimestamp = message.timestamp;
      }
    }
    if (listEquals(chat.messages, merged) &&
        chat.nextPage == nextPage &&
        chat.lastMessageId == newestId &&
        chat.lastMessageTimestamp == newestTimestamp) return;
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(
        messages: merged,
        nextPage: nextPage,
        lastMessageId: newestId,
        lastMessageTimestamp: newestTimestamp,
      ),
      ...state.sublist(chatIndex + 1),
    ];
  }

  void addOldMsgs(
    String chatId,
    List<MessageModel> messages, {
    required bool hasMoreOlder,
    required String? oldestMessageId,
  }) {
    final chatIndex = getChatIndex(chatId);
    if (chatIndex < 0) return;
    final chat = state[chatIndex];
    final merged = _mergeZenoraMessages(chat.messages, messages);
    final nextPage = hasMoreOlder && oldestMessageId != null
        ? oldestMessageId
        : ChatModel.noMoreHistoryCursor;
    if (listEquals(chat.messages, merged) && chat.nextPage == nextPage) return;
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(messages: merged, nextPage: nextPage),
      ...state.sublist(chatIndex + 1),
    ];
  }

  void addNewMsgs(String chatId, List<MessageModel> messages) {
    if (messages.isEmpty) return;
    final chatIndex = getChatIndex(chatId);
    if (chatIndex < 0) return;
    final chat = state[chatIndex];
    final merged = _mergeZenoraMessages(chat.messages, messages);
    var newestId = chat.lastMessageId;
    for (final message in messages) {
      final id = int.tryParse(message.id ?? '') ?? 0;
      if (id > newestId) newestId = id;
    }
    if (listEquals(chat.messages, merged) &&
        chat.lastMessageId == newestId &&
        chat.lastMessageTimestamp == messages.last.timestamp) return;
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(
        messages: merged,
        lastMessageId: newestId,
        lastMessageTimestamp: messages.last.timestamp,
      ),
      ...state.sublist(chatIndex + 1),
    ];
  }

  void setRoomReadState(String chatId, int lastReadId) {
    final chatIndex = getChatIndex(chatId);
    if (chatIndex < 0) return;
    final chat = state[chatIndex];
    if (lastReadId <= chat.lastReadId && chat.unreadMessagesCount == 0) return;
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(lastReadId: lastReadId, unreadMessagesCount: 0),
      ...state.sublist(chatIndex + 1),
    ];
  }

  void addUnreadMsgs(List<Map<String, dynamic>> totalResponse) {
    var nextState = List<ChatModel>.from(state);
    var changed = false;
    for (final response in totalResponse) {
      final chatIndex = nextState.indexWhere(
        (chat) => chat.id == response['chatId'],
      );
      if (chatIndex < 0) continue;
      final chat = nextState[chatIndex];
      final incoming = (response['messages'] as List? ?? const [])
          .whereType<MessageModel>()
          .toList(growable: false);
      if (incoming.isEmpty) continue;
      final messages = chat.nextPage == null
          ? incoming
          : <MessageModel>[...incoming, ...chat.messages];
      final nextPage = messages.first.id;
      if (listEquals(chat.messages, messages) && chat.nextPage == nextPage) {
        continue;
      }
      nextState[chatIndex] = chat.copyWith(
        messages: messages,
        nextPage: nextPage,
      );
      changed = true;
    }
    if (changed) state = nextState;
  }

  ({
    String msgLocalId,
    String chatId,
  }) addSentMessage({
    required MessageContent content,
    required String chatId,
    required MessageType msgType,
    required MessageContentType msgContentType,
    required String? parentMessageId,
    required bool isForward,
    bool isReply = false,
  }) {
    final chatIndex = getChatIndex(chatId);
    final chat = state[chatIndex];
    // todo(ahmed): make sure that new chats are added to the map first
    // I mean, new chats from the backend

    final senderId = ref.read(userProvider)!.id!;
    final msgLocalId =
        senderId + DateTime.now().millisecondsSinceEpoch.toString();

    final MessageModel msg = MessageModel(
      senderId: senderId,
      timestamp: DateTime.now(),
      content: content,
      messageContentType: msgContentType,
      messageType: msgType,
      userStates: {},
      id: USE_MOCK_DATA ? getUniqueMessageId() : null,
      localId: msgLocalId,
      parentMessage: parentMessageId,
      isForward: isForward,
    );

    final updatedChat = chat.copyWith(
      messages: <MessageModel>[...chat.messages, msg],
      lastMessageTimestamp: msg.timestamp,
    );
    _moveChatToFront(chatIndex, updatedChat);

    return (msgLocalId: msgLocalId, chatId: chatId);
  }

  void removeLocalMessage(String chatId, String localId) {
    final chatIndex = getChatIndex(chatId);
    if (chatIndex < 0) return;
    final chat = state[chatIndex];
    final updatedMessages = chat.messages
        .where((message) => !(message.localId == localId && message.id == null))
        .toList(growable: false);
    if (updatedMessages.length == chat.messages.length) return;
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(messages: updatedMessages),
      ...state.sublist(chatIndex + 1),
    ];
  }

  void updateMsgId({
    required String newMsgId,
    required String msgLocalId,
    required String chatId,
    required bool isAppropriate,
  }) {
    final chatIndex = getChatIndex(chatId);
    final chat = chatIndex >= 0 ? state[chatIndex] : null;

    if (chat != null) {
      debugPrint('### found the chat');

      final msgIndex =
          chat.messages.indexWhere((msg) => msg.localId == msgLocalId);

      if (msgIndex != -1) {
        final newMsg = chat.messages[msgIndex]
            .copyWith(id: newMsgId, isAppropriate: isAppropriate);

        // A send may have reached Zenora even when its HTTP acknowledgement
        // was lost. The room preview/history can therefore already contain
        // this server ID when the idempotent retry returns its acknowledgement.
        // Keep the optimistic local object (reply/local metadata) and remove
        // the duplicate server copy before rendering/persisting.
        final updatedMessages = List<MessageModel>.from(chat.messages);
        updatedMessages[msgIndex] = newMsg;
        updatedMessages.removeWhere((message) =>
            message.id == newMsgId && message.localId != msgLocalId);

        final serverId = int.tryParse(newMsgId) ?? 0;
        _moveChatToFront(
          chatIndex,
          chat.copyWith(
            messages: updatedMessages,
            lastMessageId: serverId > chat.lastMessageId
                ? serverId
                : chat.lastMessageId,
            lastMessageTimestamp: newMsg.timestamp,
          ),
        );
      }
    }
  }

  void editMessage({
    required String msgId,
    required String content,
    required String chatId,
  }) {
    final chatIndex = getChatIndex(chatId);
    final chat = chatIndex >= 0 ? state[chatIndex] : null;

    if (chat != null) {
      final msgIndex = chat.messages.indexWhere((msg) => msg.id == msgId);

      if (msgIndex != -1) {
        final newMsg = chat.messages[msgIndex].copyWith(
          content: (chat.messages[msgIndex].content as TextContent).copyWith(
            text: content,
          ),
          isEdited: true,
        );
        final updatedMessages = List<MessageModel>.from(chat.messages);
        updatedMessages[msgIndex] = newMsg;

        state = [
          ...state.sublist(0, chatIndex),
          chat.copyWith(messages: updatedMessages),
          ...state.sublist(chatIndex + 1),
        ];
      }
    }
  }


  /// Applies an authoritative server edit without replacing reply/media metadata
  /// or overwriting an edit operation that is still pending locally.
  void applyRemoteTextEdit({
    required String chatId,
    required String messageId,
    required String text,
    required int editVersion,
  }) {
    final chatIndex = getChatIndex(chatId);
    if (chatIndex < 0 || messageId.isEmpty) return;
    final chat = state[chatIndex];
    final messageIndex = chat.messages.indexWhere((message) => message.id == messageId);
    if (messageIndex < 0) return;
    final current = chat.messages[messageIndex];
    if (current.content is! TextContent || current.editPending) return;
    if (editVersion > 0 && editVersion <= current.editVersion) return;

    final updatedMessages = List<MessageModel>.from(chat.messages);
    updatedMessages[messageIndex] = current.copyWith(
      content: (current.content as TextContent).copyWith(text: text),
      isEdited: true,
      editVersion: editVersion > 0 ? editVersion : current.editVersion + 1,
      editPending: false,
      clearEditOperation: true,
    );
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(messages: updatedMessages),
      ...state.sublist(chatIndex + 1),
    ];
  }

  void removeZenoraMessageById(String chatId, String messageId) {
    final chatIndex = getChatIndex(chatId);
    if (chatIndex < 0 || messageId.isEmpty) return;
    final chat = state[chatIndex];
    final updatedMessages = chat.messages
        .where((message) => message.id != messageId)
        .toList(growable: false);
    if (updatedMessages.length == chat.messages.length) return;
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(messages: updatedMessages),
      ...state.sublist(chatIndex + 1),
    ];
  }

  void replaceMessage({
    required String chatId,
    required MessageModel message,
  }) {
    final chatIndex = getChatIndex(chatId);
    if (chatIndex < 0) return;
    final chat = state[chatIndex];
    final messageIndex = chat.messages.indexWhere((candidate) =>
        (message.id != null && candidate.id == message.id) ||
        (message.localId.isNotEmpty && candidate.localId == message.localId));
    if (messageIndex < 0) return;
    final updatedMessages = List<MessageModel>.from(chat.messages);
    updatedMessages[messageIndex] =
        message.preserveReactionSnapshotFrom(chat.messages[messageIndex]);
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(messages: updatedMessages),
      ...state.sublist(chatIndex + 1),
    ];
  }


  void setMessageReactions({
    required String chatId,
    required String messageId,
    required List<MessageReaction> reactions,
    bool? reactionIdentitiesHidden,
    bool reactionSnapshotAvailable = true,
  }) {
    final chatIndex = getChatIndex(chatId);
    if (chatIndex < 0 || messageId.isEmpty) return;
    final chat = state[chatIndex];
    final messageIndex =
        chat.messages.indexWhere((message) => message.id == messageId);
    if (messageIndex < 0) return;
    final current = chat.messages[messageIndex];
    final normalized = List<MessageReaction>.unmodifiable(
      reactions.where((reaction) => reaction.emoji.isNotEmpty && reaction.count > 0),
    );
    final hidden = reactionIdentitiesHidden ?? current.reactionIdentitiesHidden;
    if (listEquals(current.reactions, normalized) &&
        current.reactionIdentitiesHidden == hidden &&
        current.reactionSnapshotAvailable == reactionSnapshotAvailable) {
      return;
    }
    final updatedMessages = List<MessageModel>.from(chat.messages);
    updatedMessages[messageIndex] = current.copyWith(
      reactions: normalized,
      reactionIdentitiesHidden: hidden,
      reactionSnapshotAvailable: reactionSnapshotAvailable,
    );
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(messages: updatedMessages),
      ...state.sublist(chatIndex + 1),
    ];
  }

  bool setMessageReadReceiptState({
    required String chatId,
    required String messageId,
    required int readByCount,
    required bool isReadBySomeone,
  }) {
    final chatIndex = getChatIndex(chatId);
    if (chatIndex < 0 || messageId.isEmpty) return false;
    final chat = state[chatIndex];
    final messageIndex =
        chat.messages.indexWhere((message) => message.id == messageId);
    if (messageIndex < 0) return false;
    final current = chat.messages[messageIndex];
    final normalizedCount = readByCount < 0 ? 0 : readByCount;
    final normalizedSeen = isReadBySomeone || normalizedCount > 0;
    if (current.readByCount == normalizedCount &&
        current.isReadBySomeone == normalizedSeen) {
      return false;
    }
    final updatedMessages = List<MessageModel>.from(chat.messages);
    updatedMessages[messageIndex] = current.copyWith(
      readByCount: normalizedCount,
      isReadBySomeone: normalizedSeen,
    );
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(messages: updatedMessages),
      ...state.sublist(chatIndex + 1),
    ];
    return true;
  }

  Future<void> addReceivedMessage(Map<String, dynamic> response) async {
    final chatId = response["chatId"] as String;
    final messageId = response['id'] as String;
    var chatIndex = getChatIndex(chatId);
    var chat = chatIndex >= 0 ? state[chatIndex] : null;

    if (chat == null) {
      chat = await ref.read(chattingControllerProvider).getChat(chatId);
      state = [chat, ...state];
      chatIndex = 0;
    }

    if (chat.messages.any((message) => message.id == messageId)) return;

    final userStates = <String, MessageState>{
      ref.read(userProvider)!.id!: MessageState.read,
    };
    final contentType =
        MessageContentType.getType(response['contentType'] ?? 'text');
    final encryptionService = EncryptionService.instance;
    var text = encryptionService.decrypt(
      chatType: chat.type,
      msg: response['content'],
      encryptionKey: chat.encryptionKey,
      initializationVector: chat.initializationVector,
    );
    if (chat.isFiltered && response['isAppropriate'] == false) {
      text = 'This message has inappropriate content.';
    }

    final content = createMessageContent(
      contentType: contentType,
      text: text,
      fileName: text,
      mediaUrl: response['media'],
    );
    final rawTimestamp = response['timestamp'];
    final timestamp = rawTimestamp == null
        ? DateTime.now()
        : DateTime.tryParse(rawTimestamp.toString()) ?? DateTime.now();
    final message = MessageModel(
      id: messageId,
      senderId: response['senderId'].toString(),
      messageContentType: contentType,
      messageType: MessageType.getType(response['type'] ?? 'unknown'),
      content: content,
      timestamp: timestamp,
      userStates: userStates,
      parentMessage: response['parentMessageId']?.toString(),
      isPinned: response['isPinned'] == true,
      isForward: response['isForward'] == true,
      isAppropriate: response['isAppropriate'] != false,
    );

    final updatedChat = chat.copyWith(
      messages: <MessageModel>[...chat.messages, message],
      lastMessageId: int.tryParse(messageId) ?? chat.lastMessageId,
      lastMessageTimestamp: timestamp,
    );
    if (chatIndex < 0) {
      state = [updatedChat, ...state];
    } else {
      _moveChatToFront(chatIndex, updatedChat);
    }
  }

  /// Applies the server-confirmed pin state. Unlike the legacy toggle this
  /// operation is idempotent and safe when mutation events are replayed.
  bool setMessagePinnedState(String msgId, String chatId, bool isPinned) {
    final chatIndex = getChatIndex(chatId);
    final chat = chatIndex >= 0 ? state[chatIndex] : null;
    if (chat == null) return false;
    final msgIndex = chat.messages.indexWhere(
      (msg) => msg.id == msgId || msg.localId == msgId,
    );
    if (msgIndex < 0) return false;
    if (chat.messages[msgIndex].isPinned == isPinned) return true;
    final updatedMessages = List<MessageModel>.from(chat.messages);
    updatedMessages[msgIndex] =
        updatedMessages[msgIndex].copyWith(isPinned: isPinned);
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(messages: updatedMessages),
      ...state.sublist(chatIndex + 1),
    ];
    return true;
  }

  /// Legacy compatibility wrapper. New Zenora pin writes must use the
  /// server-confirmed setMessagePinnedState method instead of toggling.
  bool pinMessage(String msgId, String chatId) {
    final chat = getChatById(chatId);
    if (chat == null) return false;
    final messageIndex = chat.messages.indexWhere((item) => item.id == msgId);
    if (messageIndex < 0) return false;
    final nextState = !chat.messages[messageIndex].isPinned;
    setMessagePinnedState(msgId, chatId, nextState);
    return nextState;
  }

  void deleteMessage(String msgId, String chatId) {
    final chatIndex = getChatIndex(chatId);
    final chat = state[chatIndex];

    final msgIndex = chat.messages.indexWhere(
      (msg) => msg.id == msgId || msg.localId == msgId,
    );

    if (msgIndex != -1) {
      final updatedMessages = List<MessageModel>.from(chat.messages)
        ..removeAt(msgIndex);
      state = [
        ...state.sublist(0, chatIndex),
        chat.copyWith(messages: updatedMessages),
        ...state.sublist(chatIndex + 1),
      ];
    }
  }

  String? getMsgGlobalId(String msgLocalId, String chatId) {
    final chatIndex = getChatIndex(chatId);
    final chat = state[chatIndex];

    final msgIndex = chat.messages.indexWhere(
      (msg) => msg.id == msgLocalId || msg.localId == msgLocalId,
    );

    return msgIndex > -1 ? chat.messages[msgIndex].id : null;
  }

  ChatModel? getChatById(String chatId) {
    final chatIndex = getChatIndex(chatId);
    return chatIndex >= 0 ? state[chatIndex] : null;
  }

  void _moveChatToFront(int chatIndex, ChatModel chat) {
    final updatedState = List<ChatModel>.from(state)..removeAt(chatIndex);
    state = [chat, ...updatedState];
    debugPrint('!!! List is update, a chat moved to front');
  }

  int getChatIndex(String chatId) =>
      state.indexWhere((chat) => chat.id == chatId);

  void updateMessageFilePath(
      String chatId, String messageLocalId, String filePath) {
    final chatIndex = getChatIndex(chatId);
    if (chatIndex < 0) return;
    final chat = state[chatIndex];
    final msgIndex = chat.messages.indexWhere(
        (msg) => msg.localId == messageLocalId || msg.id == messageLocalId);
    if (msgIndex < 0) return;

    final message = chat.messages[msgIndex];
    final updatedMessage = updateMessageIfFileMissing(message, filePath);
    if (updatedMessage.content == message.content) return;

    final updatedMessages = List<MessageModel>.from(chat.messages);
    updatedMessages[msgIndex] =
        message.copyWith(content: updatedMessage.content);
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(messages: updatedMessages),
      ...state.sublist(chatIndex + 1),
    ];
  }

  void muteChat(String chatId, int muteUntilSeconds) {
    final chatIndex = getChatIndex(chatId);
    final chat = state[chatIndex];
    DateTime? muteUntil = muteUntilSeconds == -1
        ? null
        : DateTime.now().add(Duration(seconds: muteUntilSeconds));

    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(isMuted: true, muteUntil: muteUntil),
      ...state.sublist(chatIndex + 1),
    ];
  }

  void unmuteChat(String chatId) {
    final chatIndex = getChatIndex(chatId);
    final chat = state[chatIndex];
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(isMuted: false, muteUntil: DateTime.fromMillisecondsSinceEpoch(0)),
      ...state.sublist(chatIndex + 1),
    ];
  }

  void updateDraft(String chatId, String draft) {
    final chatIndex = getChatIndex(chatId);
    final chat = state[chatIndex];
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(draft: draft),
      ...state.sublist(chatIndex + 1),
    ];
  }

  ChatModel getChat(UserModel myInfo, UserModel otherInfo, ChatType private) {
    return state.firstWhere(
      (chat) =>
          chat.type == private &&
          chat.userIds.contains(myInfo.id) &&
          chat.userIds.contains(otherInfo.id),
      orElse: () => ChatModel(
        title: '${otherInfo.screenFirstName} ${otherInfo.screenLastName}',
        userIds: [myInfo.id!, otherInfo.id!],
        type: ChatType.private,
        messages: [],
        photo: otherInfo.photo,
      ),
    );
  }

  void updateGroup({
    required String chatId,
    bool? messagingPermission,
    List<String>? members,
    List<String>? admins,
  }) {
    final chatIndex = getChatIndex(chatId);
    ChatModel? chat = chatIndex >= 0 ? state[chatIndex] : null;

    if (chat != null) {
      if (members != null) {
        chat.userIds = [...chat.userIds, ...members];
      }

      if (admins != null) {
        chat.admins = [...?chat.admins, ...admins];
      }
      state = [
        ...state.sublist(0, chatIndex),
        chat.copyWith(messagingPermission: messagingPermission),
        ...state.sublist(chatIndex + 1),
      ];
    }
  }
}
