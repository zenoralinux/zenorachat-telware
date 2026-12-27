import 'package:collection/collection.dart';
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
  int _localMessageSequence = 0;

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

  void setOtherUsers(Map<String, UserModel> otherUsers) {
    _userCacheGeneration++;
    _userRequests.clear();
    _otherUsers = otherUsers;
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

  void setChats(List<ChatModel> chats) {
    final next = updateMessagesFilePath(chats);
    if (const DeepCollectionEquality().equals(state, next)) return;
    state = next;
  }

  void addChat(ChatModel chat) {
    state = [chat, ...state];
  }

  void _publishChatUpdate(int chatIndex, ChatModel updatedChat) {
    if (state[chatIndex] == updatedChat) return;
    state = [
      ...state.sublist(0, chatIndex),
      updatedChat,
      ...state.sublist(chatIndex + 1),
    ];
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
      } else if (merged[index].isPreviewOnly || !merged[index].editPending) {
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
        } else if (existing.content is GIFContent && message.content is GIFContent) {
          final oldContent = existing.content as GIFContent;
          final newContent = message.content as GIFContent;
          final localPath = (oldContent.filePath ?? '').trim();
          final mergedMessage = message.copyWith(
            localId: existing.localId.isNotEmpty ? existing.localId : message.localId,
            content: newContent.copyWith(
              filePath: localPath.isNotEmpty ? oldContent.filePath : newContent.filePath,
            ),
          );
          merged[index] = mergedMessage.preserveReactionSnapshotFrom(existing);
        } else if (existing.content is VideoContent && message.content is VideoContent) {
          final oldContent = existing.content as VideoContent;
          final newContent = message.content as VideoContent;
          final localPath = (oldContent.filePath ?? '').trim();
          final mergedMessage = message.copyWith(
            localId: existing.localId.isNotEmpty ? existing.localId : message.localId,
            content: newContent.copyWith(
              filePath: localPath.isNotEmpty ? oldContent.filePath : newContent.filePath,
            ),
          );
          merged[index] = mergedMessage.preserveReactionSnapshotFrom(existing);
        } else if (existing.content is AudioContent && message.content is AudioContent) {
          final oldContent = existing.content as AudioContent;
          final newContent = message.content as AudioContent;
          final localPath = (oldContent.filePath ?? '').trim();
          final mergedMessage = message.copyWith(
            localId: existing.localId.isNotEmpty ? existing.localId : message.localId,
            content: newContent.copyWith(
              filePath: localPath.isNotEmpty ? oldContent.filePath : newContent.filePath,
            ),
          );
          merged[index] = mergedMessage.preserveReactionSnapshotFrom(existing);
        } else if (existing.content is DocumentContent && message.content is DocumentContent) {
          final oldContent = existing.content as DocumentContent;
          final newContent = message.content as DocumentContent;
          final localPath = (oldContent.filePath ?? '').trim();
          final mergedMessage = message.copyWith(
            localId: existing.localId.isNotEmpty ? existing.localId : message.localId,
            content: newContent.copyWith(
              filePath: localPath.isNotEmpty ? oldContent.filePath : newContent.filePath,
            ),
          );
          merged[index] = mergedMessage.preserveReactionSnapshotFrom(existing);
        } else {
          final mergedMessage = message.copyWith(
            localId: existing.localId.isNotEmpty ? existing.localId : message.localId,
          );
          merged[index] = mergedMessage.preserveReactionSnapshotFrom(existing);
        }      }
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
    _publishChatUpdate(
      chatIndex,
      chat.copyWith(messages: merged, nextPage: nextPage),
    );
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
    _publishChatUpdate(
      chatIndex,
      chat.copyWith(
        messages: merged,
        nextPage: nextPage,
        lastMessageId: newestId,
        lastMessageTimestamp: newestTimestamp,
      ),
    );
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
    _publishChatUpdate(
      chatIndex,
      chat.copyWith(messages: merged, nextPage: nextPage),
    );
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
    _publishChatUpdate(
      chatIndex,
      chat.copyWith(
        messages: merged,
        lastMessageId: newestId,
        lastMessageTimestamp: messages.last.timestamp,
      ),
    );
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
    for (var response in totalResponse) {
      final chatIndex = getChatIndex(response['chatId']);
      final chat = state[chatIndex];

      chat.messages = chat.nextPage == null
          ? response['messages']
          : [...(response['messages']), ...chat.messages];
      chat.nextPage = chat.messages[0].id;
    }

    state = List.from(state);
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
    _localMessageSequence++;
    final msgLocalId =
        '$senderId-${DateTime.now().microsecondsSinceEpoch}-$_localMessageSequence';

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

    chat.messages.add(msg);

    _moveChatToFront(chatIndex, chat);

    return (msgLocalId: msgLocalId, chatId: chatId);
  }

  void removeLocalMessage(String chatId, String localId) {
    final chatIndex = getChatIndex(chatId);
    if (chatIndex < 0) return;
    final chat = state[chatIndex];
    chat.messages.removeWhere((message) => message.localId == localId && message.id == null);
    state = List<ChatModel>.from(state);
  }

  void updateMsgId({
    required String newMsgId,
    required String msgLocalId,
    required String chatId,
    required bool isAppropriate,
    Map<String, dynamic>? replyPreview,
  }) {
    final chatIndex = getChatIndex(chatId);
    final chat = chatIndex >= 0 ? state[chatIndex] : null;

    if (chat != null) {
      debugPrint('### found the chat');

      final msgIndex =
          chat.messages.indexWhere((msg) => msg.localId == msgLocalId);

      if (msgIndex != -1) {
        final newMsg = chat.messages[msgIndex].copyWith(
          id: newMsgId,
          isAppropriate: isAppropriate,
          replyPreview: replyPreview,
        );
        chat.messages[msgIndex] = newMsg;

        // A send may have reached Zenora even when its HTTP acknowledgement
        // was lost. The room preview/history can therefore already contain
        // this server ID when the idempotent retry returns its acknowledgement.
        // Keep the optimistic local object (reply/local metadata) and remove
        // the duplicate server copy before rendering/persisting.
        chat.messages.removeWhere((message) =>
            message.id == newMsgId && message.localId != msgLocalId);

        final serverId = int.tryParse(newMsgId) ?? 0;
        _moveChatToFront(
          chatIndex,
          chat.copyWith(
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
        chat.messages[msgIndex] = newMsg;

        state = [
          ...state.sublist(0, chatIndex),
          chat.copyWith(),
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

    // The Sticker Bot replaces its inline-menu body in place but the deployed
    // PHP helper does not advance edit_version. Accept equal-version updates
    // only for that bot-owned payload; ordinary messages retain strict version
    // checks so stale edits cannot overwrite newer text.
    final currentText = (current.content as TextContent).text;
    final isStickerBotInlineMenu =
        chat.accountType == 'bot' && currentText.startsWith(':inline:');
    if (!isStickerBotInlineMenu &&
        editVersion > 0 &&
        editVersion <= current.editVersion) {
      return;
    }

    final nextEditVersion = editVersion > current.editVersion
        ? editVersion
        : current.editVersion + 1;
    final updatedMessages = List<MessageModel>.from(chat.messages);
    updatedMessages[messageIndex] = current.copyWith(
      content: (current.content as TextContent).copyWith(text: text),
      isEdited: true,
      editVersion: nextEditVersion,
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
    deleteMessage(messageId, chatId);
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


  void updateVoiceUploadState({
    required String chatId,
    required String localMessageId,
    required double progress,
    required bool isUploading,
    required bool uploadFailed,
    String? uploadError,
    bool clearUploadError = false,
  }) {
    final chatIndex = getChatIndex(chatId);
    if (chatIndex < 0 || localMessageId.isEmpty) return;
    final chat = state[chatIndex];
    final messageIndex = chat.messages.indexWhere((message) => message.localId == localMessageId);
    if (messageIndex < 0) return;
    final current = chat.messages[messageIndex];
    if (current.content is! AudioContent) return;
    final audio = current.content as AudioContent;
    final normalizedProgress = progress.clamp(0.0, 1.0).toDouble();
    final nextError = clearUploadError ? null : (uploadError ?? audio.uploadError);
    if (audio.uploadProgress == normalizedProgress &&
        audio.isUploading == isUploading &&
        audio.uploadFailed == uploadFailed &&
        audio.uploadError == nextError) return;
    final updatedMessages = List<MessageModel>.from(chat.messages);
    updatedMessages[messageIndex] = current.copyWith(
      content: audio.copyWith(
        uploadProgress: normalizedProgress,
        isUploading: isUploading,
        uploadFailed: uploadFailed,
        uploadError: uploadError,
        clearUploadError: clearUploadError,
      ),
    );
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(messages: updatedMessages),
      ...state.sublist(chatIndex + 1),
    ];
  }

  void updateDocumentUploadState({
    required String chatId,
    required String localMessageId,
    required double progress,
    required bool isUploading,
    required bool uploadFailed,
    String? uploadError,
    bool clearUploadError = false,
  }) {
    final chatIndex = getChatIndex(chatId);
    if (chatIndex < 0 || localMessageId.isEmpty) return;
    final chat = state[chatIndex];
    final messageIndex =
        chat.messages.indexWhere((message) => message.localId == localMessageId);
    if (messageIndex < 0) return;
    final current = chat.messages[messageIndex];
    if (current.content is! DocumentContent) return;
    final document = current.content as DocumentContent;
    final normalizedProgress = progress.clamp(0.0, 1.0).toDouble();
    final nextError =
        clearUploadError ? null : (uploadError ?? document.uploadError);
    if (document.uploadProgress == normalizedProgress &&
        document.isUploading == isUploading &&
        document.uploadFailed == uploadFailed &&
        document.uploadError == nextError) {
      return;
    }
    final updatedMessages = List<MessageModel>.from(chat.messages);
    updatedMessages[messageIndex] = current.copyWith(
      content: document.copyWith(
        uploadProgress: normalizedProgress,
        isUploading: isUploading,
        uploadFailed: uploadFailed,
        uploadError: uploadError,
        clearUploadError: clearUploadError,
      ),
    );
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(messages: updatedMessages),
      ...state.sublist(chatIndex + 1),
    ];
  }

  void updateImageUploadState({
    required String chatId,
    required String localMessageId,
    required double progress,
    required bool isUploading,
    required bool uploadFailed,
    String? uploadError,
    bool clearUploadError = false,
    int uploadingMediaIndex = 0,
  }) {
    final chatIndex = getChatIndex(chatId);
    if (chatIndex < 0 || localMessageId.isEmpty) return;
    final chat = state[chatIndex];
    final messageIndex = chat.messages.indexWhere((message) => message.localId == localMessageId);
    if (messageIndex < 0) return;
    final current = chat.messages[messageIndex];
    if (current.content is! ImageContent) return;
    final image = current.content as ImageContent;
    final normalizedProgress = progress.clamp(0.0, 1.0).toDouble();
    final nextError = clearUploadError ? null : (uploadError ?? image.uploadError);
    if (image.uploadProgress == normalizedProgress &&
        image.isUploading == isUploading &&
        image.uploadFailed == uploadFailed &&
        image.uploadError == nextError &&
        image.uploadingMediaIndex == uploadingMediaIndex) return;
    final updatedMessages = List<MessageModel>.from(chat.messages);
    updatedMessages[messageIndex] = current.copyWith(
      content: image.copyWith(
        uploadProgress: normalizedProgress,
        isUploading: isUploading,
        uploadFailed: uploadFailed,
        uploadError: uploadError,
        clearUploadError: clearUploadError,
        uploadingMediaIndex: uploadingMediaIndex,
      ),
    );
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(messages: updatedMessages),
      ...state.sublist(chatIndex + 1),
    ];
  }

  void updateVideoUploadState({
    required String chatId,
    required String localMessageId,
    required double progress,
    required bool isUploading,
    required bool uploadFailed,
    String? uploadError,
    bool clearUploadError = false,
  }) {
    final chatIndex = getChatIndex(chatId);
    if (chatIndex < 0 || localMessageId.isEmpty) return;
    final chat = state[chatIndex];
    final messageIndex = chat.messages.indexWhere((message) => message.localId == localMessageId);
    if (messageIndex < 0) return;
    final current = chat.messages[messageIndex];
    if (current.content is! VideoContent) return;
    final video = current.content as VideoContent;
    final normalizedProgress = progress.clamp(0.0, 1.0).toDouble();
    final nextError = clearUploadError ? null : (uploadError ?? video.uploadError);
    if (video.uploadProgress == normalizedProgress &&
        video.isUploading == isUploading &&
        video.uploadFailed == uploadFailed &&
        video.uploadError == nextError) return;
    final updatedMessages = List<MessageModel>.from(chat.messages);
    updatedMessages[messageIndex] = current.copyWith(
      content: video.copyWith(
        uploadProgress: normalizedProgress,
        isUploading: isUploading,
        uploadFailed: uploadFailed,
        uploadError: uploadError,
        clearUploadError: clearUploadError,
      ),
    );
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(messages: updatedMessages),
      ...state.sublist(chatIndex + 1),
    ];
  }

  void updateVideoNoteUploadState({
    required String chatId,
    required String localMessageId,
    required double progress,
    required bool isUploading,
    required bool uploadFailed,
    String? uploadError,
    bool clearUploadError = false,
  }) {
    final chatIndex = getChatIndex(chatId);
    if (chatIndex < 0 || localMessageId.isEmpty) return;
    final chat = state[chatIndex];
    final messageIndex = chat.messages.indexWhere((message) => message.localId == localMessageId);
    if (messageIndex < 0) return;
    final current = chat.messages[messageIndex];
    if (current.content is! VideoContent) return;
    final video = current.content as VideoContent;
    final normalizedProgress = progress.clamp(0.0, 1.0).toDouble();
    final nextError = clearUploadError ? null : (uploadError ?? video.uploadError);
    if (video.uploadProgress == normalizedProgress &&
        video.isUploading == isUploading &&
        video.uploadFailed == uploadFailed &&
        video.uploadError == nextError) return;
    final updatedMessages = List<MessageModel>.from(chat.messages);
    updatedMessages[messageIndex] = current.copyWith(
      content: video.copyWith(
        uploadProgress: normalizedProgress,
        isUploading: isUploading,
        uploadFailed: uploadFailed,
        uploadError: uploadError,
        clearUploadError: clearUploadError,
      ),
    );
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

  void setMessageReadReceiptState({
    required String chatId,
    required String messageId,
    required int readByCount,
    required bool isReadBySomeone,
  }) {
    final chatIndex = getChatIndex(chatId);
    if (chatIndex < 0 || messageId.isEmpty) return;
    final chat = state[chatIndex];
    final messageIndex =
        chat.messages.indexWhere((message) => message.id == messageId);
    if (messageIndex < 0) return;
    final current = chat.messages[messageIndex];
    final normalizedCount = readByCount < 0 ? 0 : readByCount;
    final normalizedSeen = isReadBySomeone || normalizedCount > 0;
    if (current.readByCount == normalizedCount &&
        current.isReadBySomeone == normalizedSeen) {
      return;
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
  }

  Future<void> addReceivedMessage(Map<String, dynamic> response) async {
    var chatId = response["chatId"] as String;
    final chatIndex = getChatIndex(chatId);
    var chat = chatIndex >= 0 ? state[chatIndex] : null;

    final msgId = response['id'] as String;

    if (chat == null) {
      chat = await ref.read(chattingControllerProvider).getChat(chatId);
      state.insert(0, chat);
    }

    final msgIndex = chat.messages.indexWhere((msg) => msg.id == msgId);
    if (msgIndex != -1) return;

    Map<String, MessageState> userStates = {
      ref.read(userProvider)!.id!: MessageState.read
    };
    MessageContent? content;
    MessageContentType contentType =
        MessageContentType.getType(response['contentType'] ?? 'text');

    final encryptionService = EncryptionService.instance;

    String text = encryptionService.decrypt(
      chatType: chat.type,
      msg: response['content'],
      encryptionKey: chat.encryptionKey,
      initializationVector: chat.initializationVector,
    );

    // todo: needs to be modified to match the response fields
    // todo(marwan): add file name instead of content

    if (chat.isFiltered && response['isAppropriate'] == false) {
      text = 'This message has inappropriate content.';
    }

    content = createMessageContent(
      contentType: contentType,
      text: text,
      fileName: text,
      mediaUrl: response['media'],
    );

    final msg = MessageModel(
      id: msgId,
      senderId: response['senderId'],
      messageContentType: contentType,
      messageType: MessageType.getType(response['type'] ?? 'unknown'),
      content: content,
      timestamp: response['timestamp'] == null
          ? DateTime.parse(response['timestamp'])
          : DateTime.now(),
      userStates: userStates,
      parentMessage: response['parentMessageId'],
      isPinned: response['isPinned'],
      isForward: response['isForward'],
      isAppropriate: response['isAppropriate'],
    );

    chat.messages.add(msg);

    _moveChatToFront(chatIndex, chat);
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
    chat.messages[msgIndex] = chat.messages[msgIndex].copyWith(isPinned: isPinned);
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(),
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

  /// Removes a message without mutating the existing ChatModel or its list.
  /// This is important because ChatModel uses deep equality in Riverpod selectors;
  /// an in-place removeAt() can make the old and new snapshots compare equal.
  void deleteMessage(String msgId, String chatId) {
    if (msgId.isEmpty) return;
    final chatIndex = getChatIndex(chatId);
    if (chatIndex < 0) return;
    final chat = state[chatIndex];
    final updatedMessages = chat.messages
        .where((message) => message.id != msgId && message.localId != msgId)
        .toList(growable: false);
    if (updatedMessages.length == chat.messages.length) return;
    state = [
      ...state.sublist(0, chatIndex),
      chat.copyWith(messages: updatedMessages),
      ...state.sublist(chatIndex + 1),
    ];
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
    final chat = state[chatIndex];
    // Find the msg with the specified ID
    final msgIndex = chat.messages.indexWhere(
        (msg) => msg.localId == messageLocalId || msg.id == messageLocalId);

    if (msgIndex != -1) {
      final MessageModel message = chat.messages[msgIndex];

      debugPrint("Updating the file path to $filePath");
      final updatedMessage = updateMessageIfFileMissing(message, filePath);

      chat.messages[msgIndex] =
          chat.messages[msgIndex].copyWith(content: updatedMessage.content);
      debugPrint(
          "hmmmmmm  ${chat.messages[msgIndex].content?.toJson()["filePath"]}");
      state = List.from(state); // Update the state to trigger a rebuild
    }
  }

  void muteChat(String chatId, int muteUntilSeconds) {
    final chatIndex = getChatIndex(chatId);
    final chat = state[chatIndex];
    DateTime? muteUntil = muteUntilSeconds == -1
        ? null
        : DateTime.now().add(Duration(seconds: muteUntilSeconds));

    chat.copyWith(isMuted: true, muteUntil: muteUntil);
    state = List.from(state);
  }

  void unmuteChat(String chatId) {
    final chatIndex = getChatIndex(chatId);
    final chat = state[chatIndex];
    chat.copyWith(isMuted: false, muteUntil: null);
    state = List.from(state);
  }

  void updateDraft(String chatId, String draft) {
    final chatIndex = getChatIndex(chatId);
    final chat = state[chatIndex];
    chat.copyWith(draft: draft);
    state = List.from(state);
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
