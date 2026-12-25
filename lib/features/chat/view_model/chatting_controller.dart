import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mime/mime.dart';
import 'package:hive/hive.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';
import 'package:telware_cross_platform/core/mock/constants_mock.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/providers/token_provider.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/services/socket_service.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/core/services/media/zenora_media_processor.dart';
import 'package:telware_cross_platform/features/groups/repository/zenora_room_repository.dart';

import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/models/sticker_models.dart';

import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/models/message_event_models.dart';
import 'package:telware_cross_platform/features/chat/providers/call_provider.dart';
import 'package:telware_cross_platform/features/chat/repository/chat_local_repository.dart';
import 'package:telware_cross_platform/features/chat/repository/chat_remote_repository.dart';
import 'package:telware_cross_platform/features/chat/utils/pinned_chat_order.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_message_cache_policy.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_channel_composer_policy.dart';
import 'package:telware_cross_platform/core/constants/server_constants.dart';
import 'package:telware_cross_platform/features/chat/services/chat_mocking_service.dart';
import 'package:telware_cross_platform/features/chat/services/encryption_service.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/chat/view_model/event_handler.dart';

part 'chatting_controller.g.dart';

@Riverpod(keepAlive: true)
ChattingController chattingController(Ref ref) {
  final remoteRepo = ChatRemoteRepository(
    dio: Dio(CHAT_BASE_OPTIONS),
  );

  final localRepo = ChatLocalRepository(
      chatsBox: Hive.box<List>('chats-box'),
      eventsBox: Hive.box<List>('chatting-events-box'),
      otherUsersBox: Hive.box<Map>('other-users-box'));

  return ChattingController(
    localRepository: localRepo,
    remoteRepository: remoteRepo,
    ref: ref,
  );
}

class ChattingController {
  // todo: transform this into a NotifierProvider
  late final EventHandler _eventHandler;
  final ChatRemoteRepository _remoteRepository;
  final ChatLocalRepository _localRepository;
  String? _lastOpenedChatId;
  final Ref _ref;
  List<Map<String, dynamic>> unreadMsgsQuery = [];
  bool isProcessingUnreadMsgs = false;
  bool _didFetchZenoraRooms = false;
  bool _isFetchingRooms = false;
  bool _lastRoomsRefreshSucceeded = false;
  Future<ChatModel?>? _savedMessagesOpenRequest;
  final Set<String> _publicRoomPreviewIds = <String>{};
  bool _roomsRefreshRequested = false;
  Completer<void>? _queuedRoomsRefreshCompleter;
  Timer? _roomsRefreshTimer;
  final Set<String> _historyFetchInProgress = <String>{};
  final Set<String> _messageSyncInProgress = <String>{};
  final Set<String> _textSendInProgress = <String>{};
  final Map<String, int> _pinMutationEventCursors = <String, int>{};
  final Set<String> _pinMutationSyncInProgress = <String>{};
  final Set<String> _videoNoteSendInProgress = <String>{};
  final Map<String, CancelToken> _videoNoteUploadCancelTokens = <String, CancelToken>{};
  final Map<String, int> _videoNoteUploadLastProgress = <String, int>{};
  final Set<String> _videoSendInProgress = <String>{};
  final Map<String, CancelToken> _videoUploadCancelTokens = <String, CancelToken>{};
  final Map<String, int> _videoUploadLastProgress = <String, int>{};
  final Set<String> _voiceSendInProgress = <String>{};
  final Map<String, CancelToken> _voiceUploadCancelTokens = <String, CancelToken>{};
  final Map<String, int> _voiceUploadLastProgress = <String, int>{};
  final Set<String> _photoSendInProgress = <String>{};
  final Map<String, CancelToken> _photoUploadCancelTokens = <String, CancelToken>{};
  final Map<String, int> _photoUploadLastProgress = <String, int>{};
  static const int _maxConcurrentDocumentUploads = 2;
  int _activeDocumentUploads = 0;
  final Queue<Completer<void>> _documentUploadWaiters = Queue<Completer<void>>();
  final Set<String> _documentSendInProgress = <String>{};
  final Map<String, CancelToken> _documentUploadCancelTokens = <String, CancelToken>{};
  final Map<String, int> _documentUploadLastProgress = <String, int>{};
  final Map<String, CancelToken> _albumUploadCancelTokens = <String, CancelToken>{};
  final Map<String, int> _albumUploadLastProgress = <String, int>{};
  final Set<String> _stickerSendInProgress = <String>{};
  final Set<String> _gifSendInProgress = <String>{};
  final Set<String> _albumSendInProgress = <String>{};
  final Map<String, Timer> _mediaRetryTimers = <String, Timer>{};
  final String _mediaRetryProcessId = const Uuid().v4();
  final Set<String> _textEditInProgress = <String>{};
  final Set<String> _groupReadStateSyncInProgress = <String>{};
  final Map<String, Future<void>> _reactionRequestQueues =
      <String, Future<void>>{};
  bool _roomCreationInProgress = false;
  final Map<String, String> _roomCreationRequestIds = <String, String>{};
  final Map<String, int> _lastSyncedMessageIds = <String, int>{};
  final Map<String, bool> _hasMoreNewerHistory = <String, bool>{};
  final Map<String, int> _newerHistoryCursors = <String, int>{};
  int _roomsGeneration = 0;
  static const Duration _roomsRefreshInterval = Duration(seconds: 4);

  ChattingController({
    required ChatRemoteRepository remoteRepository,
    required ChatLocalRepository localRepository,
    required Ref ref,
  })  : _remoteRepository = remoteRepository,
        _localRepository = localRepository,
        _ref = ref {
    EventHandler.config(
        controller: this,
        socket: SocketService.instance,
        userId: _ref.read(userProvider)!.id!,
        sessionId: _ref.read(tokenProvider)!);
    _eventHandler = EventHandler.instance;
  }

  DateTime _chatSortTimestamp(ChatModel chat) {
    if (chat.lastMessageTimestamp != null) return chat.lastMessageTimestamp!;
    if (chat.messages.isNotEmpty) return chat.messages.last.timestamp;
    return chat.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
  }

  int _compareChats(ChatModel a, ChatModel b) {
    if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
    if (a.isPinned && b.isPinned && a.pinOrder != b.pinOrder) {
      if (a.pinOrder == 0) return 1;
      if (b.pinOrder == 0) return -1;
      return a.pinOrder.compareTo(b.pinOrder);
    }
    return _chatSortTimestamp(b).compareTo(_chatSortTimestamp(a));
  }

  List<MessageModel> _mergeCachedMessages(
    List<MessageModel> cached,
    List<MessageModel> latestPreview, {
    int clearedBeforeMessageId = 0,
  }) {
    // The rooms snapshot is authoritative for viewer-relative DM deletion.
    // Never let an older Hive snapshot resurrect messages at/below this boundary.
    final merged = filterCachedMessagesAfterWatermark(
      cached,
      clearedBeforeMessageId,
    );
    for (final incoming in latestPreview) {
      final index = merged.indexWhere((message) =>
          (incoming.id != null && message.id == incoming.id) ||
          (incoming.localId?.isNotEmpty == true &&
              message.localId == incoming.localId));
      if (index < 0) {
        merged.add(incoming);
      } else {
        // rooms.php is a preview source, not message history. Once a message
        // exists locally, only messages_fetch.php may replace its canonical
        // content and metadata (system/reply/forward/reaction/sender identity).
        continue;
      }
    }
    // Room-list refreshes contain only a latest-message preview. Preserve the
    // canonical ID order of the already-loaded Zenora history when merging
    // that preview; timestamps can collide and must not reshuffle old pages.
    final persistedMessages = <MessageModel>[];
    final pendingMessages = <MessageModel>[];
    for (final message in merged) {
      final id = int.tryParse(message.id ?? '');
      if (id != null && id > 0) {
        persistedMessages.add(message);
      } else {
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


  List<MessageModel> _applyPrivateReadStateToMessages(
    List<MessageModel> messages,
    ChatModel chat,
    String currentUserId,
  ) {
    if (chat.type != ChatType.private || chat.otherLastReadId <= 0) {
      return messages;
    }
    final peerId = chat.userIds.firstWhere(
      (id) => id.isNotEmpty && id != currentUserId,
      orElse: () => '',
    );
    if (peerId.isEmpty) return messages;
    return messages.map((message) {
      if (message.senderId != currentUserId) return message;
      final messageId = int.tryParse(message.id ?? '') ?? 0;
      if (messageId <= 0) return message;
      final states = Map<String, MessageState>.from(message.userStates);
      states[peerId] = messageId <= chat.otherLastReadId
          ? MessageState.read
          : MessageState.sent;
      return message.copyWith(userStates: states);
    }).toList(growable: false);
  }

  ChatModel _applyPrivateReadStateToChat(ChatModel chat, String currentUserId) {
    final messages = _applyPrivateReadStateToMessages(
      chat.messages,
      chat,
      currentUserId,
    );
    return chat.copyWith(messages: messages);
  }

  void _startRoomsRefresh() {
    if (USE_MOCK_DATA || _ref.read(tokenProvider) == null) return;
    _roomsRefreshTimer?.cancel();
    _roomsRefreshTimer = Timer.periodic(_roomsRefreshInterval, (_) {
      if (_isFetchingRooms || _ref.read(tokenProvider) == null) return;
      unawaited(getUserChats());
    });
  }

  Future<void> _persistCurrentZenoraChats() async {
    final userId = _ref.read(userProvider)?.id;
    if (userId == null) return;
    final persistentChats = _ref
        .read(chatsViewModelProvider)
        .where((chat) => !_publicRoomPreviewIds.contains(chat.id))
        .toList(growable: false);
    await _localRepository.setChats(persistentChats, userId);
  }

  static const int _maxAutomaticMediaAttempts = 5;
  static const List<Duration> _automaticMediaRetryDelays = <Duration>[
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 20),
  ];

  String _mediaRetryStorageKey(String chatId, String localMessageId) {
    final userId = _ref.read(userProvider)?.id ?? '0';
    return 'zenora_media_retry:$userId:$chatId:$localMessageId';
  }

  Map<String, dynamic> _readMediaRetryState(String chatId, String localMessageId) {
    if (!Hive.isBoxOpen('zenora-session')) return <String, dynamic>{};
    final raw = Hive.box('zenora-session')
        .get(_mediaRetryStorageKey(chatId, localMessageId));
    if (raw is Map) {
      return raw.map((key, value) => MapEntry(key.toString(), value));
    }
    return <String, dynamic>{};
  }

  Future<int> _beginAutomaticMediaAttempt({
    required String chatId,
    required String localMessageId,
  }) async {
    if (!Hive.isBoxOpen('zenora-session')) return 1;
    final box = Hive.box('zenora-session');
    final key = _mediaRetryStorageKey(chatId, localMessageId);
    final state = _readMediaRetryState(chatId, localMessageId);
    var attempts = int.tryParse((state['attempt_count'] ?? 0).toString()) ?? 0;
    final inProgress = state['in_progress'] == true;
    final previousProcessId = (state['process_id'] ?? '').toString();
    final staleInProgress = inProgress &&
        previousProcessId.isNotEmpty &&
        previousProcessId != _mediaRetryProcessId;
    if (inProgress && !staleInProgress) return 0;

    if (attempts >= _maxAutomaticMediaAttempts && !staleInProgress) {
      final chat = _ref.read(chatsViewModelProvider.notifier).getChatById(chatId);
      MessageModel? pending;
      if (chat != null) {
        for (final candidate in chat.messages) {
          if (candidate.localId == localMessageId && candidate.id == null) {
            pending = candidate;
            break;
          }
        }
      }
      final content = pending?.content;
      final stillFailed = content is ImageContent ? content.uploadFailed
          : content is VideoContent ? content.uploadFailed
          : content is AudioContent ? content.uploadFailed
          : content is DocumentContent ? content.uploadFailed
          : false;
      // Manual Retry clears the failed UI state before invoking this method.
      if (stillFailed) return 0;
      attempts = 0;
    }
    // A transfer interrupted by process death is resumed as the same attempt;
    // a completed failure starts the next attempt.
    final nextAttempt = staleInProgress ? attempts : attempts + 1;
    if (nextAttempt <= 0) return 0;
    await box.put(key, <String, dynamic>{
      ...state,
      'attempt_count': nextAttempt,
      'in_progress': true,
      'process_id': _mediaRetryProcessId,
      'next_retry_at': 0,
      'last_attempt_at': DateTime.now().millisecondsSinceEpoch,
    });
    return nextAttempt;
  }

  bool _isAutomaticMediaRetryDue(String chatId, String localMessageId) {
    final state = _readMediaRetryState(chatId, localMessageId);
    if (state.isEmpty) return true;
    final attempts = int.tryParse((state['attempt_count'] ?? 0).toString()) ?? 0;
    final inProgress = state['in_progress'] == true;
    final processId = (state['process_id'] ?? '').toString();
    if (inProgress) return processId != _mediaRetryProcessId;
    if (attempts >= _maxAutomaticMediaAttempts) return false;
    final nextRetryAt = int.tryParse((state['next_retry_at'] ?? 0).toString()) ?? 0;
    return nextRetryAt <= DateTime.now().millisecondsSinceEpoch;
  }

  /// Durable final failure check used by the outgoing message metadata UI.
  /// Transfer flags on media content are intentionally transient in Hive.
  bool hasFinalMediaSendFailure(String chatId, String localMessageId) {
    final state = _readMediaRetryState(chatId, localMessageId);
    final attempts = int.tryParse((state['attempt_count'] ?? 0).toString()) ?? 0;
    final nextRetryAt = int.tryParse((state['next_retry_at'] ?? 0).toString()) ?? 0;
    return attempts >= _maxAutomaticMediaAttempts &&
        state['in_progress'] != true &&
        nextRetryAt == 0 &&
        (state['last_error'] ?? '').toString().trim().isNotEmpty;
  }

  Future<void> discardPendingMediaMessage({
    required String chatId,
    required String localMessageId,
  }) async {
    _ref.read(chatsViewModelProvider.notifier)
        .removeLocalMessage(chatId, localMessageId);
    await _clearAutomaticMediaRetry(chatId, localMessageId);
    await _persistCurrentZenoraChats();
  }

  Future<void> _clearAutomaticMediaRetry(String chatId, String localMessageId) async {
    final key = '$chatId:$localMessageId';
    _mediaRetryTimers.remove(key)?.cancel();
    if (!Hive.isBoxOpen('zenora-session')) return;
    await Hive.box('zenora-session')
        .delete(_mediaRetryStorageKey(chatId, localMessageId));
  }

  void _scheduleAutomaticMediaRetry({
    required String chatId,
    required String localMessageId,
    required Duration delay,
  }) {
    final key = '$chatId:$localMessageId';
    _mediaRetryTimers.remove(key)?.cancel();
    _mediaRetryTimers[key] = Timer(delay, () {
      _mediaRetryTimers.remove(key);
      if (_isAutomaticMediaRetryDue(chatId, localMessageId)) {
        unawaited(_retryPendingZenoraMediaMessage(
          chatId: chatId,
          localMessageId: localMessageId,
        ));
      }
    });
  }

  /// Restores a persisted retry deadline when the app is opened after a
  /// process death. It does not consume an attempt while the deadline remains.
  void _restoreAutomaticMediaRetry(String chatId, String localMessageId) {
    final state = _readMediaRetryState(chatId, localMessageId);
    if (state.isEmpty) return;
    final attempts = int.tryParse((state['attempt_count'] ?? 0).toString()) ?? 0;
    final inProgress = state['in_progress'] == true;
    final processId = (state['process_id'] ?? '').toString();
    if (attempts <= 0 ||
        (attempts >= _maxAutomaticMediaAttempts && !inProgress) ||
        (inProgress && processId == _mediaRetryProcessId)) {
      return;
    }
    final nextRetryAt = int.tryParse((state['next_retry_at'] ?? 0).toString()) ?? 0;
    final remainingMs = nextRetryAt - DateTime.now().millisecondsSinceEpoch;
    if (inProgress || remainingMs <= 0) {
      // The room sync loop will resume due or interrupted operations using
      // their existing operation ID and current attempt number.
      return;
    }
    _scheduleAutomaticMediaRetry(
      chatId: chatId,
      localMessageId: localMessageId,
      delay: Duration(milliseconds: remainingMs),
    );
  }

  Future<void> _retryPendingZenoraMediaMessage({
    required String chatId,
    required String localMessageId,
  }) async {
    final chat = _ref.read(chatsViewModelProvider.notifier).getChatById(chatId);
    if (chat == null) return;
    MessageModel? pending;
    for (final candidate in chat.messages) {
      if (candidate.localId == localMessageId && candidate.id == null) {
        pending = candidate;
        break;
      }
    }
    if (pending == null) return;
    final content = pending.content;
    if (content is ImageContent) {
      final items = content.mediaItems ?? const <Map<String, dynamic>>[];
      if (items.length > 1) {
        final paths = items
            .map((item) => (item['filePath'] ?? item['file_path'] ?? '').toString().trim())
            .toList(growable: false);
        final durations = items
            .map((item) => int.tryParse((item['duration'] ?? '0').toString()) ?? 0)
            .toList(growable: false);
        if (paths.every((path) => path.isNotEmpty)) {
          await sendPhotoAlbum(
            chatId: chatId,
            filePaths: paths,
            caption: content.caption ?? '',
            replyToMessageId: pending.parentMessage,
            durationsSeconds: durations,
            localMessageId: localMessageId,
          );
        }
      } else {
        await _sendPendingZenoraPhotoMessage(
          chatId: chatId,
          localMessageId: localMessageId,
        );
      }
    } else if (content is VideoContent && content.isVideoNote) {
      final path = (content.filePath ?? '').trim();
      if (path.isNotEmpty) {
        await sendVideoNote(
          chatId: chatId,
          filePath: path,
          fileName: content.fileName,
          caption: content.caption ?? '',
          durationSeconds: content.duration ?? 0,
          replyToMessageId: pending.parentMessage,
          localMessageId: localMessageId,
        );
      }
    } else if (content is VideoContent) {
      await _sendPendingZenoraVideoMessage(
        chatId: chatId,
        localMessageId: localMessageId,
      );
    } else if (content is AudioContent) {
      await _sendPendingZenoraVoiceMessage(
        chatId: chatId,
        localMessageId: localMessageId,
      );
    } else if (content is DocumentContent) {
      await _sendPendingZenoraDocumentMessage(
        chatId: chatId,
        localMessageId: localMessageId,
      );
    }
  }

  Future<void> _handleAutomaticMediaFailure({
    required String chatId,
    required String localMessageId,
    required int attemptNumber,
    required String error,
    int? statusCode,
  }) async {
    final upper = error.toUpperCase();
    const permanentMarkers = <String>[
      'TOO_LARGE', 'ALBUM_TOO_LARGE', 'MIME_NOT_ALLOWED', 'INVALID',
      'FORBIDDEN', 'BANNED', 'MUTED', 'READONLY', 'DM_BLOCKED',
      'ROOM_BLOCKED', 'CHANNEL_POSTING_FORBIDDEN', 'ROOM_MESSAGES_DISABLED',
      'ROOM_PHOTOS_DISABLED', 'ROOM_VIDEOS_DISABLED', 'UPLOAD_NOT_FOUND',
      'FILE_NOT_FOUND', 'UNAUTHORIZED', 'HTTP 401', 'HTTP 403', 'HTTP 413',
      'HTTP 415', 'HTTP 422',
    ];
    final permanentStatus = statusCode != null &&
        <int>{400, 401, 403, 404, 413, 415, 422}.contains(statusCode);
    final permanent = permanentStatus || permanentMarkers.any(upper.contains);
    final canRetry = !permanent && attemptNumber < _maxAutomaticMediaAttempts;
    final retryDelay = canRetry
        ? _automaticMediaRetryDelays[(attemptNumber - 1)
            .clamp(0, _automaticMediaRetryDelays.length - 1)]
        : Duration.zero;
    if (Hive.isBoxOpen('zenora-session')) {
      final key = _mediaRetryStorageKey(chatId, localMessageId);
      final state = _readMediaRetryState(chatId, localMessageId);
      await Hive.box('zenora-session').put(key, <String, dynamic>{
        ...state,
        'attempt_count': canRetry ? attemptNumber : _maxAutomaticMediaAttempts,
        'in_progress': false,
        'next_retry_at': canRetry
            ? DateTime.now().add(retryDelay).millisecondsSinceEpoch
            : 0,
        'last_error': error,
      });
    }

    final notifier = _ref.read(chatsViewModelProvider.notifier);
    final chat = notifier.getChatById(chatId);
    MessageModel? message;
    if (chat != null) {
      for (final candidate in chat.messages) {
        if (candidate.localId == localMessageId) {
          message = candidate;
          break;
        }
      }
    }
    final content = message?.content;
    final showFinalError = !canRetry;
    if (content is ImageContent) {
      notifier.updateImageUploadState(
        chatId: chatId, localMessageId: localMessageId, progress: 0,
        isUploading: false, uploadFailed: showFinalError, uploadError: error,
      );
    } else if (content is VideoContent && content.isVideoNote) {
      notifier.updateVideoNoteUploadState(
        chatId: chatId, localMessageId: localMessageId, progress: 0,
        isUploading: false, uploadFailed: showFinalError, uploadError: error,
      );
    } else if (content is VideoContent) {
      notifier.updateVideoUploadState(
        chatId: chatId, localMessageId: localMessageId, progress: 0,
        isUploading: false, uploadFailed: showFinalError, uploadError: error,
      );
    } else if (content is AudioContent) {
      notifier.updateVoiceUploadState(
        chatId: chatId, localMessageId: localMessageId, progress: 0,
        isUploading: false, uploadFailed: showFinalError, uploadError: error,
      );
    } else if (content is DocumentContent) {
      notifier.updateDocumentUploadState(
        chatId: chatId, localMessageId: localMessageId, progress: 0,
        isUploading: false, uploadFailed: showFinalError, uploadError: error,
      );
    }
    await _persistCurrentZenoraChats();
    if (canRetry) {
      _scheduleAutomaticMediaRetry(
        chatId: chatId,
        localMessageId: localMessageId,
        delay: retryDelay,
      );
    } else {
      _mediaRetryTimers.remove('$chatId:$localMessageId')?.cancel();
    }
  }


  /// Adds a public non-member room to the live provider only. It is intentionally
  /// excluded from Hive until Zenora confirms membership.
  void registerPublicRoomPreview(ChatModel chat) {
    final roomId = (chat.id ?? '').trim();
    if (roomId.isEmpty ||
        !const {ChatType.group, ChatType.channel}.contains(chat.type)) {
      throw const ZenoraApiException('ROOM_PREVIEW_INVALID', 422);
    }
    _publicRoomPreviewIds.add(roomId);
    final current = List<ChatModel>.from(_ref.read(chatsViewModelProvider));
    final index = current.indexWhere((item) => item.id == roomId);
    if (index >= 0) {
      current[index] = chat;
    } else {
      current.insert(0, chat);
    }
    _ref.read(chatsViewModelProvider.notifier).setChats(current);
  }

  /// Removes an ephemeral public preview when its existing ChatScreen closes.
  /// A room whose membership was confirmed is no longer marked as a preview.
  void closePublicRoomPreview(String roomId) {
    final normalized = roomId.trim();
    if (normalized.isEmpty || !_publicRoomPreviewIds.remove(normalized)) return;
    final remaining = _ref.read(chatsViewModelProvider)
        .where((chat) => chat.id != normalized)
        .toList(growable: false);
    _ref.read(chatsViewModelProvider.notifier).setChats(remaining);
  }

  Future<bool> refreshRoomsConfirmed() async {
    _lastRoomsRefreshSucceeded = false;
    await getUserChats(forceRefresh: true);
    return _lastRoomsRefreshSucceeded;
  }

  /// Ensures a Saved Messages room exists on the server, refreshes the
  /// canonical room snapshot and returns its ChatModel for navigation.
  /// Multiple taps share one in-flight request.
  Future<ChatModel?> ensureSavedMessagesChat() {
    final pending = _savedMessagesOpenRequest;
    if (pending != null) return pending;

    final request = _ensureSavedMessagesChat();
    _savedMessagesOpenRequest = request;
    return request.whenComplete(() {
      if (identical(_savedMessagesOpenRequest, request)) {
        _savedMessagesOpenRequest = null;
      }
    });
  }

  Future<ChatModel?> _ensureSavedMessagesChat() async {
    if (USE_MOCK_DATA) {
      for (final chat in _ref.read(chatsViewModelProvider)) {
        if (chat.isSavedMessages) return chat;
      }
      return null;
    }

    final generation = _roomsGeneration;
    final userId = _ref.read(userProvider)?.id;
    final opened = await ZenoraApiClient.instance.openSavedMessagesRoom();
    final roomId = int.tryParse((opened['room_id'] ?? '').toString()) ?? 0;
    if (roomId <= 0) {
      throw const ZenoraApiException('SAVED_MESSAGES_ROOM_ID_INVALID', 502);
    }
    if (generation != _roomsGeneration ||
        userId == null ||
        userId != _ref.read(userProvider)?.id) {
      return null;
    }

    await getUserChats(forceRefresh: true);
    if (generation != _roomsGeneration ||
        userId != _ref.read(userProvider)?.id) {
      return null;
    }
    if (!_lastRoomsRefreshSucceeded) {
      throw const ZenoraApiException('SAVED_MESSAGES_REFRESH_FAILED', 502);
    }

    final roomIdString = roomId.toString();
    for (final chat in _ref.read(chatsViewModelProvider)) {
      if (chat.id == roomIdString && chat.isSavedMessages) return chat;
    }
    for (final chat in _ref.read(chatsViewModelProvider)) {
      if (chat.isSavedMessages) return chat;
    }
    throw const ZenoraApiException('SAVED_MESSAGES_NOT_IN_ROOM_SNAPSHOT', 502);
  }

  /// Completes a public-room join and verifies the membership through a fresh
  /// rooms snapshot before converting the temporary preview into a real chat.
  Future<Map<String, dynamic>> joinPublicRoom({required int roomId}) async {
    if (USE_MOCK_DATA || roomId <= 0) {
      throw const ZenoraApiException('ROOM_JOIN_UNAVAILABLE', 409);
    }
    final result = await ZenoraApiClient.instance.joinRoom(roomId: roomId);
    if (result['join_request_pending'] == true) return result;

    final profile = await ZenoraApiClient.instance.fetchRoomProfile(roomId: roomId);
    final memberValue = profile['is_member'];
    final isMember = memberValue == true || memberValue.toString() == '1';
    if (!isMember) {
      throw const ZenoraApiException('ROOM_JOIN_NOT_CONFIRMED', 502);
    }
    final refreshed = await refreshRoomsConfirmed();
    if (!refreshed) {
      throw const ZenoraApiException('ROOM_JOINED_BUT_LIST_REFRESH_FAILED', 502);
    }
    final joinedChat = _ref.read(chatsViewModelProvider.notifier)
        .getChatById(roomId.toString());
    if (joinedChat == null) {
      throw const ZenoraApiException('ROOM_JOINED_BUT_CHAT_NOT_FOUND', 502);
    }
    _publicRoomPreviewIds.remove(roomId.toString());
    final userId = _ref.read(userProvider)?.id;
    if (userId != null) {
      await _localRepository.setChats(_ref.read(chatsViewModelProvider), userId);
    }
    return result;
  }

  /// Retries locally persisted optimistic sends and edits. The send local ID
  /// and edit operation ID are stable, so retrying after a timeout/restart
  /// cannot create a duplicate server post or apply the same edit twice.
  Future<void> _syncPendingZenoraOperations() async {
    if (USE_MOCK_DATA) return;
    final currentUserId = _ref.read(userProvider)?.id;
    if (currentUserId == null) return;

    final chats = List<ChatModel>.from(_ref.read(chatsViewModelProvider));
    for (final chat in chats) {
      final chatId = chat.id;
      if (chatId == null || chatId.isEmpty) continue;
      for (final message in List<MessageModel>.from(chat.messages)) {
        if (message.senderId != currentUserId) continue;
        if (message.id == null &&
            message.localId.isNotEmpty &&
            (message.content is ImageContent ||
                message.content is VideoContent ||
                message.content is AudioContent ||
                message.content is DocumentContent)) {
          _restoreAutomaticMediaRetry(chatId, message.localId);
        }
        if (message.id == null &&
            message.localId.isNotEmpty &&
            message.messageType == MessageType.normal &&
            message.messageContentType == MessageContentType.text &&
            message.content is TextContent) {
          await _sendPendingZenoraTextMessage(
            chatId: chatId,
            localMessageId: message.localId,
          );
        } else if (message.id == null &&
            message.localId.isNotEmpty &&
            message.messageType == MessageType.normal &&
            message.messageContentType == MessageContentType.video &&
            message.content is VideoContent &&
            (message.content as VideoContent).isVideoNote) {
          final videoNote = message.content as VideoContent;
          final localPath = (videoNote.filePath ?? '').trim();
          if (localPath.isNotEmpty && !videoNote.uploadFailed && !videoNote.isUploading &&
              _isAutomaticMediaRetryDue(chatId, message.localId)) {
            await sendVideoNote(
              chatId: chatId,
              filePath: localPath,
              fileName: videoNote.fileName,
              caption: videoNote.caption ?? '',
              durationSeconds: videoNote.duration ?? 0,
              replyToMessageId: message.parentMessage,
              localMessageId: message.localId,
            );
          }
        } else if (message.id == null &&
            message.localId.isNotEmpty &&
            message.messageType == MessageType.normal &&
            message.messageContentType == MessageContentType.video &&
            message.content is VideoContent &&
            !(message.content as VideoContent).isVideoNote) {
          final video = message.content as VideoContent;
          if ((video.filePath ?? '').trim().isNotEmpty &&
              !video.uploadFailed && !video.isUploading &&
              _isAutomaticMediaRetryDue(chatId, message.localId)) {
            await _sendPendingZenoraVideoMessage(
              chatId: chatId,
              localMessageId: message.localId,
            );
          }
        } else if (message.id == null &&
            message.localId.isNotEmpty &&
            message.messageType == MessageType.normal &&
            message.messageContentType == MessageContentType.image &&
            message.content is ImageContent &&
            ((message.content as ImageContent).mediaItems?.length ?? 0) <= 1) {
          final photo = message.content as ImageContent;
          if ((photo.filePath ?? '').trim().isNotEmpty &&
              !photo.uploadFailed && !photo.isUploading &&
              _isAutomaticMediaRetryDue(chatId, message.localId)) {
            await _sendPendingZenoraPhotoMessage(
              chatId: chatId,
              localMessageId: message.localId,
            );
          }
        } else if (message.id == null &&
            message.localId.isNotEmpty &&
            message.messageType == MessageType.normal &&
            message.messageContentType == MessageContentType.image &&
            message.content is ImageContent &&
            ((message.content as ImageContent).mediaItems?.length ?? 0) > 1) {
          final album = message.content as ImageContent;
          final mediaItems = album.mediaItems ?? const <Map<String, dynamic>>[];
          final paths = mediaItems
              .map((item) => (item['filePath'] ?? item['file_path'] ?? '').toString().trim())
              .toList(growable: false);
          final durations = mediaItems
              .map((item) => int.tryParse((item['duration'] ?? '0').toString()) ?? 0)
              .toList(growable: false);
          if (!album.uploadFailed && !album.isUploading &&
              paths.length == mediaItems.length &&
              paths.every((path) => path.isNotEmpty) &&
              _isAutomaticMediaRetryDue(chatId, message.localId)) {
            await sendPhotoAlbum(
              chatId: chatId,
              filePaths: paths,
              caption: album.caption ?? '',
              replyToMessageId: message.parentMessage,
              durationsSeconds: durations,
              localMessageId: message.localId,
            );
          }
        } else if (message.id == null &&
            message.localId.isNotEmpty &&
            message.messageType == MessageType.normal &&
            message.messageContentType == MessageContentType.file &&
            message.content is DocumentContent) {
          final document = message.content as DocumentContent;
          if ((document.filePath ?? '').trim().isNotEmpty &&
              !document.uploadFailed && !document.isUploading &&
              _isAutomaticMediaRetryDue(chatId, message.localId)) {
            await _sendPendingZenoraDocumentMessage(
              chatId: chatId,
              localMessageId: message.localId,
            );
          }
        } else if (message.id == null &&
            message.localId.isNotEmpty &&
            message.messageType == MessageType.normal &&
            message.messageContentType == MessageContentType.audio &&
            message.content is AudioContent) {
          final voice = message.content as AudioContent;
          if ((voice.filePath ?? '').trim().isNotEmpty &&
              !voice.uploadFailed && !voice.isUploading &&
              _isAutomaticMediaRetryDue(chatId, message.localId)) {
            await _sendPendingZenoraVoiceMessage(
              chatId: chatId,
              localMessageId: message.localId,
            );
          }
        } else if (message.id != null && message.editPending) {
          await _sendPendingZenoraEdit(
            chatId: chatId,
            messageId: message.id!,
          );
        }
      }
    }
  }

  Future<void> _sendPendingZenoraTextMessage({
    required String chatId,
    required String localMessageId,
  }) async {
    if (USE_MOCK_DATA) return;
    final key = '$chatId:$localMessageId';
    if (!_textSendInProgress.add(key)) return;
    try {
      final chat =
          _ref.read(chatsViewModelProvider.notifier).getChatById(chatId);
      if (chat == null) return;
      MessageModel? pendingMessage;
      for (final candidate in chat.messages) {
        if (candidate.localId == localMessageId) {
          pendingMessage = candidate;
          break;
        }
      }
      if (pendingMessage == null ||
          pendingMessage.id != null ||
          pendingMessage.senderId != _ref.read(userProvider)?.id ||
          pendingMessage.messageType != MessageType.normal ||
          pendingMessage.messageContentType != MessageContentType.text ||
          pendingMessage.content is! TextContent) {
        return;
      }

      final sendResult = await _remoteRepository.sendTextMessage(
        chatId: chatId,
        text: pendingMessage.content!.getContent(),
        clientMessageId: pendingMessage.localId,
        replyToMessageId: pendingMessage.parentMessage,
      );
      if (sendResult.appError != null || sendResult.message == null) {
        debugPrint('Zenora text send remains pending: ${sendResult.appError}');
        return;
      }
      final serverMessageId =
          (sendResult.message!['message_id'] ??
                  sendResult.message!['id'] ??
                  '')
              .toString();
      if (serverMessageId.isEmpty || serverMessageId == '0') {
        debugPrint('Zenora accepted text send without a usable message ID.');
        return;
      }
      await updateMessageId(
        msgId: serverMessageId,
        msgLocalId: localMessageId,
        chatId: chatId,
        isAppropriate: true,
      );
    } finally {
      _textSendInProgress.remove(key);
    }
  }

  Future<void> _sendPendingZenoraEdit({
    required String chatId,
    required String messageId,
  }) async {
    if (USE_MOCK_DATA) return;
    final key = '$chatId:$messageId';
    if (!_textEditInProgress.add(key)) return;
    try {
      final chat =
          _ref.read(chatsViewModelProvider.notifier).getChatById(chatId);
      if (chat == null) return;
      MessageModel? pendingMessage;
      for (final candidate in chat.messages) {
        if (candidate.id == messageId) {
          pendingMessage = candidate;
          break;
        }
      }
      if (pendingMessage == null ||
          !pendingMessage.editPending ||
          pendingMessage.editOperationId == null ||
          pendingMessage.content is! TextContent) {
        return;
      }

      final editText = pendingMessage.content!.getContent();
      final editResult = await _remoteRepository.editTextMessage(
        chatId: chatId,
        messageId: messageId,
        text: editText,
        expectedEditVersion: pendingMessage.editVersion,
        operationId: pendingMessage.editOperationId!,
      );
      if (editResult.appError != null || editResult.message == null) {
        final statusCode = editResult.appError?.code;
        debugPrint('Zenora text edit remains pending: ${editResult.appError}');
        if (statusCode == 409) {
          await _reconcileZenoraEditConflict(chatId, pendingMessage);
        } else if (statusCode != null &&
            statusCode != 401 &&
            statusCode != 408 &&
            statusCode != 429 &&
            statusCode >= 400 &&
            statusCode < 500) {
          // Keep the durable edit while authentication/network throttling is
          // temporary; permanent permission/validation errors are rolled back.
          await _rollbackZenoraEdit(chatId, pendingMessage);
        }
        return;
      }

      final response = editResult.message!;
      final acknowledged = pendingMessage.copyWith(
        content: TextContent((response['text'] ?? editText).toString()),
        isEdited: true,
        editVersion: int.tryParse((response['edit_version'] ?? '').toString()) ??
            pendingMessage.editVersion + 1,
        editPending: false,
        clearEditOperation: true,
      );
      _ref.read(chatsViewModelProvider.notifier).replaceMessage(
            chatId: chatId,
            message: acknowledged,
          );
      await _persistCurrentZenoraChats();
    } finally {
      _textEditInProgress.remove(key);
    }
  }

  Future<void> _reconcileZenoraEditConflict(
    String chatId,
    MessageModel pendingMessage,
  ) async {
    final currentChat =
        _ref.read(chatsViewModelProvider.notifier).getChatById(chatId);
    final sessionId = _ref.read(tokenProvider);
    final messageId = int.tryParse(pendingMessage.id ?? '');
    if (currentChat == null || sessionId == null || messageId == null) {
      await _rollbackZenoraEdit(chatId, pendingMessage);
      return;
    }

    final response = await _remoteRepository.loadOldMsgs(
      sessionId: sessionId,
      chatId: chatId,
      encryptionKey: currentChat.encryptionKey ?? '',
      initializationVector: currentChat.initializationVector ?? '',
      chatType: currentChat.type,
      count: 1,
      pageMsgId: (messageId + 1).toString(),
      isFiltered: currentChat.isFiltered,
    );
    MessageModel? canonicalMessage;
    if (response.appError == null) {
      for (final candidate in response.messages) {
        if (candidate.id == pendingMessage.id) {
          canonicalMessage = candidate;
          break;
        }
      }
    }
    if (canonicalMessage != null) {
      _ref.read(chatsViewModelProvider.notifier).replaceMessage(
            chatId: chatId,
            message: canonicalMessage,
          );
      await _persistCurrentZenoraChats();
    } else {
      await _rollbackZenoraEdit(chatId, pendingMessage);
    }
  }

  Future<void> _rollbackZenoraEdit(
    String chatId,
    MessageModel pendingMessage,
  ) async {
    final restored = pendingMessage.copyWith(
      content: TextContent(pendingMessage.editOriginalText ?? ''),
      isEdited: pendingMessage.editVersion > 1,
      editPending: false,
      clearEditOperation: true,
    );
    _ref.read(chatsViewModelProvider.notifier).replaceMessage(
          chatId: chatId,
          message: restored,
        );
    await _persistCurrentZenoraChats();
  }

  Future<void> getUserChats({bool forceRefresh = false}) async {
    if (USE_MOCK_DATA) return;
    _lastRoomsRefreshSucceeded = false;
    if (_isFetchingRooms) {
      if (!forceRefresh) return;
      _roomsRefreshRequested = true;
      final completer =
          _queuedRoomsRefreshCompleter ??= Completer<void>();
      await completer.future;
      return;
    }
    final token = _ref.read(tokenProvider);
    final currentUser = _ref.read(userProvider);
    final currentUserId = currentUser?.id;
    if (token == null || currentUser == null || currentUserId == null) return;

    _isFetchingRooms = true;
    final generation = _roomsGeneration;
    try {
      final response = await _remoteRepository.getUserChats(
        token,
        currentUserId,
        currentUser.isAdmin,
      );
      if (generation != _roomsGeneration) return;
      if (response.appError != null) {
        debugPrint('Zenora chat-list refresh failed: ${response.appError}');
        if (response.appError!.code == 401) {
          _roomsRefreshTimer?.cancel();
          _roomsRefreshTimer = null;
        }
        // Never replace a complete cached snapshot with an empty error result.
        return;
      }

      final userId = currentUser.id!;
      final cachedChats = _localRepository.getChats(userId);
      final cachedById = <String, ChatModel>{
        for (final cached in cachedChats)
          if (cached.id != null) cached.id!: cached,
      };
      // The room-list endpoint only returns the latest preview, not history
      // pagination state. Prefer the live in-memory conversation over Hive so
      // a background room refresh cannot reset nextPage while the user scrolls.
      final liveChats = _ref.read(chatsViewModelProvider);
      final liveById = <String, ChatModel>{
        for (final live in liveChats)
          if (live.id != null) live.id!: live,
      };

      final updatedChats = response.chats.map((remoteChat) {
        final localChat =
            liveById[remoteChat.id] ?? cachedById[remoteChat.id];
        if (localChat == null) {
          return _applyPrivateReadStateToChat(remoteChat, currentUserId);
        }

        final mergedMessages = _mergeCachedMessages(
          localChat.messages,
          remoteChat.messages,
          clearedBeforeMessageId: remoteChat.clearedBeforeMessageId,
        );
        final isBlocked = remoteChat.blockedMe || remoteChat.blockedByMe;
        final mergedChat = remoteChat.copyWith(
          messages: mergedMessages,
          // Preserve the opaque history cursor/sentinel owned by messages_fetch.
          // rooms.php snapshots do not contain this field.
          nextPage: localChat.nextPage,
          photo: isBlocked ? null : (remoteChat.photo ?? localChat.photo),
          photoBytes:
              isBlocked ? null : (remoteChat.photoBytes ?? localChat.photoBytes),
          lastMessageTimestamp:
              remoteChat.lastMessageTimestamp ?? localChat.lastMessageTimestamp,
          draft: remoteChat.draft?.isNotEmpty == true
              ? remoteChat.draft
              : localChat.draft,
          createdAt: remoteChat.createdAt ?? localChat.createdAt,
        );
        return _applyPrivateReadStateToChat(mergedChat, currentUserId);
      }).toList()
        ..sort(_compareChats);

      final mergedUsers = <String, UserModel>{
        ..._localRepository.getOtherUsers(userId),
        ...response.users,
      };

      unreadMsgsQuery = response.unreadMsgsQuery;
      if (generation != _roomsGeneration) return;
      await _localRepository.setOtherUsers(mergedUsers, userId);
      if (generation != _roomsGeneration) return;
      // Refresh can overlap a slow history page. Rebase the cursor and loaded
      // messages once more immediately before replacing provider state.
      final latestById = <String, ChatModel>{
        for (final latest in _ref.read(chatsViewModelProvider))
          if (latest.id != null) latest.id!: latest,
      };
      final reconciledById = <String, ChatModel>{
        for (final remoteChat in updatedChats)
          if (remoteChat.id != null) remoteChat.id!: remoteChat,
      };
      // Keep public preview sessions alive across room-list refreshes, but only
      // while the server has not yet returned that room as a real membership.
      for (final previewId in _publicRoomPreviewIds) {
        if (reconciledById.containsKey(previewId)) continue;
        final preview = latestById[previewId] ?? liveById[previewId];
        if (preview != null) reconciledById[previewId] = preview;
      }
      final reconciledChats = reconciledById.values.toList()
        ..sort(_compareChats);
      // Apply the re-based live state synchronously before any further await.
      // A history page that finishes during Hive persistence must not be
      // overwritten by this older room-list snapshot.
      _ref.read(chatsViewModelProvider.notifier).setChats(reconciledChats);
      _ref.read(chatsViewModelProvider.notifier).setOtherUsers(mergedUsers);
      final persistentChats = reconciledChats
          .where((chat) => !_publicRoomPreviewIds.contains(chat.id))
          .toList(growable: false);
      await _localRepository.setChats(persistentChats, userId);
      if (generation != _roomsGeneration) return;
      _didFetchZenoraRooms = true;
      _lastRoomsRefreshSucceeded = true;
      unawaited(_syncPendingZenoraOperations());
    } catch (error, stackTrace) {
      debugPrint('Zenora chat-list refresh failed: $error');
      debugPrint(stackTrace.toString());
    } finally {
      _isFetchingRooms = false;
      if (_roomsRefreshRequested) {
        _roomsRefreshRequested = false;
        final completer = _queuedRoomsRefreshCompleter;
        _queuedRoomsRefreshCompleter = null;
        unawaited(_runQueuedRoomsRefresh(completer));
      }
    }
  }

  Future<void> _runQueuedRoomsRefresh(Completer<void>? completer) async {
    try {
      await getUserChats();
    } finally {
      if (completer != null && !completer.isCompleted) completer.complete();
    }
  }

  Future<void> init() async {
    final chats = _localRepository.getChats(_ref.read(userProvider)!.id!);
    _ref.read(chatsViewModelProvider.notifier).setChats(chats);

    if (unreadMsgsQuery.isNotEmpty) {
      _initialLoadUnreadMsgs();
    }

    // get the users list from local
    final otherUsers =
        _localRepository.getOtherUsers(_ref.read(userProvider)!.id!);
    _ref.read(chatsViewModelProvider.notifier).setOtherUsers(otherUsers);

    // get the events and give it to the handler from local
    final events = _localRepository.getEventQueue(_ref.read(userProvider)!.id!);
    final newEvents = events.map((e) => e.copyWith(controller: this));
    _eventHandler.init(
      Queue<MessageEvent>.from(
        newEvents.toList(),
      ),
      userId: _ref.read(userProvider)!.id!,
      sessionId: _ref.read(tokenProvider)!,
    );

    // A cold start restores the cached UI first, then refreshes it from Zenora.
    // A failed request never overwrites a useful local snapshot with an empty list.
    if (!_didFetchZenoraRooms) {
      await getUserChats();
    }
    _startRoomsRefresh();
  }

  Future<void> newLoginInit() async {
    debugPrint('!!! newLoginInit called');
    if (USE_MOCK_DATA) {
      final mocker = ChatMockingService.instance;

      final response =
          await mocker.createMockedChats(20, _ref.read(userProvider)!.id!);
      // descending sorting for the chats, based on last message

      response.chats.sort(
        (a, b) => _chatSortTimestamp(b).compareTo(_chatSortTimestamp(a)),
      );
      final otherUsersMap = <String, UserModel>{
        for (var user in response.users) user.id!: user
      };

      debugPrint((await _localRepository.setChats(
              response.chats, _ref.read(userProvider)!.id!))
          .toString());

      debugPrint((await _localRepository.setOtherUsers(
              otherUsersMap, _ref.read(userProvider)!.id!))
          .toString());

      debugPrint('!!! ended the newLoginInit mock');
      return;
    }

    await getUserChats();
  }

  void clear() {
    _roomsGeneration++;
    _roomsRefreshTimer?.cancel();
    _roomsRefreshTimer = null;
    _didFetchZenoraRooms = false;
    _lastRoomsRefreshSucceeded = false;
    _savedMessagesOpenRequest = null;
    _publicRoomPreviewIds.clear();
    _lastSyncedMessageIds.clear();
    _historyFetchInProgress.clear();
    _eventHandler.clear();
    final userId = (_ref.read(userProvider))?.id! ?? '';
    _localRepository.clearChats(userId);
    _localRepository.clearOtherUsers(userId);
    _localRepository.clearEventQueue(userId);
    _ref.read(chatsViewModelProvider.notifier).clear();
  }

  Future<void> _initialLoadUnreadMsgs() async {
    if (isProcessingUnreadMsgs) return;

    List<Map<String, dynamic>> totalResponse = [];

    for (var query in unreadMsgsQuery) {
      final chat = _ref
          .read(chatsViewModelProvider.notifier)
          .getChatById(query['chatId']);
      if (chat == null) continue;

      final response = await _remoteRepository.loadOldMsgs(
          sessionId: _ref.read(tokenProvider)!,
          chatId: chat.id!,
          encryptionKey: (chat.encryptionKey) ?? '',
          initializationVector: (chat.initializationVector) ?? '',
          chatType: (chat.type),
          count: chat.unreadMessagesCount,
          isFiltered: chat.isFiltered);

      if (response.messages.isNotEmpty) {
        totalResponse.add({'chatId': chat.id, 'messages': response.messages});
      }
    }

    _ref.read(chatsViewModelProvider.notifier).addUnreadMsgs(totalResponse);
    _localRepository.setChats(
        _ref.read(chatsViewModelProvider), _ref.read(userProvider)!.id!);

    unreadMsgsQuery = [];
    isProcessingUnreadMsgs = false;
  }


  bool hasMoreNewerHistory(String chatId) =>
      _hasMoreNewerHistory[chatId] == true;

  int? newerHistoryCursor(String chatId) => _newerHistoryCursors[chatId];

  Future<bool> loadNewerHistory({
    required String chatId,
    int count = 60,
  }) async {
    if (!hasMoreNewerHistory(chatId)) return false;
    final chat = _ref.read(chatsViewModelProvider.notifier).getChatById(chatId);
    if (chat == null) return false;

    var cursor = _newerHistoryCursors[chatId] ?? 0;
    if (cursor <= 0) {
      for (final message in chat.messages) {
        final id = int.tryParse(message.id ?? '') ?? 0;
        if (id > cursor) cursor = id;
      }
    }
    if (cursor <= 0) return false;

    return loadOldMsgs(
      chatId: chatId,
      count: count,
      pageMsgId: '',
      afterMessageId: cursor,
      pageNewerHistory: true,
    );
  }

  void _applyRemoteMessageUpdates(
    String chatId,
    List<Map<String, dynamic>> updates,
  ) {
    final viewModel = _ref.read(chatsViewModelProvider.notifier);
    for (final update in updates) {
      final messageId = (update['id'] ?? '').toString();
      if (messageId.isEmpty) continue;

      final deletedAt = (update['deleted_at'] ?? '').toString().trim();
      if (deletedAt.isNotEmpty) {
        viewModel.removeZenoraMessageById(chatId, messageId);
        continue;
      }

      // An update-only row may describe an edit/read state without including
      // reactions. Never turn that omission into an empty reaction snapshot.
      final reactionModels = update['reaction_models'];
      final reactionOperationKey = '$chatId:$messageId';
      if (update['reaction_snapshot_available'] == true &&
          reactionModels is List &&
          !_reactionRequestQueues.containsKey(reactionOperationKey)) {
        final reactions =
            reactionModels.whereType<MessageReaction>().toList();
        final hiddenValue = update['reaction_identities_hidden'] ??
            update['is_channel_group_mirror'];
        final serverHidesIdentities = hiddenValue == true ||
            hiddenValue.toString().trim() == '1';
        final cachedChat = viewModel.getChatById(chatId);
        MessageModel? cachedMessage;
        for (final candidate
            in cachedChat?.messages ?? const <MessageModel>[]) {
          if (candidate.id == messageId) {
            cachedMessage = candidate;
            break;
          }
        }

        // Channel posts and linked channel mirrors never retain user avatar
        // paths in reaction state, even if a partial endpoint omits its flag.
        final identitiesHidden = serverHidesIdentities ||
            cachedChat?.type == ChatType.channel ||
            cachedMessage?.reactionIdentitiesHidden == true;
        final safeReactions = identitiesHidden
            ? reactions
                .map((reaction) => MessageReaction(
                      emoji: reaction.emoji,
                      count: reaction.count,
                      reacted: reaction.reacted,
                    ))
                .toList(growable: false)
            : reactions;
        viewModel.setMessageReactions(
          chatId: chatId,
          messageId: messageId,
          reactions: safeReactions,
          reactionIdentitiesHidden: identitiesHidden,
          reactionSnapshotAvailable: true,
        );
      }

      final editedAt = (update['edited_at'] ?? '').toString().trim();
      if (editedAt.isNotEmpty) {
        viewModel.applyRemoteTextEdit(
          chatId: chatId,
          messageId: messageId,
          text: (update['body'] ?? '').toString(),
          editVersion: int.tryParse((update['edit_version'] ?? '').toString()) ?? 0,
        );
      }
    }
  }

  Future<bool> loadOldMsgs({
    required String chatId,
    int count = 50,
    required String pageMsgId,
    int? afterMessageId,
    int? aroundMessageId,
    bool includeEdits = false,
    bool includeDeleted = false,
    int? syncAfterSeconds,
    int? fromMessageId,
    int? toMessageId,
    bool pageNewerHistory = false,
  }) async {
    if (pageMsgId == ChatModel.noMoreHistoryCursor) return false;

    // Keep the live incremental poll from starving older-page pagination.
    // Older/initial history still shares one room lock, while sync and
    // around-message requests use independent single-flight keys.
    final historyRequestKey = afterMessageId != null
        ? pageNewerHistory
            ? '$chatId:newer-history'
            : '$chatId:live-sync'
        : aroundMessageId != null
            ? '$chatId:around:$aroundMessageId'
            : '$chatId:history';
    if (!_historyFetchInProgress.add(historyRequestKey)) return false;

    try {
      final chat = _ref.read(chatsViewModelProvider.notifier).getChatById(chatId);
      final sessionId = _ref.read(tokenProvider);
      if (chat == null || sessionId == null) return false;

      final response = await _remoteRepository.loadOldMsgs(
        sessionId: sessionId,
        chatId: chatId,
        encryptionKey: chat.encryptionKey ?? '',
        initializationVector: chat.initializationVector ?? '',
        chatType: chat.type,
        count: count,
        isFiltered: chat.isFiltered,
        pageMsgId: pageMsgId,
        afterMessageId: afterMessageId,
        aroundMessageId: aroundMessageId,
        includeEdits: includeEdits,
        includeDeleted: includeDeleted,
        syncAfterSeconds: syncAfterSeconds,
        fromMessageId: fromMessageId,
        toMessageId: toMessageId,
      );

      if (response.appError != null) {
        debugPrint('Zenora history fetch failed for room $chatId: ${response.appError}');
        return false;
      }

      final viewModel = _ref.read(chatsViewModelProvider.notifier);
      final currentUserId = _ref.read(userProvider)?.id ?? '';
      final normalizedMessages = _applyPrivateReadStateToMessages(
        response.messages,
        chat,
        currentUserId,
      );
      if (response.users.isNotEmpty) {
        final mergedUsers = <String, UserModel>{
          ...viewModel.getOtherUsers(),
          ...response.users,
        };
        viewModel.setOtherUsers(mergedUsers);
        await _localRepository.setOtherUsers(
          mergedUsers,
          _ref.read(userProvider)!.id!,
        );
      }
      if (aroundMessageId != null) {
        // Focused history seeds both edge cursors. Older history uses the
        // model's nextPage; newer history uses this controller's per-room cursor.
        viewModel.setAroundMsgs(
          chatId,
          normalizedMessages,
          hasMoreOlder: response.hasMoreOlder,
          oldestMessageId: response.oldestMessageId,
        );
        _hasMoreNewerHistory[chatId] = response.hasMoreNewer;
        final newestId = int.tryParse(response.newestMessageId ?? '') ?? 0;
        if (newestId > 0) _newerHistoryCursors[chatId] = newestId;
      } else if (afterMessageId != null) {
        viewModel.addNewMsgs(chatId, normalizedMessages);
        var lastSyncedId = _lastSyncedMessageIds[chatId] ?? afterMessageId;
        for (final message in normalizedMessages) {
          final id = int.tryParse(message.id ?? '') ?? 0;
          if (id > lastSyncedId) lastSyncedId = id;
        }
        _lastSyncedMessageIds[chatId] = lastSyncedId;
        if (pageNewerHistory) {
          _hasMoreNewerHistory[chatId] = response.hasMoreNewer;
          final newestId = int.tryParse(response.newestMessageId ?? '') ??
              lastSyncedId;
          if (newestId > 0) _newerHistoryCursors[chatId] = newestId;
        }
      } else if (pageMsgId.trim().isEmpty) {
        var initialCursor = chat.lastMessageId;
        for (final message in normalizedMessages) {
          final id = int.tryParse(message.id ?? '') ?? 0;
          if (id > initialCursor) initialCursor = id;
        }
        _lastSyncedMessageIds[chatId] = initialCursor;
        // Opening an existing chat loads the latest page automatically.
        // Merge it with cached previews and pending local messages.
        viewModel.setInitialMsgs(
          chatId,
          response.messages,
          hasMoreOlder: response.hasMoreOlder,
          oldestMessageId: response.oldestMessageId,
        );
      } else {
        viewModel.addOldMsgs(
          chatId,
          normalizedMessages,
          hasMoreOlder: response.hasMoreOlder,
          oldestMessageId: response.oldestMessageId,
        );
      }

      // Apply update-only deltas after the requested message page has merged.
      // Otherwise a reaction for a message in that same response can be lost
      // because the message does not exist in local state yet.
      _applyRemoteMessageUpdates(chatId, response.messageUpdates);

      // Read cursors are advanced by the viewport synchronizer after the
      // visible message widgets have settled. Fetching/prefetching history is
      // never treated as proof that a DM message was actually seen.

      await _localRepository.setChats(
        _ref.read(chatsViewModelProvider)
            .where((chat) => !_publicRoomPreviewIds.contains(chat.id))
            .toList(growable: false),
        _ref.read(userProvider)!.id!,
      );
      if (afterMessageId != null && syncAfterSeconds != null) {
        final watermark =
            DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 - 5;
        await ZenoraApiClient.instance.saveMessageSyncWatermark(chatId, watermark);
      }
      return true;
    } finally {
      _historyFetchInProgress.remove(historyRequestKey);
    }
  }

  /// Incremental room synchronization. A per-room single-flight lock keeps
  /// timer, resume and manual refresh requests from racing their cursors.
  Future<void> syncNewMessages({
    required String chatId,
    bool forceRefresh = false,
  }) async {
    if (USE_MOCK_DATA) return;
    if (!_messageSyncInProgress.add(chatId)) {
      if (!forceRefresh) return;
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (_messageSyncInProgress.contains(chatId) &&
          DateTime.now().isBefore(deadline)) {
        await Future.delayed(const Duration(milliseconds: 50));
      }
      if (!_messageSyncInProgress.add(chatId)) return;
    }
    try {
      final chat = _ref.read(chatsViewModelProvider.notifier).getChatById(chatId);
      if (chat == null) return;
      var newestKnownId = _lastSyncedMessageIds[chatId] ?? chat.lastMessageId;
      if (!_lastSyncedMessageIds.containsKey(chatId)) {
        for (final message in chat.messages) {
          final id = int.tryParse(message.id ?? '') ?? 0;
          if (id > newestKnownId) newestKnownId = id;
        }
        _lastSyncedMessageIds[chatId] = newestKnownId;
      }
      var oldestKnownId = newestKnownId;
      for (final message in chat.messages) {
        final id = int.tryParse(message.id ?? '') ?? 0;
        if (id > 0 && (oldestKnownId == 0 || id < oldestKnownId)) {
          oldestKnownId = id;
        }
      }
      final storedWatermark =
          await ZenoraApiClient.instance.loadMessageSyncWatermark(chatId);
      // A zero watermark asks the server to reconcile every edit/delete
      // in the bounded message-ID window on the first incremental pass.
      final syncAfter = storedWatermark;
      await loadOldMsgs(
        chatId: chatId,
        count: 80,
        pageMsgId: '',
        afterMessageId: newestKnownId,
        includeEdits: true,
        includeDeleted: true,
        syncAfterSeconds: syncAfter,
        fromMessageId: oldestKnownId > 0 ? oldestKnownId : null,
        toMessageId: newestKnownId > 0 ? newestKnownId : null,
      );
      await syncMessageMutationEvents(chatId);
    } finally {
      _messageSyncInProgress.remove(chatId);
    }
  }

  /// Toggles a reaction through the Zenora Web endpoint. Requests for the
  /// same message are serialized so rapid taps cannot race or roll back a
  /// newer reaction. The server response always replaces the optimistic view.
  Future<void> reactToMessage({
    required String chatId,
    required int messageId,
    required String emoji,
  }) async {
    final normalizedEmoji = emoji.trim();
    if (chatId.trim().isEmpty || messageId <= 0 || normalizedEmoji.isEmpty) {
      throw const ZenoraApiException('INVALID_REACTION_REQUEST', 422);
    }
    final operationKey = '$chatId:$messageId';
    final previous = _reactionRequestQueues[operationKey] ?? Future<void>.value();
    late Future<void> operation;
    operation = previous.catchError((_) {}).then((_) async {
      final viewModel = _ref.read(chatsViewModelProvider.notifier);
      final chat = viewModel.getChatById(chatId);
      if (chat == null) {
        throw const ZenoraApiException('ROOM_NOT_FOUND', 404);
      }
      final message = chat.messages.cast<MessageModel?>().firstWhere(
            (candidate) => candidate?.id == messageId.toString(),
            orElse: () => null,
          );
      if (message == null) {
        throw const ZenoraApiException('MESSAGE_NOT_FOUND', 404);
      }

      final previousReactions = message.reactions;
      final optimistic = MessageReaction.optimisticToggle(
        previousReactions,
        normalizedEmoji,
      );
      viewModel.setMessageReactions(
        chatId: chatId,
        messageId: messageId.toString(),
        reactions: optimistic,
      );
      try {
        final hideReactionIdentities = chat.type == ChatType.channel ||
            message.reactionIdentitiesHidden;
        final authoritative = await _remoteRepository.toggleMessageReaction(
          messageId: messageId,
          emoji: normalizedEmoji,
          hideAvatars: hideReactionIdentities,
        );
        viewModel.setMessageReactions(
          chatId: chatId,
          messageId: messageId.toString(),
          reactions: authoritative,
          reactionIdentitiesHidden: hideReactionIdentities,
          reactionSnapshotAvailable: true,
        );
      } catch (_) {
        viewModel.setMessageReactions(
          chatId: chatId,
          messageId: messageId.toString(),
          reactions: previousReactions,
        );
        rethrow;
      }
    });
    _reactionRequestQueues[operationKey] = operation;
    try {
      await operation;
    } finally {
      if (identical(_reactionRequestQueues[operationKey], operation)) {
        _reactionRequestQueues.remove(operationKey);
      }
    }
  }

  /// Forwards existing server messages to one selected Zenora room.
  /// No optimistic/local copy is created; canonical message rows are refreshed
  /// from the Web API after the server confirms the operation.
  Future<Map<String, dynamic>> forwardMessages({
    required String sourceRoomId,
    required String targetRoomId,
    required List<MessageModel> messages,
  }) async {
    if (USE_MOCK_DATA) {
      throw const ZenoraApiException('FORWARD_UNAVAILABLE_IN_MOCK_MODE', 409);
    }
    final sourceId = int.tryParse(sourceRoomId.trim()) ?? 0;
    final targetId = int.tryParse(targetRoomId.trim()) ?? 0;
    if (sourceId <= 0 || targetId <= 0 || sourceId == targetId) {
      throw const ZenoraApiException('INVALID_FORWARD_DESTINATION', 422);
    }

    final ids = <int>[];
    final seen = <int>{};
    for (final message in messages) {
      final id = int.tryParse(message.id ?? '') ?? 0;
      if (id <= 0) {
        throw const ZenoraApiException('FORWARD_MESSAGE_NOT_SYNCED', 422);
      }
      if (seen.add(id)) ids.add(id);
    }
    if (ids.isEmpty || ids.length > 50) {
      throw const ZenoraApiException('INVALID_SELECTION_LIMIT', 422);
    }

    final response = ids.length == 1
        ? await _remoteRepository.forwardSingleMessage(
            messageId: ids.single,
            targetRoomId: targetId,
          )
        : await _remoteRepository.forwardMultipleMessages(
            sourceRoomId: sourceId,
            targetRoomId: targetId,
            messageIds: ids,
          );

    final rawCreatedIds = ids.length == 1
        ? <dynamic>[response['id']]
        : (response['ids'] is List ? response['ids'] as List : const <dynamic>[]);
    final createdIds = rawCreatedIds
        .map((value) => int.tryParse((value ?? '').toString()) ?? 0)
        .toList(growable: false);
    final forwardedCount = ids.length == 1
        ? (createdIds.isNotEmpty && createdIds.first > 0 ? 1 : 0)
        : (int.tryParse((response['forwarded_count'] ?? '').toString()) ?? 0);
    if (forwardedCount != ids.length ||
        createdIds.length != ids.length ||
        createdIds.any((id) => id <= 0)) {
      throw const ZenoraApiException('FORWARD_NOT_CONFIRMED', 502);
    }

    await getUserChats(forceRefresh: true);
    final refreshed = await loadOldMsgs(
      chatId: targetRoomId,
      count: 80,
      pageMsgId: '',
    );
    if (!refreshed) {
      debugPrint('Forward succeeded but destination history refresh failed for $targetRoomId.');
    }
    return <String, dynamic>{
      'ok': true,
      'forwarded_count': forwardedCount,
      'ids': createdIds,
    };
  }


  /// Sends an already-imported GIF through Zenora's upload_id contract.
  /// The message is reconciled from server history, preserving canonical metadata.
  Future<bool> sendSavedGifMessage({
    required String chatId,
    required int uploadId,
    String? filePath,
    String? mediaUrl,
    String? downloadUrl,
    String? thumbnailUrl,
    String? fileName,
    String? mime,
    int? gifWidth,
    int? gifHeight,
    int? sizeBytes,
    int? duration,
    String? replyToMessageId,
    int channelThreadChannelRoomId = 0,
    int channelThreadChannelMessageId = 0,
  }) async {
    final normalizedChatId = chatId.trim();
    final roomId = int.tryParse(normalizedChatId) ?? 0;
    if (roomId <= 0 || uploadId <= 0 || USE_MOCK_DATA) return false;

    final notifier = _ref.read(chatsViewModelProvider.notifier);
    final chat = notifier.getChatById(normalizedChatId);
    if (chat == null || !chat.canSendMessages) return false;

    final operationKey = '$normalizedChatId:$uploadId';
    if (!_gifSendInProgress.add(operationKey)) return false;

    // Publish a complete optimistic GIF bubble before waiting on the send API.
    final pending = notifier.addSentMessage(
      content: GIFContent(
        mediaUrl: mediaUrl,
        filePath: filePath,
        fileName: fileName ?? 'GIF',
        uploadId: uploadId,
        mime: mime,
        gifWidth: gifWidth,
        gifHeight: gifHeight,
        downloadUrl: downloadUrl,
        thumbnailUrl: thumbnailUrl,
        sizeBytes: sizeBytes,
        duration: duration,
      ),
      chatId: normalizedChatId,
      msgType: MessageType.normal,
      msgContentType: MessageContentType.GIF,
      parentMessageId: replyToMessageId,
      isForward: false,
    );
    try {
      // Persist the optimistic bubble before the network request. Keep this
      // inside the guarded path so a local-storage failure also rolls it back.
      await _localRepository.setChats(
        _ref.read(chatsViewModelProvider),
        _ref.read(userProvider)!.id!,
      );
      final replyToId = int.tryParse(replyToMessageId ?? '') ?? 0;
      final payload = await ZenoraApiClient.instance.sendSavedGifMessage(
        roomId: roomId,
        uploadId: uploadId,
        replyToId: replyToId,
        channelThreadChannelRoomId: channelThreadChannelRoomId,
        channelThreadChannelMessageId: channelThreadChannelMessageId,
      );
      final rawMessage = payload['message'];
      if (rawMessage is! Map) {
        throw const ZenoraApiException('GIF_SEND_ACK_INVALID', 502);
      }
      final messageId = int.tryParse(
            (rawMessage['message_id'] ?? rawMessage['id'] ?? '').toString(),
          ) ??
          0;
      if (messageId <= 0) {
        throw const ZenoraApiException('GIF_SEND_ACK_INVALID', 502);
      }

      // Promote the exact pending object; history refresh deduplicates by this ID.
      notifier.updateMsgId(
        newMsgId: messageId.toString(),
        msgLocalId: pending.msgLocalId,
        chatId: normalizedChatId,
        isAppropriate: true,
      );
      await _localRepository.setChats(
        _ref.read(chatsViewModelProvider),
        _ref.read(userProvider)!.id!,
      );

      final refreshed = await loadOldMsgs(
        chatId: normalizedChatId,
        count: 8,
        pageMsgId: '',
        afterMessageId: messageId > 1 ? messageId - 1 : null,
      );
      if (!refreshed) {
        unawaited(syncNewMessages(chatId: normalizedChatId));
      }
      return true;
    } catch (error, stackTrace) {
      debugPrint('Zenora GIF send failed: $error');
      debugPrint(stackTrace.toString());
      notifier.removeLocalMessage(normalizedChatId, pending.msgLocalId);
      try {
        await _localRepository.setChats(
          _ref.read(chatsViewModelProvider),
          _ref.read(userProvider)!.id!,
        );
      } catch (persistError) {
        debugPrint('Failed to persist removed pending GIF message: $persistError');
      }
      return false;
    } finally {
      _gifSendInProgress.remove(operationKey);
    }
  }

  /// Sends a gallery video converted to silent MP4 using the GIF message type.
  /// The local pending bubble is reconciled against the canonical server message.
  Future<bool> sendVideoAsGifMessage({
    required String chatId,
    required String filePath,
    required String fileName,
    required int durationSeconds,
    String caption = '',
    String? replyToMessageId,
  }) async {
    final normalizedChatId = chatId.trim();
    final roomId = int.tryParse(normalizedChatId) ?? 0;
    if (roomId <= 0 || filePath.trim().isEmpty || USE_MOCK_DATA) return false;

    final notifier = _ref.read(chatsViewModelProvider.notifier);
    final chat = notifier.getChatById(normalizedChatId);
    if (chat == null || !chat.canSendMessages) return false;

    final operationKey = '$normalizedChatId:${filePath.hashCode}';
    if (!_gifSendInProgress.add(operationKey)) return false;

    final pending = notifier.addSentMessage(
      content: GIFContent(
        filePath: filePath,
        fileName: fileName,
        uploadId: 0,
        mime: 'video/mp4',
        duration: durationSeconds,
      ),
      chatId: normalizedChatId,
      msgType: MessageType.normal,
      msgContentType: MessageContentType.GIF,
      parentMessageId: replyToMessageId,
      isForward: false,
    );
    try {
      await _localRepository.setChats(
        _ref.read(chatsViewModelProvider),
        _ref.read(userProvider)!.id!,
      );
      final replyToId = int.tryParse(replyToMessageId ?? '') ?? 0;
      final payload = await ZenoraApiClient.instance.sendVideoAsGifMessage(
        roomId: roomId,
        filePath: filePath,
        fileName: fileName,
        caption: caption,
        replyToId: replyToId,
      );
      final rawMessage = payload['message'];
      if (rawMessage is! Map) {
        throw const ZenoraApiException('GIF_SEND_ACK_INVALID', 502);
      }
      final messageId = int.tryParse(
            (rawMessage['message_id'] ?? rawMessage['id'] ?? '').toString(),
          ) ?? 0;
      if (messageId <= 0) {
        throw const ZenoraApiException('GIF_SEND_ACK_INVALID', 502);
      }
      notifier.updateMsgId(
        newMsgId: messageId.toString(),
        msgLocalId: pending.msgLocalId,
        chatId: normalizedChatId,
        isAppropriate: true,
      );
      await _localRepository.setChats(
        _ref.read(chatsViewModelProvider),
        _ref.read(userProvider)!.id!,
      );
      final refreshed = await loadOldMsgs(
        chatId: normalizedChatId,
        count: 8,
        pageMsgId: '',
        afterMessageId: messageId > 1 ? messageId - 1 : null,
      );
      if (!refreshed) unawaited(syncNewMessages(chatId: normalizedChatId));
      return true;
    } catch (error, stackTrace) {
      debugPrint('Zenora gallery GIF send failed: $error');
      debugPrint(stackTrace.toString());
      notifier.removeLocalMessage(normalizedChatId, pending.msgLocalId);
      try {
        await _localRepository.setChats(
          _ref.read(chatsViewModelProvider),
          _ref.read(userProvider)!.id!,
        );
      } catch (persistError) {
        debugPrint('Failed to persist removed pending GIF message: $persistError');
      }
      return false;
    } finally {
      _gifSendInProgress.remove(operationKey);
    }
  }

  /// Sends one catalogue sticker through the native Zenora API contract.
  /// The message is reconciled from server history rather than synthesised
  /// locally, preserving the canonical sender, timestamp and media metadata.
  Future<bool> sendStickerMessage({
    required String chatId,
    required String stickerName,
    String? replyToMessageId,
  }) async {
    final normalizedChatId = chatId.trim();
    final token = stickerName.trim().replaceAll('\\', '/');
    final roomId = int.tryParse(normalizedChatId) ?? 0;
    if (roomId <= 0 || !isSendableZenoraStickerToken(token)) return false;

    final chat = _ref.read(chatsViewModelProvider.notifier)
        .getChatById(normalizedChatId);
    if (chat == null || !chat.canSendMessages) return false;

    if (USE_MOCK_DATA) {
      await sendMsg(
        content: StickerContent(fileName: token),
        msgType: MessageType.normal,
        contentType: MessageContentType.sticker,
        chatType: chat.type,
        chatModel: chat,
        parentMessgeId: replyToMessageId,
        encryptionKey: chat.encryptionKey,
        initializationVector: chat.initializationVector,
      );
      return true;
    }

    final operationKey = '$normalizedChatId:$token';
    if (!_stickerSendInProgress.add(operationKey)) return false;
    try {
      final replyToId = int.tryParse(replyToMessageId ?? '') ?? 0;
      final payload = await ZenoraApiClient.instance.sendStickerMessage(
        roomId: roomId,
        stickerName: token,
        replyToId: replyToId,
      );
      final rawMessage = payload['message'];
      if (rawMessage is! Map) {
        throw const ZenoraApiException('STICKER_SEND_ACK_INVALID', 502);
      }
      final messageId = int.tryParse(
            (rawMessage['message_id'] ?? rawMessage['id'] ?? '').toString(),
          ) ??
          0;
      if (messageId <= 0) {
        throw const ZenoraApiException('STICKER_SEND_ACK_INVALID', 502);
      }

      final refreshed = await loadOldMsgs(
        chatId: normalizedChatId,
        count: 8,
        pageMsgId: '',
        afterMessageId: messageId > 1 ? messageId - 1 : 0,
      );
      if (!refreshed) {
        unawaited(syncNewMessages(chatId: normalizedChatId));
      }
      return true;
    } catch (error, stackTrace) {
      debugPrint('Zenora sticker send failed: $error');
      debugPrint(stackTrace.toString());
      return false;
    } finally {
      _stickerSendInProgress.remove(operationKey);
    }
  }


  /// Sends the exact local greeting TGS asset currently shown on an empty
  /// conversation. The upload is linked as a sticker message, never a document.
  Future<bool> sendGreetingStickerMessage({
    required String chatId,
    required String assetPath,
    String? replyToMessageId,
  }) async {
    final normalizedChatId = chatId.trim();
    final roomId = int.tryParse(normalizedChatId) ?? 0;
    final normalizedAssetPath =
        assetPath.trim().replaceAll(String.fromCharCode(92), '/');
    if (roomId <= 0 ||
        !isSendableZenoraGreetingStickerAsset(normalizedAssetPath)) {
      return false;
    }

    final chat = _ref.read(chatsViewModelProvider.notifier)
        .getChatById(normalizedChatId);
    if (chat == null || !chat.canSendMessages) return false;

    final fileName = normalizedAssetPath.split('/').last;
    final operationKey = '$normalizedChatId:greeting:$normalizedAssetPath';
    if (!_stickerSendInProgress.add(operationKey)) return false;

    String? temporaryPath;
    try {
      if (USE_MOCK_DATA) {
        await sendMsg(
          content: StickerContent(fileName: fileName),
          msgType: MessageType.normal,
          contentType: MessageContentType.sticker,
          chatType: chat.type,
          chatModel: chat,
          parentMessgeId: replyToMessageId,
          encryptionKey: chat.encryptionKey,
          initializationVector: chat.initializationVector,
        );
        return true;
      }

      final assetFile = await loadAssetAsXFile(
        normalizedAssetPath,
        'zenora-greeting-${DateTime.now().microsecondsSinceEpoch}-$fileName',
      );
      temporaryPath = assetFile.path;

      final replyToId = int.tryParse(replyToMessageId ?? '') ?? 0;
      final payload = await ZenoraApiClient.instance.sendStickerAssetMessage(
        roomId: roomId,
        filePath: assetFile.path,
        fileName: fileName,
        replyToId: replyToId,
      );
      final rawMessage = payload['message'];
      if (rawMessage is! Map) {
        throw const ZenoraApiException('STICKER_SEND_ACK_INVALID', 502);
      }
      final messageId = int.tryParse(
            (rawMessage['message_id'] ?? rawMessage['id'] ?? '').toString(),
          ) ??
          0;
      if (messageId <= 0) {
        throw const ZenoraApiException('STICKER_SEND_ACK_INVALID', 502);
      }

      final refreshed = await loadOldMsgs(
        chatId: normalizedChatId,
        count: 8,
        pageMsgId: '',
        afterMessageId: messageId > 1 ? messageId - 1 : 0,
      );
      if (!refreshed) {
        unawaited(syncNewMessages(chatId: normalizedChatId));
      }
      return true;
    } catch (error, stackTrace) {
      debugPrint('Zenora greeting sticker send failed: $error');
      debugPrint(stackTrace.toString());
      return false;
    } finally {
      if (temporaryPath != null) {
        try {
          await File(temporaryPath).delete();
        } catch (_) {
          // A temporary-file cleanup failure must not undo an acknowledged send.
        }
      }
      _stickerSendInProgress.remove(operationKey);
    }
  }

  /// Send a text message.
  /// Must specify either the chatID or userID in case of new chat,
  /// otherwise, it will throw an error

  Future<void> sendMsg({
    required MessageContent content,
    required MessageType msgType,
    required MessageContentType contentType,
    required ChatType chatType,
    ChatModel? chatModel,
    String? parentMessgeId,
    bool isReply = false,
    required String? encryptionKey,
    required String? initializationVector,
  }) async {
    if (msgType == MessageType.forward) {
      throw const ZenoraApiException(
        'Use the dedicated Zenora forward API for existing messages.',
        409,
      );
    }
    String? chatID = chatModel?.id;
    bool isChatNew = chatID == null;

    if (chatID == null && chatModel != null) {
      // todo(ahmed): handle correct creation of a new chat
      // Create a new chat if chatID is null
      final response = await _remoteRepository.createChat(
        _ref.read(tokenProvider)!,
        chatModel.title,
        chatModel.getChatTypeString(),
        chatModel.userIds,
      );

      if (response.appError != null) {
        debugPrint('Error: Could not create the chat');
        return;
      } else {
        chatID = response.chat!.id;
        chatModel.id = chatID;
        _ref.read(chatsViewModelProvider.notifier).addChat(response.chat!);
      }
    }

    final identifier =
        _ref.read(chatsViewModelProvider.notifier).addSentMessage(
              content: content,
              chatId: chatID!,
              msgType: msgType,
              msgContentType: contentType,
              parentMessageId: parentMessgeId,
              isReply: isReply,
              isForward: msgType == MessageType.forward,
            );

    await _localRepository.setChats(
        _ref.read(chatsViewModelProvider), _ref.read(userProvider)!.id!);

    final encryptionService = EncryptionService.instance;

    final text = encryptionService.encrypt(
      chatType: chatType,
      msg: content.getContent(),
      encryptionKey: encryptionKey,
      initializationVector: initializationVector,
    );

    final msgEvent = SendMessageEvent(
      {
        'chatId': chatID,
        'media': content.getMediaURL(),
        'content': text,
        'contentType': contentType.content,
        'parentMessageId': parentMessgeId,
        'senderId': _ref.read(userProvider)!.id,
        'isFirstTime': isChatNew,
        'chatType': chatType.type,
        'isReply': isReply,
        'isForward': msgType == MessageType.forward,
        "isAnnouncement": false,
      },
      controller: this,
      msgId: identifier.msgLocalId,
      chatId: identifier.chatId,
      onEventComplete: (Map<String, dynamic> res) {},
    );

    if (!USE_MOCK_DATA &&
        msgType == MessageType.normal &&
        content is AudioContent &&
        contentType == MessageContentType.audio &&
        (content.filePath ?? '').trim().isNotEmpty) {
      await _sendPendingZenoraVoiceMessage(
        chatId: chatID!,
        localMessageId: identifier.msgLocalId,
      );
      return;
    }

    if (!USE_MOCK_DATA &&
        msgType == MessageType.normal &&
        content is TextContent) {
      await _sendPendingZenoraTextMessage(
        chatId: chatID!,
        localMessageId: identifier.msgLocalId,
      );
      return;
    }

    _eventHandler.addEvent(msgEvent);
  }

  void receiveMsg(Map<String, dynamic> response) {
    _ref.read(chatsViewModelProvider.notifier).addReceivedMessage(response);
    _localRepository.setChats(
        _ref.read(chatsViewModelProvider), _ref.read(userProvider)!.id!);
  }

  void receiveGroupCreation(Map<String, dynamic> response) {
    // _ref.read(chatsViewModelProvider.notifier).get(response);
    // _localRepository.setChats(
    //     _ref.read(chatsViewModelProvider), _ref.read(userProvider)!.id!);
  }

  /// Loads the authoritative pin collection and applies explicit server state
  /// to messages already present in the local conversation cache.
  Future<List<MessageModel>> loadPinnedMessages(String chatId) async {
    final result = await _remoteRepository.loadPinnedMessages(chatId: chatId);
    if (result.appError != null) {
      debugPrint('Zenora pinned-message refresh failed: ${result.appError}');
      final cachedChat = _ref.read(chatsViewModelProvider.notifier).getChatById(chatId);
      return cachedChat?.messages
              .where((message) => message.isPinned)
              .toList() ??
          <MessageModel>[];
    }
    final pinnedIds = result.items
        .map((item) => (item['message_id'] ?? '').toString())
        .where((id) => id.isNotEmpty)
        .toSet();
    final notifier = _ref.read(chatsViewModelProvider.notifier);
    final chat = notifier.getChatById(chatId);
    if (chat != null) {
      for (final message in List<MessageModel>.from(chat.messages)) {
        final id = message.id;
        if (id == null || id.isEmpty) continue;
        notifier.setMessagePinnedState(id, chatId, pinnedIds.contains(id));
      }
      await _persistCurrentZenoraChats();
    }
    // A message can have both a personal and a shared pin in a DM. Keep one
    // visual entry in the message panel while the scope-aware context endpoint
    // remains authoritative for independent pin/unpin actions.
    final uniqueMessages = <String, MessageModel>{};
    for (final message in result.messages) {
      final key = message.id ?? message.localId;
      if (key.isNotEmpty) uniqueMessages.putIfAbsent(key, () => message);
    }
    return uniqueMessages.values.toList();
  }

  /// Exposes the authoritative scope state to the existing chat pin dialog.
  Future<Map<String, dynamic>> fetchMessagePinContext(String messageId) {
    return _remoteRepository.fetchMessagePinContext(messageId: messageId);
  }

  /// Uses Zenora's pin context and permission model before each mutation.
  /// A DM menu toggles the shared scope when present, otherwise the personal
  /// scope; a fresh DM pin defaults to both participants as in the web client.
  Future<bool> toggleMessagePin(
    String messageId,
    String chatId, {
    String? scope,
  }) async {
    final context = await _remoteRepository.fetchMessagePinContext(
      messageId: messageId,
    );
    if (context['can_pin'] != true) {
      throw const ZenoraApiException(
        'You do not have permission to pin this message.',
        403,
      );
    }

    final kind = (context['room_type'] ?? '').toString();
    final pins = context['pins'] is List
        ? (context['pins'] as List).map((value) {
            if (value is Map<String, dynamic>) return value;
            if (value is Map) {
              return value.map((key, item) => MapEntry(key.toString(), item));
            }
            return <String, dynamic>{};
          }).toList()
        : <Map<String, dynamic>>[];
    final scopes = context['allowed_scopes'] is List
        ? (context['allowed_scopes'] as List)
            .map((value) => value.toString())
            .toSet()
        : <String>{};

    // "both" is the API's shared/for-everyone scope. "me" is a private pin.
    // Selecting a scope only toggles that exact row; the other scope is never
    // removed as a side effect.
    final selectedScope = scope ??
        (kind == 'dm'
            ? pins.any((pin) => pin['scope'] == 'shared')
                ? 'both'
                : pins.any((pin) => pin['scope'] == 'me')
                    ? 'me'
                    : (scopes.contains('both') ? 'both' : 'me')
            : kind == 'saved'
                ? 'me'
                : 'shared');
    if (!scopes.contains(selectedScope)) {
      throw const ZenoraApiException(
        'Pin scope is not available for this conversation.',
        403,
      );
    }

    final rowScope = selectedScope == 'me' ? 'me' : 'shared';
    final existing = pins.where((pin) => pin['scope'] == rowScope).toList();
    if (existing.isNotEmpty) {
      final pinId =
          int.tryParse((existing.first['pin_id'] ?? '').toString()) ?? 0;
      if (pinId <= 0) {
        throw const ZenoraApiException('Invalid pin identifier.', 502);
      }
      await _remoteRepository.unpinMessage(pinId: pinId, chatId: chatId);
      final stillPinned = pins.any(
        (pin) => (pin['pin_id'] ?? '').toString() != pinId.toString(),
      );
      _ref
          .read(chatsViewModelProvider.notifier)
          .setMessagePinnedState(messageId, chatId, stillPinned);
      await _persistCurrentZenoraChats();
      return false;
    }

    await _remoteRepository.pinMessage(
      messageId: messageId,
      scope: selectedScope,
      notifyMembers: kind == 'group',
    );
    _ref
        .read(chatsViewModelProvider.notifier)
        .setMessagePinnedState(messageId, chatId, true);
    await _persistCurrentZenoraChats();
    return true;
  }

  Future<bool> unpinAllMessages(String chatId) async {
    final result = await _remoteRepository.loadPinnedMessages(chatId: chatId);
    final loadError = result.appError;
    if (loadError != null) {
      throw ZenoraApiException(loadError.error, loadError.code);
    }
    var removed = true;
    for (final item in result.items) {
      final pinId = int.tryParse((item['pin_id'] ?? '').toString()) ?? 0;
      if (pinId <= 0) continue;
      try {
        await _remoteRepository.unpinMessage(pinId: pinId, chatId: chatId);
      } catch (error) {
        removed = false;
        debugPrint('Zenora unpin-all item failed: $error');
      }
    }
    if (removed) {
      final chat = _ref.read(chatsViewModelProvider.notifier).getChatById(chatId);
      if (chat != null) {
        for (final message in List<MessageModel>.from(chat.messages)) {
          if (message.id != null) {
            _ref.read(chatsViewModelProvider.notifier)
                .setMessagePinnedState(message.id!, chatId, false);
          }
        }
        await _persistCurrentZenoraChats();
      }
    }
    return removed;
  }

  /// Loads a bounded page of replies for one channel-post discussion.
  /// The server validates the channel/group mapping and scopes every page to
  /// the mapped mirror root; no synthetic local chat room is required.
  Future<List<MessageModel>> loadChannelPostThreadMessages({
    required int groupRoomId,
    required int rootMessageId,
    int limit = 50,
    int? beforeMessageId,
    int? afterMessageId,
  }) async {
    if (groupRoomId <= 0 || rootMessageId <= 0 ||
        (beforeMessageId != null && beforeMessageId <= 0) ||
        (afterMessageId != null && afterMessageId < 0) ||
        (beforeMessageId != null && afterMessageId != null)) {
      throw const ZenoraApiException('INVALID_CHANNEL_POST_THREAD_REQUEST', 422);
    }
    final sessionId = _ref.read(tokenProvider);
    if (sessionId == null || sessionId.isEmpty) {
      throw const ZenoraApiException('SESSION_EXPIRED', 401);
    }
    final result = await _remoteRepository.loadOldMsgs(
      sessionId: sessionId,
      chatId: groupRoomId.toString(),
      count: limit.clamp(1, 100).toInt(),
      pageMsgId: beforeMessageId?.toString() ?? '',
      afterMessageId: afterMessageId,
      threadRootId: rootMessageId,
      encryptionKey: '',
      initializationVector: '',
      chatType: ChatType.group,
      isFiltered: false,
    );
    if (result.appError != null) {
      throw ZenoraApiException(
        result.appError!.error,
        result.appError!.code,
      );
    }
    return result.messages;
  }

  Future<void> updateTypingState({
    required String chatId,
    required bool isTyping,
  }) async {
    final roomId = int.tryParse(chatId);
    if (roomId == null || roomId <= 0) return;
    await ZenoraApiClient.instance.updateTypingState(
      roomId: roomId,
      isTyping: isTyping,
    );
  }

  Future<Map<String, dynamic>> fetchTypingStatus({
    required String chatId,
  }) async {
    final roomId = int.tryParse(chatId);
    if (roomId == null || roomId <= 0) {
      throw const ZenoraApiException(
        'Invalid Zenora conversation identifier.',
        422,
      );
    }
    return ZenoraApiClient.instance.fetchTypingStatus(roomId: roomId);
  }


  Future<List<UserModel>> fetchRoomParticipants({required String chatId}) async {
    final chat = _ref.read(chatsViewModelProvider.notifier).getChatById(chatId);
    final users = await _remoteRepository.loadRoomParticipants(
      chatId: chatId,
      includePresence: chat?.type == ChatType.group,
    );
    final notifier = _ref.read(chatsViewModelProvider.notifier);
    final merged = <String, UserModel>{
      ...notifier.getOtherUsers(),
      for (final user in users)
        if (user.id != null && user.id!.isNotEmpty) user.id!: user,
    };
    notifier.setOtherUsers(merged);
    final currentUserId = _ref.read(userProvider)?.id;
    if (currentUserId != null) {
      await _localRepository.setOtherUsers(merged, currentUserId);
    }
    return users;
  }

  Future<void> syncGroupReadStates({
    required String chatId,
    int? fromMessageId,
    int? toMessageId,
  }) async {
    if (USE_MOCK_DATA ||
        (fromMessageId == null) != (toMessageId == null)) {
      return;
    }
    if (!_groupReadStateSyncInProgress.add(chatId)) return;
    try {
      final chat = _ref.read(chatsViewModelProvider.notifier).getChatById(chatId);
      final currentUserId = _ref.read(userProvider)?.id ?? '';
      final roomId = int.tryParse(chatId) ?? 0;
      if (chat == null || chat.type != ChatType.group ||
          roomId <= 0 || currentUserId.isEmpty) {
        return;
      }

      int readStateFromId;
      int readStateToId;
      if (fromMessageId != null && toMessageId != null) {
        if (fromMessageId <= 0 || toMessageId < fromMessageId) return;
        readStateFromId = fromMessageId;
        readStateToId = toMessageId;
      } else {
        final outgoingIds = chat.messages
            .where((message) =>
                message.senderId == currentUserId && !message.isAnnouncement)
            .map((message) => int.tryParse(message.id ?? '') ?? 0)
            .where((id) => id > 0)
            .toList()
          ..sort();
        if (outgoingIds.isEmpty) return;
        final boundedIds = outgoingIds.length > 200
            ? outgoingIds.sublist(outgoingIds.length - 200)
            : outgoingIds;
        readStateFromId = boundedIds.first;
        readStateToId = boundedIds.last;
      }

      final payload = await ZenoraApiClient.instance.fetchGroupReadStates(
        roomId: roomId,
        fromMessageId: readStateFromId,
        toMessageId: readStateToId,
      );
      final rawStates = payload['group_read_states'];
      if (rawStates is! List) return;
      final notifier = _ref.read(chatsViewModelProvider.notifier);
      var changed = false;
      for (final value in rawStates) {
        if (value is! Map) continue;
        final row = value.map((key, item) => MapEntry(key.toString(), item));
        final messageId = (row['message_id'] ?? '').toString();
        if (messageId.isEmpty) continue;
        final rawCount = row['read_by_count'];
        final count = rawCount is num
            ? rawCount.toInt()
            : int.tryParse(rawCount?.toString() ?? '') ?? 0;
        final rawSeen = row['is_read_by_someone'];
        final seen = rawSeen == true || rawSeen == 1 || count > 0;
        notifier.setMessageReadReceiptState(
          chatId: chatId,
          messageId: messageId,
          readByCount: count,
          isReadBySomeone: seen,
        );
        changed = true;
      }
      if (changed) await _persistCurrentZenoraChats();
    } catch (error) {
      debugPrint('Zenora group read-state sync deferred: $error');
    } finally {
      _groupReadStateSyncInProgress.remove(chatId);
    }
  }

  Future<bool> markVisibleMessagesRead({
    required String chatId,
    required int visibleFromId,
    required int visibleToId,
  }) async {
    final chat = _ref.read(chatsViewModelProvider.notifier).getChatById(chatId);
    if (chat == null ||
        !supportsZenoraVisibleReadState(
          isGroup: chat.type == ChatType.group,
          isPrivate: chat.type == ChatType.private,
          isChannel: chat.type == ChatType.channel,
        ) ||
        visibleFromId <= 0 ||
        visibleToId < visibleFromId) {
      return false;
    }
    final isGroup = chat.type == ChatType.group;
    final result = await _remoteRepository.markRoomRead(
      chatId: chatId,
      lastReadId: visibleToId,
      // room_read.php records trusted viewport ranges only for groups.
      // For DMs and channels, the highest visible message is the canonical monotonic cursor.
      visibleFromId: isGroup ? visibleFromId : null,
      visibleToId: isGroup ? visibleToId : null,
    );
    if (result.appError != null) {
      debugPrint('Zenora visible read receipt failed: ${result.appError}');
      return false;
    }

    _ref.read(chatsViewModelProvider.notifier).setRoomReadState(chatId, visibleToId);
    await _persistCurrentZenoraChats();
    return true;
  }

  Future<Map<String, dynamic>> fetchMentionNotificationStatus({
    required String chatId,
  }) async {
    final roomId = int.tryParse(chatId);
    if (roomId == null || roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    return ZenoraApiClient.instance.fetchMentionNotificationStatus(
      roomId: roomId,
    );
  }

  Future<Map<String, dynamic>> fetchReactionNotificationStatus({
    required String chatId,
  }) async {
    final roomId = int.tryParse(chatId);
    if (roomId == null || roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    return ZenoraApiClient.instance.fetchReactionNotificationStatus(
      roomId: roomId,
    );
  }

  Future<void> markMentionNotificationRead({
    required String chatId,
    required int mentionId,
  }) async {
    final roomId = int.tryParse(chatId);
    if (roomId == null || roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    await ZenoraApiClient.instance.markMentionNotificationRead(
      roomId: roomId,
      mentionId: mentionId,
    );
  }

  Future<void> markReactionNotificationRead({
    required String chatId,
    required int reactionId,
  }) async {
    final roomId = int.tryParse(chatId);
    if (roomId == null || roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    await ZenoraApiClient.instance.markReactionNotificationRead(
      roomId: roomId,
      reactionId: reactionId,
    );
  }

  /// Applies the same room-scoped mutation log as the web client. The event
  /// cursor is persisted so a process restart cannot lose pending changes.
  Future<void> syncMessageMutationEvents(String chatId) async {
    if (USE_MOCK_DATA || !_pinMutationSyncInProgress.add(chatId)) return;
    try {
      final client = ZenoraApiClient.instance;
      final afterId = await client.loadMutationEventCursor(chatId);
      final payload = await _remoteRepository.fetchMessageMutationEvents(
        chatId: chatId,
        afterEventId: afterId,
        limit: 50,
      );
      final events = payload['events'] as List<dynamic>;
      final viewModel = _ref.read(chatsViewModelProvider.notifier);
      var hasPinChanges = false;
      var changedMessages = false;
      for (final value in events) {
        if (value is! Map) continue;
        final event = value.map((key, item) => MapEntry(key.toString(), item));
        final eventType = (event['event_type'] ?? '').toString();
        final messageId = (event['message_id'] ?? '').toString();
        final rawPayload = event['payload'];
        final eventPayload = rawPayload is Map
            ? rawPayload.map((key, item) => MapEntry(key.toString(), item))
            : <String, dynamic>{};
        if (messageId.isNotEmpty && eventType == 'message.edited') {
          final text = eventPayload['text'];
          if (text is String) {
            viewModel.applyRemoteTextEdit(
              chatId: chatId,
              messageId: messageId,
              text: text,
              editVersion: int.tryParse((eventPayload['edit_version'] ?? '').toString()) ?? 0,
            );
            changedMessages = true;
          }
        } else if (messageId.isNotEmpty &&
            (eventType == 'message.deleted_for_me' ||
                eventType == 'message.deleted_for_all')) {
          viewModel.removeZenoraMessageById(chatId, messageId);
          changedMessages = true;
          hasPinChanges = true;
        } else if (eventType == 'message.pinned' ||
            eventType == 'message.unpinned' ||
            eventType == 'message.pinned_for_me' ||
            eventType == 'message.unpinned_for_me') {
          hasPinChanges = true;
        }
      }
      final nextCursor = int.tryParse(
            (payload['next_after_event_id'] ?? afterId).toString(),
          ) ??
          afterId;
      if (hasPinChanges) await loadPinnedMessages(chatId);
      // Persist applied message changes before advancing the durable event
      // cursor. A process death between these operations must replay the batch.
      if (changedMessages) await _persistCurrentZenoraChats();
      if (nextCursor > afterId) {
        await client.saveMutationEventCursor(chatId, nextCursor);
        _pinMutationEventCursors[chatId] = nextCursor;
      }
    } catch (error) {
      debugPrint('Zenora mutation event sync deferred for $chatId: $error');
    } finally {
      _pinMutationSyncInProgress.remove(chatId);
    }
  }

  @Deprecated('Use toggleMessagePin; pin changes must be confirmed by Zenora.')
  void pinMessageClient(String msgId, String chatId) {
    unawaited(toggleMessagePin(msgId, chatId).catchError((error) {
      debugPrint('Zenora message pin failed: $error');
      return false;
    }));
  }

  @Deprecated('Use explicit server pin state instead of toggling.')
  void pinMessageServer(String msgId, String chatId) {
    // Deliberately no-op: legacy Socket.IO pin events are not authoritative
    // for the PHP-backed message pin model.
  }

  /// Performs a server-confirmed single or bulk message deletion.
  /// Local rows are removed only after the API confirms every requested ID.
  Future<Map<String, dynamic>> deleteMessages({
    required String roomId,
    required List<MessageModel> messages,
    required String deleteScope,
  }) async {
    final parsedRoomId = int.tryParse(roomId.trim()) ?? 0;
    final ids = messages.map((message) => int.tryParse(message.id ?? '') ?? 0)
        .toList(growable: false);
    if (parsedRoomId <= 0 || ids.isEmpty || ids.length > 50 ||
        ids.any((id) => id <= 0) ||
        !const <String>{'me', 'both'}.contains(deleteScope)) {
      throw const ZenoraApiException('INVALID_MESSAGE_DELETE_REQUEST', 422);
    }
    final response = await _remoteRepository.deleteMessages(
      roomId: parsedRoomId,
      messageIds: ids,
      deleteScope: deleteScope,
    );
    final confirmed = (response['deleted_message_ids'] as List)
        .map((value) => int.parse(value.toString())).toSet();
    if (confirmed.length != ids.toSet().length ||
        !confirmed.containsAll(ids)) {
      throw const ZenoraApiException('MESSAGE_DELETE_NOT_CONFIRMED', 502);
    }
    final notifier = _ref.read(chatsViewModelProvider.notifier);
    for (final message in messages) {
      notifier.removeZenoraMessageById(roomId, message.id!);
    }
    final currentUserId = _ref.read(userProvider)?.id;
    if (currentUserId != null && currentUserId.isNotEmpty) {
      _localRepository.setChats(_ref.read(chatsViewModelProvider), currentUserId);
    }
    return response;
  }

  /// Clears every message page in a private DM through the existing message
  /// deletion API. Pages are fetched and deleted in bounded 50-message batches,
  /// preserving the conversation itself and its normal reopen behavior.
  Future<Map<String, dynamic>> clearPrivateChatHistory({
    required String roomId,
    required String deleteScope,
  }) async {
    final parsedRoomId = int.tryParse(roomId.trim()) ?? 0;
    if (parsedRoomId <= 0 ||
        !const <String>{'me', 'both'}.contains(deleteScope)) {
      throw const ZenoraApiException('INVALID_CHAT_HISTORY_CLEAR_REQUEST', 422);
    }

    final notifier = _ref.read(chatsViewModelProvider.notifier);
    var chat = notifier.getChatById(roomId);
    if (chat == null || chat.type != ChatType.private || chat.isSavedMessages) {
      throw const ZenoraApiException('PRIVATE_CHAT_REQUIRED', 422);
    }

    final processedIds = <int>{};
    var deletedCount = 0;
    var loadedPages = 0;

    while (true) {
      chat = notifier.getChatById(roomId);
      if (chat == null) {
        throw const ZenoraApiException('ROOM_NOT_FOUND', 404);
      }

      final batch = <MessageModel>[];
      for (final message in chat.messages) {
        final id = int.tryParse(message.id ?? '') ?? 0;
        if (id <= 0 || !processedIds.add(id)) continue;
        if (message.isAnnouncement ||
            message.messageType == MessageType.announcement) {
          continue;
        }
        batch.add(message);
        if (batch.length == 50) break;
      }

      if (batch.isNotEmpty) {
        await deleteMessages(
          roomId: roomId,
          messages: batch,
          deleteScope: deleteScope,
        );
        deletedCount += batch.length;
        continue;
      }

      final cursor = (chat.nextPage ?? '').trim();
      if (cursor.isEmpty || cursor == ChatModel.noMoreHistoryCursor) break;
      if (loadedPages >= 500) {
        throw const ZenoraApiException('CHAT_HISTORY_PAGE_LIMIT_REACHED', 422);
      }

      final previousCursor = cursor;
      final previousMessageCount = chat.messages.length;
      final loaded = await loadOldMsgs(
        chatId: roomId,
        count: 100,
        pageMsgId: cursor,
      );
      if (!loaded) {
        throw const ZenoraApiException('CHAT_HISTORY_FETCH_FAILED', 502);
      }
      loadedPages++;

      final refreshed = notifier.getChatById(roomId);
      if (refreshed == null) {
        throw const ZenoraApiException('ROOM_NOT_FOUND', 404);
      }
      if (refreshed.nextPage == previousCursor &&
          refreshed.messages.length <= previousMessageCount) {
        throw const ZenoraApiException('CHAT_HISTORY_CURSOR_STALLED', 502);
      }
    }

    await getUserChats(forceRefresh: true);
    return <String, dynamic>{
      'ok': true,
      'room_id': parsedRoomId,
      'delete_scope': deleteScope,
      'deleted_count': deletedCount,
    };
  }

  // Legacy compatibility entry point. New outgoing deletions must use
  // Zenora's authenticated PHP delete API; the old Socket.IO client event
  // only removed a local row and could leave the other participants unchanged.
  void deleteMsg(
    String msgId,
    String chatId,
    DeleteMessageType deleteType, {
    bool isFromServer = false,
    bool isUsingMsgLocalId = false,
  }) {
    final viewModel = _ref.read(chatsViewModelProvider.notifier);

    // Keep compatibility with the retired server event while routing every
    // locally initiated server-message deletion through the authoritative API.
    if (isFromServer) {
      viewModel.deleteMessage(msgId, chatId);
      _localRepository.setChats(
        _ref.read(chatsViewModelProvider),
        _ref.read(userProvider)!.id!,
      );
      return;
    }

    final chat = viewModel.getChatById(chatId);
    if (chat == null) return;

    MessageModel? targetMessage;
    for (final candidate in chat.messages) {
      final matches = isUsingMsgLocalId
          ? candidate.localId == msgId || candidate.id == msgId
          : candidate.id == msgId || candidate.localId == msgId;
      if (matches) {
        targetMessage = candidate;
        break;
      }
    }
    if (targetMessage == null) return;

    final serverId = int.tryParse(targetMessage.id ?? '') ?? 0;
    if (serverId <= 0) {
      // A not-yet-acknowledged message has no server copy to delete.
      viewModel.deleteMessage(msgId, chatId);
      _localRepository.setChats(
        _ref.read(chatsViewModelProvider),
        _ref.read(userProvider)!.id!,
      );
      return;
    }

    // Saved Messages is always private to the account. In ordinary private
    // chats, groups and channels, the API validates who may delete for all.
    final deleteScope = chat.isSavedMessages ||
            deleteType == DeleteMessageType.onlyMe
        ? 'me'
        : 'both';

    unawaited(() async {
      try {
        await deleteMessages(
          roomId: chatId,
          messages: <MessageModel>[targetMessage!],
          deleteScope: deleteScope,
        );
      } catch (error, stackTrace) {
        debugPrint('Zenora message deletion failed: $error');
        debugPrint(stackTrace.toString());
      }
    }());
  }

  // Edit text locally first, persist the operation, then reconcile with Zenora.
  Future<void> editMsg(
    String msgId,
    String chatId,
    String content, {
    required ChatType chatType,
    required String? encryptionKey,
    required String? initializationVector,
  }) async {
    if (content.trim().isEmpty) return;

    if (USE_MOCK_DATA) {
      final encryptionService = EncryptionService.instance;
      final text = encryptionService.encrypt(
        chatType: chatType,
        msg: content,
        encryptionKey: encryptionKey,
        initializationVector: initializationVector,
      );
      final msgEvent = EditMessageEvent(
        {
          'chatId': chatId,
          'senderId': _ref.read(userProvider)!.id,
          'messageId': msgId,
          'content': text
        },
        controller: this,
        msgId: msgId,
        chatId: chatId,
        onEventComplete: (Map<String, dynamic> res) {},
      );
      _eventHandler.addEvent(msgEvent);
      _ref.read(chatsViewModelProvider.notifier).editMessage(
            msgId: msgId,
            chatId: chatId,
            content: content,
          );
      await _persistCurrentZenoraChats();
      return;
    }

    final chat =
        _ref.read(chatsViewModelProvider.notifier).getChatById(chatId);
    if (chat == null) return;
    MessageModel? originalMessage;
    for (final candidate in chat.messages) {
      if (candidate.id == msgId) {
        originalMessage = candidate;
        break;
      }
    }
    if (originalMessage == null ||
        originalMessage.messageContentType != MessageContentType.text ||
        originalMessage.content is! TextContent) {
      return;
    }

    final originalText = originalMessage.content!.getContent();
    if (originalText == content) return;
    final pendingMessage = originalMessage.copyWith(
      content:
          (originalMessage.content as TextContent).copyWith(text: content),
      isEdited: true,
      editPending: true,
      editOperationId: const Uuid().v4(),
      editOriginalText: originalText,
    );
    _ref.read(chatsViewModelProvider.notifier).replaceMessage(
          chatId: chatId,
          message: pendingMessage,
        );
    await _persistCurrentZenoraChats();
    await _sendPendingZenoraEdit(chatId: chatId, messageId: msgId);
  }

  // receive a message

  Future<ChatModel> getChat(String chatID) async {
    final sessionID = _ref.read(tokenProvider);
    final response = await _remoteRepository.getChat(sessionID!, chatID);
    return response.chat!;
  }

  Future<void> addNewGroupToChats(Map<String, dynamic> res) async {
    List<String> memberIds =
        List<String>.from(res['members'].map((member) => member['user']));
    List<String> admins = List<String>.from(res['members']
        .where((member) => member['Role'] == 'admin')
        .map((member) => member['user']));
    ChatModel chat = ChatModel(
      title: res['name'],
      userIds: memberIds,
      type: ChatType.getType(res['type']),
      messages: [],
      id: res['id'],
      admins: admins,
    );
    _ref.read(chatsViewModelProvider.notifier).addChat(chat);
  }

  Future<void> updateExistingGroup(Map<String, dynamic> res) async {
    print(res);
    _ref.read(chatsViewModelProvider.notifier).updateGroup(
          chatId: res['id'],
          messagingPermission: res['messagingPermission'],
          members: res['members'],
          admins: res['admins'],
        );
  }

  Future<UserModel?> getOtherUser(String id) async {
    UserModel? user =
        await _remoteRepository.getOtherUser(_ref.read(tokenProvider)!, id);

    user ??= UserModel(
      username: '',
      screenFirstName: 'Not',
      screenLastName: 'Found',
      email: '',
      status: '',
      bio: '',
      maxFileSize: 0,
      automaticDownloadEnable: false,
      lastSeenPrivacy: '',
      readReceiptsEnablePrivacy: false,
      storiesPrivacy: '',
      picturePrivacy: '',
      invitePermissionsPrivacy: '',
      phone: '',
      id: '',
    );
    return user;
  }

  void restoreOtherUsers(Map<String, UserModel> otherUsers) {
    _localRepository.setOtherUsers(otherUsers, _ref.read(userProvider)!.id!);
  }


  /// Sends a native circular video note through Zenora's PHP media API.
  /// localMessageId is reused by the durable retry loop so a lost HTTP ACK
  /// cannot create a second server message.
  Future<bool> sendVideoNote({
    required String chatId,
    required String filePath,
    String? fileName,
    String caption = '',
    int durationSeconds = 0,
    String? thumbnailPath,
    String? replyToMessageId,
    String? localMessageId,
  }) async {
    final normalizedChatId = chatId.trim();
    if (normalizedChatId.isEmpty || filePath.trim().isEmpty) return false;

    final normalizedCaption = caption.trim();
    final resolvedFileName = (fileName ?? '').trim().isNotEmpty
        ? fileName!.trim()
        : (Uri.file(filePath).pathSegments.isNotEmpty
            ? Uri.file(filePath).pathSegments.last
            : 'video-note.mp4');
    final content = VideoContent(
      fileName: resolvedFileName,
      filePath: filePath,
      duration: durationSeconds > 0 ? durationSeconds : null,
      isVideoNote: true,
      caption: normalizedCaption.isEmpty ? null : normalizedCaption,
    );

    if (USE_MOCK_DATA) {
      final localChat = _ref.read(chatsViewModelProvider.notifier).getChatById(normalizedChatId);
      if (localChat == null) return false;
      await sendMsg(
        content: content,
        msgType: MessageType.normal,
        contentType: MessageContentType.video,
        chatType: localChat.type,
        chatModel: localChat,
        parentMessgeId: replyToMessageId,
        encryptionKey: localChat.encryptionKey,
        initializationVector: localChat.initializationVector,
      );
      return true;
    }

    final userId = _ref.read(userProvider)?.id;
    if (userId == null) return false;
    final notifier = _ref.read(chatsViewModelProvider.notifier);
    final chat = notifier.getChatById(normalizedChatId);
    if (chat == null) return false;

    late final String operationLocalId;
    if (localMessageId == null || localMessageId.trim().isEmpty) {
      final identifier = notifier.addSentMessage(
        content: content,
        chatId: normalizedChatId,
        msgType: MessageType.normal,
        msgContentType: MessageContentType.video,
        parentMessageId: replyToMessageId,
        isForward: false,
      );
      operationLocalId = identifier.msgLocalId;
    } else {
      MessageModel? pending;
      for (final candidate in chat.messages) {
        if (candidate.localId == localMessageId &&
            candidate.id == null &&
            candidate.content is VideoContent &&
            (candidate.content as VideoContent).isVideoNote) {
          pending = candidate;
          break;
        }
      }
      if (pending == null) return false;
      final pendingContent = pending.content as VideoContent;
      if (pendingContent.uploadFailed || pendingContent.isUploading) return false;
      operationLocalId = localMessageId;
    }

    final operationKey = '$normalizedChatId:$operationLocalId';
    if (!_videoNoteSendInProgress.add(operationKey)) return false;
    final attemptNumber = await _beginAutomaticMediaAttempt(
      chatId: normalizedChatId, localMessageId: operationLocalId,
    );
    if (attemptNumber == 0) {
      _videoNoteSendInProgress.remove(operationKey);
      return false;
    }
    final cancelToken = CancelToken();
    _videoNoteUploadCancelTokens[operationKey] = cancelToken;
    _videoNoteUploadLastProgress.remove(operationKey);

    try {
      await _persistCurrentZenoraChats();
      notifier.updateVideoNoteUploadState(
        chatId: normalizedChatId,
        localMessageId: operationLocalId,
        progress: 0,
        isUploading: true,
        uploadFailed: false,
        clearUploadError: true,
      );

      final result = await _remoteRepository.sendVideoNote(
        chatId: normalizedChatId,
        filePath: filePath,
        clientMessageId: operationLocalId,
        caption: normalizedCaption,
        durationSeconds: durationSeconds,
        thumbnailPath: thumbnailPath,
        replyToMessageId: replyToMessageId,
        cancelToken: cancelToken,
        onUploadProgress: (sentBytes, totalBytes) {
          if (cancelToken.isCancelled || totalBytes <= 0) return;
          final percent = ((sentBytes / totalBytes) * 100).floor().clamp(0, 100);
          if (_videoNoteUploadLastProgress[operationKey] == percent) return;
          _videoNoteUploadLastProgress[operationKey] = percent;
          notifier.updateVideoNoteUploadState(
            chatId: normalizedChatId,
            localMessageId: operationLocalId,
            progress: percent / 100,
            isUploading: true,
            uploadFailed: false,
            clearUploadError: true,
          );
        },
      );

      final message = result.message;
      final serverMessageId =
          (message?['message_id'] ?? message?['id'] ?? '').toString();
      if (result.appError != null || serverMessageId.isEmpty || serverMessageId == '0') {
        final wasCancelled = cancelToken.isCancelled;
        notifier.updateVideoNoteUploadState(
          chatId: normalizedChatId,
          localMessageId: operationLocalId,
          progress: 0,
          isUploading: false,
          uploadFailed: true,
          uploadError: wasCancelled ? 'Upload cancelled. Tap to retry.' : result.appError.toString(),
          clearUploadError: false,
        );
        if (!wasCancelled) {
          await _handleAutomaticMediaFailure(
            chatId: normalizedChatId,
            localMessageId: operationLocalId,
            attemptNumber: attemptNumber,
            error: result.appError?.error ?? 'Video Note send was not confirmed.',
            statusCode: result.appError?.code,
          );
        } else {
          await _persistCurrentZenoraChats();
        }
        return false;
      }

      notifier.updateVideoNoteUploadState(
        chatId: normalizedChatId,
        localMessageId: operationLocalId,
        progress: 1,
        isUploading: false,
        uploadFailed: false,
        clearUploadError: true,
      );
      final rawReplyPreview = message?['reply_preview'];
      final replyPreview = rawReplyPreview is Map
          ? rawReplyPreview.map(
              (key, value) => MapEntry(key.toString(), value),
            )
          : null;
      await updateMessageId(
        msgId: serverMessageId,
        msgLocalId: operationLocalId,
        chatId: normalizedChatId,
        isAppropriate: true,
        replyPreview: replyPreview,
      );
      await _clearAutomaticMediaRetry(normalizedChatId, operationLocalId);
      return true;
    } catch (error, stackTrace) {
      if (!cancelToken.isCancelled) {
        debugPrint('Zenora video note send failed: $error');
        debugPrint(stackTrace.toString());
        await _handleAutomaticMediaFailure(
          chatId: normalizedChatId,
          localMessageId: operationLocalId,
          attemptNumber: attemptNumber,
          error: error is ZenoraApiException ? error.message : 'Video Note upload failed.',
          statusCode: error is ZenoraApiException ? error.statusCode : null,
        );
      } else {
        await _persistCurrentZenoraChats();
      }
      return false;
    } finally {
      _videoNoteSendInProgress.remove(operationKey);
      _videoNoteUploadCancelTokens.remove(operationKey);
      _videoNoteUploadLastProgress.remove(operationKey);
    }
  }

  void cancelVideoNoteUpload({
    required String chatId,
    required String localMessageId,
  }) {
    final token = _videoNoteUploadCancelTokens['$chatId:$localMessageId'];
    if (token != null && !token.isCancelled) {
      token.cancel('Video Note upload cancelled by user.');
    }
  }

  void retryVideoNoteUpload({
    required String chatId,
    required String localMessageId,
  }) {
    final chat = _ref.read(chatsViewModelProvider.notifier).getChatById(chatId);
    if (chat == null) return;
    MessageModel? pending;
    for (final message in chat.messages) {
      if (message.localId == localMessageId && message.id == null &&
          message.content is VideoContent &&
          (message.content as VideoContent).isVideoNote) {
        pending = message;
        break;
      }
    }
    if (pending == null) return;
    final video = pending.content as VideoContent;
    final path = (video.filePath ?? '').trim();
    if (path.isEmpty) return;
    _ref.read(chatsViewModelProvider.notifier).updateVideoNoteUploadState(
      chatId: chatId,
      localMessageId: localMessageId,
      progress: 0,
      isUploading: false,
      uploadFailed: false,
      clearUploadError: true,
    );
    unawaited(sendVideoNote(
      chatId: chatId,
      filePath: path,
      fileName: video.fileName,
      caption: video.caption ?? '',
      durationSeconds: video.duration ?? 0,
      replyToMessageId: pending.parentMessage,
      localMessageId: localMessageId,
    ));
  }

  void cancelVoiceMessageUpload({
    required String chatId,
    required String localMessageId,
  }) {
    final key = '$chatId:$localMessageId';
    final token = _voiceUploadCancelTokens[key];
    if (token != null && !token.isCancelled) {
      token.cancel('Voice upload cancelled by user.');
    }
  }

  void retryVoiceMessageUpload({
    required String chatId,
    required String localMessageId,
  }) {
    _ref.read(chatsViewModelProvider.notifier).updateVoiceUploadState(
      chatId: chatId,
      localMessageId: localMessageId,
      progress: 0,
      isUploading: false,
      uploadFailed: false,
      clearUploadError: true,
    );
    unawaited(_sendPendingZenoraVoiceMessage(
      chatId: chatId,
      localMessageId: localMessageId,
    ));
  }

  Future<void> _sendPendingZenoraVoiceMessage({
    required String chatId,
    required String localMessageId,
  }) async {
    if (USE_MOCK_DATA) return;
    final operationKey = '$chatId:$localMessageId';
    if (!_voiceSendInProgress.add(operationKey)) return;
    final attemptNumber = await _beginAutomaticMediaAttempt(
      chatId: chatId, localMessageId: localMessageId,
    );
    if (attemptNumber == 0) {
      _voiceSendInProgress.remove(operationKey);
      return;
    }

    final cancelToken = CancelToken();
    _voiceUploadCancelTokens[operationKey] = cancelToken;
    _voiceUploadLastProgress.remove(operationKey);
    final chatNotifier = _ref.read(chatsViewModelProvider.notifier);
    String? sourceFilePath;

    try {
      final chat = chatNotifier.getChatById(chatId);
      if (chat == null) return;
      MessageModel? pendingMessage;
      for (final candidate in chat.messages) {
        if (candidate.localId == localMessageId) {
          pendingMessage = candidate;
          break;
        }
      }
      if (pendingMessage == null ||
          pendingMessage.id != null ||
          pendingMessage.senderId != _ref.read(userProvider)?.id ||
          pendingMessage.messageType != MessageType.normal ||
          pendingMessage.messageContentType != MessageContentType.audio ||
          pendingMessage.content is! AudioContent) {
        return;
      }

      final voice = pendingMessage.content as AudioContent;
      // Failed transfers stay pending for an explicit user retry; routine
      // room refreshes must not repeatedly restart a failed upload.
      if (voice.uploadFailed) return;
      sourceFilePath = (voice.filePath ?? '').trim();
      if (sourceFilePath!.isEmpty) return;

      chatNotifier.updateVoiceUploadState(
        chatId: chatId,
        localMessageId: localMessageId,
        progress: 0,
        isUploading: true,
        uploadFailed: false,
        clearUploadError: true,
      );

      final result = await _remoteRepository.sendVoiceMessage(
        chatId: chatId,
        filePath: sourceFilePath!,
        clientMessageId: pendingMessage.localId,
        durationSeconds: voice.duration ?? 0,
        replyToMessageId: pendingMessage.parentMessage,
        isMusic: voice.isMusic == true,
        audioTitle: voice.title,
        audioArtist: voice.artist,
        audioAlbum: voice.album,
        artworkPath: voice.artworkPath,
        cancelToken: cancelToken,
        onUploadProgress: (sentBytes, totalBytes) {
          if (cancelToken.isCancelled || totalBytes <= 0) return;
          final percent =
              (sentBytes * 100 ~/ totalBytes).clamp(0, 99).toInt();
          if (_voiceUploadLastProgress[operationKey] == percent) return;
          _voiceUploadLastProgress[operationKey] = percent;
          chatNotifier.updateVoiceUploadState(
            chatId: chatId,
            localMessageId: localMessageId,
            progress: percent / 100,
            isUploading: true,
            uploadFailed: false,
          );
        },
      );

      if (cancelToken.isCancelled) {
        chatNotifier.deleteMessage(localMessageId, chatId);
        final cancelledFile = File(sourceFilePath!);
        if (await cancelledFile.exists()) {
          try { await cancelledFile.delete(); } catch (_) {}
        }
        await _persistCurrentZenoraChats();
        return;
      }

      final responseMessage = result.message;
      final serverMessageId =
          (responseMessage?['message_id'] ?? responseMessage?['id'] ?? '').toString();
      if (result.appError != null ||
          serverMessageId.isEmpty ||
          serverMessageId == '0') {
        chatNotifier.updateVoiceUploadState(
          chatId: chatId,
          localMessageId: localMessageId,
          progress: 0,
          isUploading: false,
          uploadFailed: true,
          uploadError: result.appError?.error ??
              'The server did not confirm this voice message. Tap to retry.',
        );
        debugPrint('Zenora voice message remains pending: ${result.appError?.error ?? 'missing server id'}');
        await _handleAutomaticMediaFailure(
          chatId: chatId, localMessageId: localMessageId,
          attemptNumber: attemptNumber,
          error: result.appError?.error ?? 'Voice message send was not confirmed.',
          statusCode: result.appError?.code,
        );
        return;
      }

      chatNotifier.updateVoiceUploadState(
        chatId: chatId,
        localMessageId: localMessageId,
        progress: 1,
        isUploading: false,
        uploadFailed: false,
        clearUploadError: true,
      );
      final rawReplyPreview = responseMessage?['reply_preview'];
      final replyPreview = rawReplyPreview is Map
          ? rawReplyPreview.map(
              (key, value) => MapEntry(key.toString(), value),
            )
          : null;
      await updateMessageId(
        msgId: serverMessageId,
        msgLocalId: localMessageId,
        chatId: chatId,
        isAppropriate: true,
        replyPreview: replyPreview,
      );
      await _clearAutomaticMediaRetry(chatId, localMessageId);
    } catch (error, stackTrace) {
      if (cancelToken.isCancelled) {
        chatNotifier.deleteMessage(localMessageId, chatId);
        final cancelledFilePath = sourceFilePath;
        if (cancelledFilePath != null && cancelledFilePath.isNotEmpty) {
          final cancelledFile = File(cancelledFilePath);
          if (await cancelledFile.exists()) {
            try { await cancelledFile.delete(); } catch (_) {}
          }
        }
      } else {
        chatNotifier.updateVoiceUploadState(
          chatId: chatId,
          localMessageId: localMessageId,
          progress: 0,
          isUploading: false,
          uploadFailed: true,
          uploadError: error is ZenoraApiException
              ? error.message
              : 'Voice upload failed. Check your connection and tap to retry.',
        );
        debugPrint('Zenora voice message send failed: $error');
        debugPrint(stackTrace.toString());
        await _handleAutomaticMediaFailure(
          chatId: chatId, localMessageId: localMessageId,
          attemptNumber: attemptNumber,
          error: error is ZenoraApiException ? error.message : 'Voice upload failed.',
          statusCode: error is ZenoraApiException ? error.statusCode : null,
        );
      }
      await _persistCurrentZenoraChats();
    } finally {
      _voiceUploadCancelTokens.remove(operationKey);
      _voiceUploadLastProgress.remove(operationKey);
      _voiceSendInProgress.remove(operationKey);
    }
  }


  /// Adds an optimistic native video message and uploads it through Zenora.
  /// The message local id doubles as the retry operation ID.
  Future<bool> sendVideoMessage({
    required String chatId,
    required String filePath,
    String? fileName,
    String caption = '',
    int durationSeconds = 0,
    String? replyToMessageId,
    String? localMessageId,
  }) async {
    final normalizedChatId = chatId.trim();
    final normalizedPath = filePath.trim();
    if (normalizedChatId.isEmpty || normalizedPath.isEmpty) return false;
    final file = File(normalizedPath);
    if (!await file.exists()) return false;
    final mime = (lookupMimeType(normalizedPath) ?? 'video/mp4').toLowerCase();
    if (!mime.startsWith('video/')) return false;
    final resolvedName = (fileName ?? '').trim().isNotEmpty
        ? fileName!.trim()
        : normalizedPath.split('/').last;
    final content = VideoContent(
      fileName: resolvedName,
      filePath: normalizedPath,
      duration: durationSeconds > 0 ? durationSeconds : null,
      caption: caption.trim().isEmpty ? null : caption,
      mime: mime,
      sizeBytes: await file.length(),
      isVideoNote: false,
    );

    if (USE_MOCK_DATA) {
      final chat = _ref.read(chatsViewModelProvider.notifier).getChatById(normalizedChatId);
      if (chat == null) return false;
      await sendMsg(
        content: content,
        msgType: MessageType.normal,
        contentType: MessageContentType.video,
        chatType: chat.type,
        chatModel: chat,
        parentMessgeId: replyToMessageId,
        encryptionKey: chat.encryptionKey,
        initializationVector: chat.initializationVector,
      );
      return true;
    }

    final currentUserId = _ref.read(userProvider)?.id;
    final chat = _ref.read(chatsViewModelProvider.notifier).getChatById(normalizedChatId);
    if (currentUserId == null || chat == null) return false;

    late final String operationLocalId;
    if (localMessageId == null || localMessageId.trim().isEmpty) {
      final identifier = _ref.read(chatsViewModelProvider.notifier).addSentMessage(
        content: content,
        chatId: normalizedChatId,
        msgType: MessageType.normal,
        msgContentType: MessageContentType.video,
        parentMessageId: replyToMessageId,
        isForward: false,
      );
      operationLocalId = identifier.msgLocalId;
    } else {
      final pending = chat.messages.any((candidate) =>
          candidate.localId == localMessageId &&
          candidate.id == null &&
          candidate.messageContentType == MessageContentType.video &&
          candidate.content is VideoContent &&
          !(candidate.content as VideoContent).isVideoNote);
      if (!pending) return false;
      operationLocalId = localMessageId;
    }

    await _persistCurrentZenoraChats();
    return _sendPendingZenoraVideoMessage(
      chatId: normalizedChatId,
      localMessageId: operationLocalId,
    );
  }

  Future<bool> _sendPendingZenoraVideoMessage({
    required String chatId,
    required String localMessageId,
  }) async {
    if (USE_MOCK_DATA) return false;
    final operationKey = '$chatId:$localMessageId';
    if (!_videoSendInProgress.add(operationKey)) return false;
    final attemptNumber = await _beginAutomaticMediaAttempt(
      chatId: chatId, localMessageId: localMessageId,
    );
    if (attemptNumber == 0) {
      _videoSendInProgress.remove(operationKey);
      return false;
    }
    final cancelToken = CancelToken();
    _videoUploadCancelTokens[operationKey] = cancelToken;
    _videoUploadLastProgress.remove(operationKey);
    final notifier = _ref.read(chatsViewModelProvider.notifier);
    String? sourcePath;

    Future<void> removeCancelledMessage() async {
      notifier.deleteMessage(localMessageId, chatId);
      final path = sourcePath;
      if (path != null && path.isNotEmpty) {
        final file = File(path);
        if (await file.exists()) {
          try { await file.delete(); } catch (_) {}
        }
      }
      await _persistCurrentZenoraChats();
    }

    try {
      final chat = notifier.getChatById(chatId);
      if (chat == null) return false;
      MessageModel? pending;
      for (final candidate in chat.messages) {
        if (candidate.localId == localMessageId) {
          pending = candidate;
          break;
        }
      }
      if (pending == null ||
          pending.id != null ||
          pending.senderId != _ref.read(userProvider)?.id ||
          pending.messageContentType != MessageContentType.video ||
          pending.content is! VideoContent ||
          (pending.content as VideoContent).isVideoNote) {
        return false;
      }

      var video = pending.content as VideoContent;
      if (video.uploadFailed || video.isUploading) return false;
      sourcePath = (video.filePath ?? '').trim();
      if (sourcePath!.isEmpty || !await File(sourcePath!).exists()) return false;

      // Prepare once before the upload starts so the optimistic bubble already
      // knows the real display dimensions. The API upload path reuses this
      // processor cache, avoiding a second poster/metadata decode.
      final mediaBundle =
          await ZenoraMediaProcessor.instance.prepareVideo(sourcePath!);
      final preparedWidth = mediaBundle?.sourceWidth ?? 0;
      final preparedHeight = mediaBundle?.sourceHeight ?? 0;
      if (preparedWidth > 0 && preparedHeight > 0) {
        final latestChat = notifier.getChatById(chatId);
        if (latestChat != null) {
          for (final latestMessage in latestChat.messages) {
            if (latestMessage.localId != localMessageId ||
                latestMessage.content is! VideoContent) {
              continue;
            }
            final latestVideo = latestMessage.content as VideoContent;
            if (latestVideo.videoWidth != preparedWidth ||
                latestVideo.videoHeight != preparedHeight) {
              video = latestVideo.copyWith(
                videoWidth: preparedWidth,
                videoHeight: preparedHeight,
              );
              notifier.replaceMessage(
                chatId: chatId,
                message: latestMessage.copyWith(
                  content: latestVideo.copyWith(
                    videoWidth: preparedWidth,
                    videoHeight: preparedHeight,
                  ),
                ),
              );
              await _persistCurrentZenoraChats();
            }
            break;
          }
        }
      }

      notifier.updateVideoUploadState(
        chatId: chatId,
        localMessageId: localMessageId,
        progress: 0,
        isUploading: true,
        uploadFailed: false,
        clearUploadError: true,
      );
      await _persistCurrentZenoraChats();

      final result = await _remoteRepository.sendVideoMessage(
        chatId: chatId,
        filePath: sourcePath!,
        clientMessageId: pending.localId,
        caption: video.caption ?? '',
        durationSeconds: video.duration ?? 0,
        replyToMessageId: pending.parentMessage,
        cancelToken: cancelToken,
        onUploadProgress: (sentBytes, totalBytes) {
          if (cancelToken.isCancelled || totalBytes <= 0) return;
          final percent = (sentBytes * 100 ~/ totalBytes).clamp(0, 99).toInt();
          if (_videoUploadLastProgress[operationKey] == percent) return;
          _videoUploadLastProgress[operationKey] = percent;
          notifier.updateVideoUploadState(
            chatId: chatId,
            localMessageId: localMessageId,
            progress: percent / 100,
            isUploading: true,
            uploadFailed: false,
          );
        },
      );

      if (cancelToken.isCancelled) {
        await removeCancelledMessage();
        return false;
      }

      final response = result.message;
      final serverMessageId =
          (response?['message_id'] ?? response?['id'] ?? '').toString();
      if (result.appError != null ||
          response == null ||
          serverMessageId.isEmpty ||
          serverMessageId == '0') {
        notifier.updateVideoUploadState(
          chatId: chatId,
          localMessageId: localMessageId,
          progress: 0,
          isUploading: false,
          uploadFailed: true,
          uploadError: result.appError?.error ??
              'Video upload failed. Check your connection and tap to retry.',
        );
        await _handleAutomaticMediaFailure(
          chatId: chatId, localMessageId: localMessageId,
          attemptNumber: attemptNumber,
          error: result.appError?.error ?? 'Video upload failed.',
          statusCode: result.appError?.code,
        );
        return false;
      }

      final completedVideo = video.copyWith(
        filePath: sourcePath,
        uploadProgress: 1,
        isUploading: false,
        uploadFailed: false,
        clearUploadError: true,
      );
      notifier.updateVideoUploadState(
        chatId: chatId,
        localMessageId: localMessageId,
        progress: 1,
        isUploading: false,
        uploadFailed: false,
        clearUploadError: true,
      );
      await updateMessageId(
        msgId: serverMessageId,
        msgLocalId: localMessageId,
        chatId: chatId,
        isAppropriate: true,
      );
      final localUpdated = pending.copyWith(
        id: serverMessageId,
        content: completedVideo,
        isAppropriate: true,
      );
      notifier.replaceMessage(chatId: chatId, message: localUpdated);

      try {
        final parsedId = int.tryParse(serverMessageId);
        if (parsedId != null && parsedId > 0) {
          final canonicalPage = await _remoteRepository.loadOldMsgs(
            sessionId: _ref.read(tokenProvider) ?? '',
            chatId: chatId,
            count: 8,
            pageMsgId: '',
            afterMessageId: parsedId > 1 ? parsedId - 1 : 0,
            encryptionKey: chat.encryptionKey ?? '',
            initializationVector: chat.initializationVector ?? '',
            chatType: chat.type,
            isFiltered: chat.isFiltered,
          );
          final canonical = canonicalPage.messages.where((message) => message.id == serverMessageId);
          if (canonical.isNotEmpty && canonical.first.content is VideoContent) {
            final canonicalVideo = canonical.first.content as VideoContent;
            final hydrated = canonicalVideo.copyWith(
              filePath: sourcePath,
              videoWidth: video.videoWidth ?? canonicalVideo.videoWidth,
              videoHeight: video.videoHeight ?? canonicalVideo.videoHeight,
              uploadProgress: 1,
              isUploading: false,
              uploadFailed: false,
              clearUploadError: true,
            );
            notifier.replaceMessage(
              chatId: chatId,
              message: localUpdated.copyWith(content: hydrated),
            );
          }
        }
      } catch (error) {
        debugPrint('Zenora video metadata hydration deferred: $error');
      }
      await _persistCurrentZenoraChats();
      await _clearAutomaticMediaRetry(chatId, localMessageId);
      await _clearAutomaticMediaRetry(chatId, localMessageId);
      return true;
    } catch (error, stackTrace) {
      if (cancelToken.isCancelled) {
        await removeCancelledMessage();
      } else {
        notifier.updateVideoUploadState(
          chatId: chatId,
          localMessageId: localMessageId,
          progress: 0,
          isUploading: false,
          uploadFailed: true,
          uploadError: error is ZenoraApiException
              ? error.message
              : 'Video upload failed. Check your connection and tap to retry.',
        );
        debugPrint('Zenora video send failed: $error');
        debugPrint(stackTrace.toString());
        await _handleAutomaticMediaFailure(
          chatId: chatId, localMessageId: localMessageId,
          attemptNumber: attemptNumber,
          error: error is ZenoraApiException ? error.message : 'Video upload failed.',
          statusCode: error is ZenoraApiException ? error.statusCode : null,
        );
        await _persistCurrentZenoraChats();
      }
      return false;
    } finally {
      _videoUploadCancelTokens.remove(operationKey);
      _videoUploadLastProgress.remove(operationKey);
      _videoSendInProgress.remove(operationKey);
    }
  }

  void cancelVideoMessageUpload({
    required String chatId,
    required String localMessageId,
  }) {
    final token = _videoUploadCancelTokens['$chatId:$localMessageId'];
    if (token != null && !token.isCancelled) {
      token.cancel('Video upload cancelled by user.');
    }
  }

  void retryVideoMessageUpload({
    required String chatId,
    required String localMessageId,
  }) {
    final chat = _ref.read(chatsViewModelProvider.notifier).getChatById(chatId);
    if (chat == null) return;
    final pending = chat.messages.where((message) =>
        message.localId == localMessageId &&
        message.id == null &&
        message.content is VideoContent &&
        !(message.content as VideoContent).isVideoNote);
    if (pending.isEmpty) return;
    final video = pending.first.content as VideoContent;
    final path = (video.filePath ?? '').trim();
    if (path.isEmpty) return;
    _ref.read(chatsViewModelProvider.notifier).updateVideoUploadState(
      chatId: chatId,
      localMessageId: localMessageId,
      progress: 0,
      isUploading: false,
      uploadFailed: false,
      clearUploadError: true,
    );
    unawaited(_sendPendingZenoraVideoMessage(
      chatId: chatId,
      localMessageId: localMessageId,
    ));
  }

  /// Adds an optimistic document bubble, then uploads it through Zenora's
  /// cancellable chunk transport. A failed transfer remains available for retry.
  Future<bool> sendDocumentMessage({
    required String chatId,
    required String filePath,
    String? fileName,
    String caption = '',
    String? replyToMessageId,
  }) async {
    final normalizedChatId = chatId.trim();
    final normalizedPath = filePath.trim();
    if (normalizedChatId.isEmpty || normalizedPath.isEmpty) return false;

    final file = File(normalizedPath);
    if (!await file.exists()) return false;
    final fileSize = await file.length();
    if (fileSize <= 0) return false;

    final resolvedName = (fileName ?? '').trim().isNotEmpty
        ? fileName!.trim()
        : file.uri.pathSegments.last;
    final mime = (lookupMimeType(normalizedPath) ?? 'application/octet-stream').toLowerCase();
    final content = DocumentContent(
      fileName: resolvedName,
      filePath: normalizedPath,
      mime: mime,
      sizeBytes: fileSize,
      isUploading: true,
    );
    final notifier = _ref.read(chatsViewModelProvider.notifier);
    final chat = notifier.getChatById(normalizedChatId);
    if (chat == null) return false;

    if (USE_MOCK_DATA) {
      await sendMsg(
        content: content,
        msgType: MessageType.normal,
        contentType: MessageContentType.file,
        chatType: chat.type,
        chatModel: chat,
        parentMessgeId: replyToMessageId,
        encryptionKey: chat.encryptionKey,
        initializationVector: chat.initializationVector,
      );
      return true;
    }

    final identifier = notifier.addSentMessage(
      content: content,
      chatId: normalizedChatId,
      msgType: MessageType.normal,
      msgContentType: MessageContentType.file,
      parentMessageId: replyToMessageId,
      isForward: false,
    );
    // Start the pending transfer immediately so its cancel token is registered
    // before the first asynchronous persistence or network operation.
    return _sendPendingZenoraDocumentMessage(
      chatId: normalizedChatId,
      localMessageId: identifier.msgLocalId,
      caption: caption,
    );
  }

  Future<bool> _acquireDocumentUploadSlot(CancelToken cancelToken) async {
    if (cancelToken.isCancelled) return false;
    if (_activeDocumentUploads < _maxConcurrentDocumentUploads) {
      _activeDocumentUploads++;
      return true;
    }

    final waiter = Completer<void>();
    _documentUploadWaiters.addLast(waiter);
    final granted = await Future.any<bool>([
      waiter.future.then((_) => true),
      cancelToken.whenCancel.then((_) => false),
    ]);
    if (!granted) {
      final wasQueued = _documentUploadWaiters.remove(waiter);
      // A release may already have handed this slot to the waiter while the
      // cancellation signal was being delivered. Return that slot onward.
      if (!wasQueued) _releaseDocumentUploadSlot();
      return false;
    }
    if (cancelToken.isCancelled) {
      _releaseDocumentUploadSlot();
      return false;
    }
    return true;
  }

  void _releaseDocumentUploadSlot() {
    while (_documentUploadWaiters.isNotEmpty) {
      final next = _documentUploadWaiters.removeFirst();
      if (!next.isCompleted) {
        next.complete();
        return;
      }
    }
    if (_activeDocumentUploads > 0) _activeDocumentUploads--;
  }

  Future<bool> _sendPendingZenoraDocumentMessage({
    required String chatId,
    required String localMessageId,
    String caption = '',
  }) async {
    final normalizedChatId = chatId.trim();
    final notifier = _ref.read(chatsViewModelProvider.notifier);
    final chat = notifier.getChatById(normalizedChatId);
    if (chat == null) return false;

    MessageModel? pending;
    for (final message in chat.messages) {
      if (message.localId == localMessageId &&
          message.id == null &&
          message.content is DocumentContent) {
        pending = message;
        break;
      }
    }
    if (pending == null) return false;
    final document = pending.content as DocumentContent;
    final sourcePath = (document.filePath ?? '').trim();
    if (sourcePath.isEmpty || !File(sourcePath).existsSync()) {
      notifier.updateDocumentUploadState(
        chatId: normalizedChatId,
        localMessageId: localMessageId,
        progress: 0,
        isUploading: false,
        uploadFailed: true,
        uploadError: 'The original file is no longer available.',
      );
      await _persistCurrentZenoraChats();
      return false;
    }

    final operationKey = '$normalizedChatId:$localMessageId';
    if (!_documentSendInProgress.add(operationKey)) return false;
    final attemptNumber = await _beginAutomaticMediaAttempt(
      chatId: normalizedChatId, localMessageId: localMessageId,
    );
    if (attemptNumber == 0) {
      _documentSendInProgress.remove(operationKey);
      return false;
    }
    final cancelToken = CancelToken();
    _documentUploadCancelTokens[operationKey] = cancelToken;
    _documentUploadLastProgress.remove(operationKey);

    var acquiredSlot = false;
    try {
      acquiredSlot = await _acquireDocumentUploadSlot(cancelToken);
      if (!acquiredSlot || cancelToken.isCancelled) {
        notifier.removeLocalMessage(normalizedChatId, localMessageId);
        await _persistCurrentZenoraChats();
        return true;
      }

      notifier.updateDocumentUploadState(
        chatId: normalizedChatId,
        localMessageId: localMessageId,
        progress: 0,
        isUploading: true,
        uploadFailed: false,
        clearUploadError: true,
      );
      await _persistCurrentZenoraChats();

      final result = await _remoteRepository.sendDocumentMessage(
        chatId: normalizedChatId,
        filePath: sourcePath,
        clientMessageId: localMessageId,
        fileName: document.fileName,
        caption: caption,
        replyToMessageId: pending.parentMessage,
        cancelToken: cancelToken,
        onUploadProgress: (sentBytes, totalBytes) {
          if (cancelToken.isCancelled || totalBytes <= 0) return;
          final percent = (sentBytes * 100 ~/ totalBytes).clamp(0, 99).toInt();
          if (_documentUploadLastProgress[operationKey] == percent) return;
          _documentUploadLastProgress[operationKey] = percent;
          notifier.updateDocumentUploadState(
            chatId: normalizedChatId,
            localMessageId: localMessageId,
            progress: percent / 100,
            isUploading: true,
            uploadFailed: false,
          );
        },
      );

      if (cancelToken.isCancelled) {
        notifier.removeLocalMessage(normalizedChatId, localMessageId);
        await _persistCurrentZenoraChats();
        return true;
      }

      final response = result.message;
      final serverMessageId =
          (response?['message_id'] ?? response?['id'] ?? '').toString();
      if (result.appError != null ||
          response == null ||
          serverMessageId.isEmpty ||
          serverMessageId == '0') {
        notifier.updateDocumentUploadState(
          chatId: normalizedChatId,
          localMessageId: localMessageId,
          progress: 0,
          isUploading: false,
          uploadFailed: true,
          uploadError: result.appError?.error ?? 'File upload failed. Tap to retry.',
        );
        await _handleAutomaticMediaFailure(
          chatId: normalizedChatId, localMessageId: localMessageId,
          attemptNumber: attemptNumber,
          error: result.appError?.error ?? 'File upload failed.',
          statusCode: result.appError?.code,
        );
        return false;
      }

      final client = ZenoraApiClient.instance;
      final fileUrl = (response['file_url'] ??
              response['fileUrl'] ??
              response['media_url'] ??
              '')
          .toString()
          .trim();
      final storedName = (response['stored_name'] ??
              response['storedName'] ??
              '')
          .toString()
          .trim();
      final serverDownloadUrl = (response['download_url'] ??
              response['downloadUrl'] ??
              '')
          .toString()
          .trim();
      final protectedUrl = client.mediaDownloadUrl(storedName);
      final fallbackUrl = protectedUrl.isNotEmpty
          ? protectedUrl
          : client.mediaDownloadUrlFromPublicUrl(fileUrl);
      final downloadUrl = serverDownloadUrl.isNotEmpty
          ? client.resolvePublicUrl(serverDownloadUrl)
          : fallbackUrl;
      final serverSize = int.tryParse(
            (response['size_bytes'] ?? response['sizeBytes'] ?? '').toString(),
          ) ??
          document.sizeBytes ??
          0;
      final serverMime = (response['mime'] ?? document.mime ?? 'application/octet-stream').toString();
      final finalName = (response['original_name'] ??
              response['file_name'] ??
              document.fileName ??
              'Document')
          .toString();
      final completedContent = document.copyWith(
        fileName: finalName,
        fileUrl: fileUrl.isEmpty ? document.mediaUrl : fileUrl,
        filePath: sourcePath,
        downloadUrl: downloadUrl.isEmpty ? null : downloadUrl,
        storedName: storedName.isEmpty ? null : storedName,
        mime: serverMime,
        sizeBytes: serverSize > 0 ? serverSize : document.sizeBytes,
        uploadProgress: 1,
        isUploading: false,
        uploadFailed: false,
        clearUploadError: true,
      );

      await updateMessageId(
        msgId: serverMessageId,
        msgLocalId: localMessageId,
        chatId: normalizedChatId,
        isAppropriate: true,
      );
      notifier.replaceMessage(
        chatId: normalizedChatId,
        message: pending.copyWith(
          id: serverMessageId,
          content: completedContent,
          isAppropriate: true,
        ),
      );
      await _persistCurrentZenoraChats();
      await _clearAutomaticMediaRetry(normalizedChatId, localMessageId);
      return true;
    } catch (error, stackTrace) {
      if (cancelToken.isCancelled) {
        notifier.removeLocalMessage(normalizedChatId, localMessageId);
      } else {
        notifier.updateDocumentUploadState(
          chatId: normalizedChatId,
          localMessageId: localMessageId,
          progress: 0,
          isUploading: false,
          uploadFailed: true,
          uploadError: error is ZenoraApiException
              ? error.message
              : 'File upload failed. Check your connection and tap to retry.',
        );
        debugPrint('Zenora document upload failed: $error');
        debugPrint(stackTrace.toString());
        await _handleAutomaticMediaFailure(
          chatId: normalizedChatId, localMessageId: localMessageId,
          attemptNumber: attemptNumber,
          error: error is ZenoraApiException ? error.message : 'File upload failed.',
          statusCode: error is ZenoraApiException ? error.statusCode : null,
        );
      }
      await _persistCurrentZenoraChats();
      return cancelToken.isCancelled;
    } finally {
      if (acquiredSlot) _releaseDocumentUploadSlot();
      _documentUploadCancelTokens.remove(operationKey);
      _documentUploadLastProgress.remove(operationKey);
      _documentSendInProgress.remove(operationKey);
    }
  }

  void cancelDocumentMessageUpload({
    required String chatId,
    required String localMessageId,
  }) {
    final token = _documentUploadCancelTokens['$chatId:$localMessageId'];
    if (token != null && !token.isCancelled) {
      token.cancel('Document upload cancelled by user.');
    }
  }

  void retryDocumentMessageUpload({
    required String chatId,
    required String localMessageId,
  }) {
    final chat = _ref.read(chatsViewModelProvider.notifier).getChatById(chatId);
    if (chat == null) return;
    final pending = chat.messages.where((message) =>
        message.localId == localMessageId &&
        message.id == null &&
        message.content is DocumentContent);
    if (pending.isEmpty) return;
    final document = pending.first.content as DocumentContent;
    final path = (document.filePath ?? '').trim();
    if (path.isEmpty) return;
    _ref.read(chatsViewModelProvider.notifier).updateDocumentUploadState(
      chatId: chatId,
      localMessageId: localMessageId,
      progress: 0,
      isUploading: false,
      uploadFailed: false,
      clearUploadError: true,
    );
    unawaited(_sendPendingZenoraDocumentMessage(
      chatId: chatId,
      localMessageId: localMessageId,
    ));
  }

  /// Adds an optimistic native photo bubble and sends it through Zenora's
  /// cookie + CSRF API. The local ID is reused as the retry operation ID.
  Future<bool> sendPhotoMessage({
    required String chatId,
    required String filePath,
    String? fileName,
    String caption = '',
    String? replyToMessageId,
    String? localMessageId,
  }) async {
    final normalizedChatId = chatId.trim();
    final normalizedPath = filePath.trim();
    if (normalizedChatId.isEmpty || normalizedPath.isEmpty) return false;
    final resolvedName = (fileName ?? '').trim().isNotEmpty
        ? fileName!.trim()
        : normalizedPath.split('/').last;
    final file = File(normalizedPath);
    if (!await file.exists() || await file.length() <= 0) return false;
    final mime = (lookupMimeType(normalizedPath) ?? '').toLowerCase();
    if (!mime.startsWith('image/') || mime == 'image/gif') return false;
    final content = ImageContent(
      fileName: resolvedName,
      filePath: normalizedPath,
      caption: caption,
      mime: mime,
      sizeBytes: await file.length(),
    );

    if (USE_MOCK_DATA) {
      final chat = _ref.read(chatsViewModelProvider.notifier).getChatById(normalizedChatId);
      if (chat == null) return false;
      await sendMsg(
        content: content,
        msgType: MessageType.normal,
        contentType: MessageContentType.image,
        chatType: chat.type,
        chatModel: chat,
        parentMessgeId: replyToMessageId,
        encryptionKey: chat.encryptionKey,
        initializationVector: chat.initializationVector,
      );
      return true;
    }

    final currentUserId = _ref.read(userProvider)?.id;
    final chat = _ref.read(chatsViewModelProvider.notifier).getChatById(normalizedChatId);
    if (currentUserId == null || chat == null) return false;

    late final String operationLocalId;
    if (localMessageId == null || localMessageId.trim().isEmpty) {
      final identifier = _ref.read(chatsViewModelProvider.notifier).addSentMessage(
        content: content,
        chatId: normalizedChatId,
        msgType: MessageType.normal,
        msgContentType: MessageContentType.image,
        parentMessageId: replyToMessageId,
        isForward: false,
      );
      operationLocalId = identifier.msgLocalId;
    } else {
      final pending = chat.messages.any((candidate) =>
          candidate.localId == localMessageId &&
          candidate.id == null &&
          candidate.messageContentType == MessageContentType.image &&
          candidate.content is ImageContent &&
          ((candidate.content as ImageContent).mediaItems?.length ?? 0) <= 1);
      if (!pending) return false;
      operationLocalId = localMessageId;
    }

    await _persistCurrentZenoraChats();
    return _sendPendingZenoraPhotoMessage(
      chatId: normalizedChatId,
      localMessageId: operationLocalId,
    );
  }

  Future<bool> _sendPendingZenoraPhotoMessage({
    required String chatId,
    required String localMessageId,
  }) async {
    if (USE_MOCK_DATA) return false;
    final operationKey = '$chatId:$localMessageId';
    if (!_photoSendInProgress.add(operationKey)) return false;
    final attemptNumber = await _beginAutomaticMediaAttempt(
      chatId: chatId, localMessageId: localMessageId,
    );
    if (attemptNumber == 0) {
      _photoSendInProgress.remove(operationKey);
      return false;
    }
    final cancelToken = CancelToken();
    _photoUploadCancelTokens[operationKey] = cancelToken;
    _photoUploadLastProgress.remove(operationKey);
    final notifier = _ref.read(chatsViewModelProvider.notifier);
    String? sourcePath;

    Future<void> removeCancelledMessage() async {
      notifier.deleteMessage(localMessageId, chatId);
      final path = sourcePath;
      if (path != null && path.isNotEmpty) {
        final file = File(path);
        if (await file.exists()) {
          try { await file.delete(); } catch (_) {}
        }
      }
      await _persistCurrentZenoraChats();
    }

    try {
      final chat = notifier.getChatById(chatId);
      if (chat == null) return false;
      MessageModel? pending;
      for (final candidate in chat.messages) {
        if (candidate.localId == localMessageId) {
          pending = candidate;
          break;
        }
      }
      if (pending == null ||
          pending.id != null ||
          pending.senderId != _ref.read(userProvider)?.id ||
          pending.messageContentType != MessageContentType.image ||
          pending.content is! ImageContent) {
        return false;
      }
      final photo = pending.content as ImageContent;
      if (photo.uploadFailed || photo.isUploading ||
          (photo.mediaItems?.length ?? 0) > 1) return false;
      sourcePath = (photo.filePath ?? '').trim();
      if (sourcePath!.isEmpty || !await File(sourcePath!).exists()) return false;

      notifier.updateImageUploadState(
        chatId: chatId,
        localMessageId: localMessageId,
        progress: 0,
        isUploading: true,
        uploadFailed: false,
        clearUploadError: true,
      );
      await _persistCurrentZenoraChats();

      final result = await _remoteRepository.sendPhotoMessage(
        chatId: chatId,
        filePath: sourcePath!,
        clientMessageId: pending.localId,
        caption: photo.caption ?? '',
        replyToMessageId: pending.parentMessage,
        cancelToken: cancelToken,
        onUploadProgress: (sentBytes, totalBytes) {
          if (cancelToken.isCancelled || totalBytes <= 0) return;
          final percent = (sentBytes * 100 ~/ totalBytes).clamp(0, 99).toInt();
          if (_photoUploadLastProgress[operationKey] == percent) return;
          _photoUploadLastProgress[operationKey] = percent;
          notifier.updateImageUploadState(
            chatId: chatId,
            localMessageId: localMessageId,
            progress: percent / 100,
            isUploading: true,
            uploadFailed: false,
          );
        },
      );

      if (cancelToken.isCancelled) {
        await removeCancelledMessage();
        return false;
      }

      final response = result.message;
      final serverMessageId =
          (response?['message_id'] ?? response?['id'] ?? '').toString();
      if (result.appError != null ||
          response == null ||
          serverMessageId.isEmpty ||
          serverMessageId == '0') {
        notifier.updateImageUploadState(
          chatId: chatId,
          localMessageId: localMessageId,
          progress: 0,
          isUploading: false,
          uploadFailed: true,
          uploadError: result.appError?.error ??
              'Photo upload failed. Check your connection and tap to retry.',
        );
        await _handleAutomaticMediaFailure(
          chatId: chatId, localMessageId: localMessageId,
          attemptNumber: attemptNumber,
          error: result.appError?.error ?? 'Photo upload failed.',
          statusCode: result.appError?.code,
        );
        return false;
      }

      notifier.updateImageUploadState(
        chatId: chatId,
        localMessageId: localMessageId,
        progress: 1,
        isUploading: false,
        uploadFailed: false,
        clearUploadError: true,
      );
      await updateMessageId(
        msgId: serverMessageId,
        msgLocalId: localMessageId,
        chatId: chatId,
        isAppropriate: true,
      );

      try {
        final parsedId = int.tryParse(serverMessageId);
        if (parsedId != null && parsedId > 0) {
          final canonicalPage = await _remoteRepository.loadOldMsgs(
            sessionId: _ref.read(tokenProvider) ?? '',
            chatId: chatId,
            count: 8,
            pageMsgId: '',
            afterMessageId: parsedId > 1 ? parsedId - 1 : 0,
            encryptionKey: chat.encryptionKey ?? '',
            initializationVector: chat.initializationVector ?? '',
            chatType: chat.type,
            isFiltered: chat.isFiltered,
          );
          final canonical = canonicalPage.messages.where(
            (message) => message.id == serverMessageId,
          );
          if (canonical.isNotEmpty && canonical.first.content is ImageContent) {
            final canonicalContent = canonical.first.content as ImageContent;
            final canonicalItems = (canonicalContent.mediaItems ?? <Map<String, dynamic>>[])
                .map((item) => Map<String, dynamic>.from(item))
                .toList();
            if (canonicalItems.length == 1) {
              canonicalItems[0]['filePath'] = sourcePath;
            }
            final hydratedContent = canonicalContent.copyWith(
              filePath: sourcePath,
              mediaItems: canonicalItems,
              uploadProgress: 1,
              isUploading: false,
              uploadFailed: false,
              clearUploadError: true,
            );
            final refreshedMessage = pending.copyWith(
              id: serverMessageId,
              content: hydratedContent,
              isAppropriate: true,
            );
            notifier.replaceMessage(chatId: chatId, message: refreshedMessage);
            await _persistCurrentZenoraChats();
          }
        }
      } catch (hydrateError) {
        debugPrint('Zenora photo metadata hydration deferred: $hydrateError');
      }
      return true;
    } catch (error, stackTrace) {
      if (cancelToken.isCancelled) {
        await removeCancelledMessage();
      } else {
        notifier.updateImageUploadState(
          chatId: chatId,
          localMessageId: localMessageId,
          progress: 0,
          isUploading: false,
          uploadFailed: true,
          uploadError: error is ZenoraApiException
              ? error.message
              : 'Photo upload failed. Check your connection and tap to retry.',
        );
        debugPrint('Zenora photo send failed: $error');
        debugPrint(stackTrace.toString());
        await _handleAutomaticMediaFailure(
          chatId: chatId, localMessageId: localMessageId,
          attemptNumber: attemptNumber,
          error: error is ZenoraApiException ? error.message : 'Photo upload failed.',
          statusCode: error is ZenoraApiException ? error.statusCode : null,
        );
        await _persistCurrentZenoraChats();
      }
      return false;
    } finally {
      _photoUploadCancelTokens.remove(operationKey);
      _photoUploadLastProgress.remove(operationKey);
      _photoSendInProgress.remove(operationKey);
    }
  }

  void cancelPhotoMessageUpload({
    required String chatId,
    required String localMessageId,
  }) {
    final key = '$chatId:$localMessageId';
    final token = _photoUploadCancelTokens[key] ?? _albumUploadCancelTokens[key];
    if (token != null && !token.isCancelled) {
      token.cancel('Photo upload cancelled by user.');
    }
  }

  void retryPhotoMessageUpload({
    required String chatId,
    required String localMessageId,
  }) {
    final chat = _ref.read(chatsViewModelProvider.notifier).getChatById(chatId);
    if (chat == null) return;
    final matches = chat.messages.where((message) =>
        message.localId == localMessageId &&
        message.id == null &&
        message.messageContentType == MessageContentType.image &&
        message.content is ImageContent);
    if (matches.isEmpty) return;
    final image = matches.first.content as ImageContent;
    if ((image.mediaItems?.length ?? 0) > 1) {
      final paths = (image.mediaItems ?? <Map<String, dynamic>>[])
          .map((item) => (item['filePath'] ?? item['file_path'] ?? '').toString())
          .where((path) => path.trim().isNotEmpty)
          .toList(growable: false);
      final durations = (image.mediaItems ?? <Map<String, dynamic>>[])
          .map((item) => int.tryParse((item['duration'] ?? '0').toString()) ?? 0)
          .toList(growable: false);
      if (paths.length != image.mediaItems!.length) return;
      _ref.read(chatsViewModelProvider.notifier).updateImageUploadState(
        chatId: chatId,
        localMessageId: localMessageId,
        progress: 0,
        isUploading: false,
        uploadFailed: false,
        clearUploadError: true,
      );
      unawaited(sendPhotoAlbum(
        chatId: chatId,
        filePaths: paths,
        caption: image.caption ?? '',
        replyToMessageId: matches.first.parentMessage,
        durationsSeconds: durations,
        localMessageId: localMessageId,
      ));
      return;
    }
    final path = (image.filePath ?? '').trim();
    if (path.isEmpty) return;
    _ref.read(chatsViewModelProvider.notifier).updateImageUploadState(
      chatId: chatId,
      localMessageId: localMessageId,
      progress: 0,
      isUploading: false,
      uploadFailed: false,
      clearUploadError: true,
    );
    unawaited(_sendPendingZenoraPhotoMessage(
      chatId: chatId,
      localMessageId: localMessageId,
    ));
  }

  /// Sends a selected group of photos and videos as one ordered web-compatible album.
  /// The current PHP batch endpoint has no client-supplied idempotency key, so an
  /// ambiguous post-finalize acknowledgement is intentionally not auto-replayed.
  Future<bool> sendPhotoAlbum({
    required String chatId,
    required List<String> filePaths,
    String caption = '',
    String? replyToMessageId,
    List<int> durationsSeconds = const <int>[],
    String? localMessageId,
  }) async {
    final normalizedChatId = chatId.trim();
    if (normalizedChatId.isEmpty || filePaths.length < 2 || filePaths.length > 10) {
      return false;
    }
    if (USE_MOCK_DATA) return false;
    final notifier = _ref.read(chatsViewModelProvider.notifier);
    final chat = notifier.getChatById(normalizedChatId);
    final currentUserId = _ref.read(userProvider)?.id;
    if (chat == null || currentUserId == null) return false;

    final localItems = <Map<String, dynamic>>[];
    final fileSizes = <int>[];
    for (var index = 0; index < filePaths.length; index++) {
      final path = filePaths[index];
      final file = File(path);
      if (!await file.exists()) return false;
      final mime = (lookupMimeType(path) ?? 'application/octet-stream').toLowerCase();
      if (!(mime.startsWith('image/') || mime.startsWith('video/')) || mime == 'image/gif') {
        return false;
      }
      final size = await file.length();
      if (size <= 0) return false;
      fileSizes.add(size);
      localItems.add(<String, dynamic>{
        'uploadId': 0,
        'fileName': path.split('/').last,
        'mime': mime,
        'mediaKind': mime.startsWith('video/') ? 'video' : 'photo',
        'duration': index < durationsSeconds.length ? durationsSeconds[index] : 0,
        'sizeBytes': size,
        'width': 0,
        'height': 0,
        'fileUrl': '',
        'thumbnailUrl': '',
        'downloadUrl': '',
        'filePath': path,
      });
    }

    late final String operationLocalId;
    late final ImageContent content;
    if (localMessageId == null || localMessageId.trim().isEmpty) {
      content = ImageContent(
        fileName: '${filePaths.length} media',
        caption: caption,
        mediaItems: localItems,
      );
      final identifier = notifier.addSentMessage(
        content: content,
        chatId: normalizedChatId,
        msgType: MessageType.normal,
        msgContentType: MessageContentType.image,
        parentMessageId: replyToMessageId,
        isForward: false,
      );
      operationLocalId = identifier.msgLocalId;
    } else {
      final pending = chat.messages.where((message) =>
          message.localId == localMessageId &&
          message.id == null &&
          message.messageContentType == MessageContentType.image &&
          message.content is ImageContent &&
          ((message.content as ImageContent).mediaItems?.length ?? 0) > 1);
      if (pending.isEmpty) return false;
      operationLocalId = localMessageId;
      content = pending.first.content as ImageContent;
    }

    final albumOperationKey = '$normalizedChatId:$operationLocalId';
    if (!_albumSendInProgress.add(albumOperationKey)) return false;
    final attemptNumber = await _beginAutomaticMediaAttempt(
      chatId: normalizedChatId, localMessageId: operationLocalId,
    );
    if (attemptNumber == 0) {
      _albumSendInProgress.remove(albumOperationKey);
      return false;
    }
    final cancelToken = CancelToken();
    _albumUploadCancelTokens[albumOperationKey] = cancelToken;
    _albumUploadLastProgress.remove(albumOperationKey);
    await _persistCurrentZenoraChats();

    Future<void> removeCancelledAlbum() async {
      notifier.removeLocalMessage(normalizedChatId, operationLocalId);
      for (final path in filePaths) {
        final file = File(path);
        if (await file.exists()) {
          try { await file.delete(); } catch (_) {}
        }
      }
      await _persistCurrentZenoraChats();
    }

    try {
      notifier.updateImageUploadState(
        chatId: normalizedChatId,
        localMessageId: operationLocalId,
        progress: 0,
        isUploading: true,
        uploadFailed: false,
        clearUploadError: true,
        uploadingMediaIndex: 0,
      );

      final totalBytes = fileSizes.fold<int>(0, (sum, size) => sum + size);
      final result = await _remoteRepository.sendPhotoAlbum(
        chatId: normalizedChatId,
        filePaths: filePaths,
        clientMessageId: operationLocalId,
        caption: caption,
        replyToMessageId: replyToMessageId,
        durationsSeconds: durationsSeconds,
        cancelToken: cancelToken,
        onUploadProgress: (sentBytes, reportedTotal) {
          if (cancelToken.isCancelled || totalBytes <= 0) return;
          var running = 0;
          var activeIndex = fileSizes.length - 1;
          for (var index = 0; index < fileSizes.length; index++) {
            if (sentBytes < running + fileSizes[index]) {
              activeIndex = index;
              break;
            }
            running += fileSizes[index];
          }
          final percent = (sentBytes * 100 ~/ totalBytes).clamp(0, 99).toInt();
          final progressKey = percent * fileSizes.length + activeIndex;
          if (_albumUploadLastProgress[albumOperationKey] == progressKey) return;
          _albumUploadLastProgress[albumOperationKey] = progressKey;
          notifier.updateImageUploadState(
            chatId: normalizedChatId,
            localMessageId: operationLocalId,
            progress: percent / 100,
            isUploading: true,
            uploadFailed: false,
            uploadingMediaIndex: activeIndex,
          );
        },
      );

      if (cancelToken.isCancelled) {
        await removeCancelledAlbum();
        return false;
      }

      final response = result.message;
      final serverMessageId = (response?['id'] ?? response?['message_id'] ?? '').toString();
      if (result.appError != null ||
          response == null ||
          serverMessageId.isEmpty ||
          serverMessageId == '0') {
        notifier.updateImageUploadState(
          chatId: normalizedChatId,
          localMessageId: operationLocalId,
          progress: 0,
          isUploading: false,
          uploadFailed: true,
          uploadError: result.appError?.error ??
              'Album upload failed. Check your connection and tap to retry.',
        );
        await _handleAutomaticMediaFailure(
          chatId: normalizedChatId, localMessageId: operationLocalId,
          attemptNumber: attemptNumber,
          error: result.appError?.error ?? 'Album upload failed.',
          statusCode: result.appError?.code,
        );
        return false;
      }

      final serverItemsRaw = response['media_items'];
      final serverItems = serverItemsRaw is List ? serverItemsRaw : const <dynamic>[];
      final hydratedItems = <Map<String, dynamic>>[];
      for (var index = 0; index < localItems.length; index++) {
        final serverItem = index < serverItems.length && serverItems[index] is Map
            ? Map<String, dynamic>.from(serverItems[index] as Map)
            : <String, dynamic>{};
        final serverMime = (serverItem['mime'] ?? localItems[index]['mime']).toString();
        final itemKind = (serverItem['media_kind'] ??
            (serverMime.startsWith('video/') ? 'video' : 'photo')).toString();
        hydratedItems.add(<String, dynamic>{
          'uploadId': int.tryParse((serverItem['upload_id'] ?? '').toString()) ?? 0,
          'fileName': (serverItem['original_name'] ?? localItems[index]['fileName']).toString(),
          'mime': serverMime,
          'mediaKind': itemKind,
          'duration': int.tryParse((serverItem['media_duration'] ?? localItems[index]['duration'] ?? 0).toString()) ?? 0,
          'storedName': (serverItem['stored_name'] ?? '').toString(),
          'sizeBytes': int.tryParse((serverItem['size_bytes'] ?? localItems[index]['sizeBytes']).toString()) ?? 0,
          'width': int.tryParse((serverItem['image_width'] ?? serverItem['media_width'] ?? '0').toString()) ?? 0,
          'height': int.tryParse((serverItem['image_height'] ?? serverItem['media_height'] ?? '0').toString()) ?? 0,
          'fileUrl': (serverItem['file_url'] ?? '').toString(),
          'thumbnailUrl': (serverItem['thumbnail_url'] ?? serverItem['message_thumbnail_url'] ?? '').toString(),
          'downloadUrl': ZenoraApiClient.instance.mediaDownloadUrl(serverItem['stored_name']),
          'filePath': localItems[index]['filePath'],
        });
      }

      final latestChat = notifier.getChatById(normalizedChatId);
      final latestMessage = latestChat?.messages.firstWhere(
        (candidate) => candidate.localId == operationLocalId,
        orElse: () => MessageModel(
          senderId: currentUserId,
          messageType: MessageType.normal,
          messageContentType: MessageContentType.image,
          content: content,
          timestamp: DateTime.now(),
          userStates: {},
          localId: operationLocalId,
          parentMessage: replyToMessageId,
        ),
      );
      if (latestMessage != null) {
        final updated = latestMessage.copyWith(
          id: serverMessageId,
          content: content.copyWith(
            mediaItems: hydratedItems,
            uploadProgress: 1,
            isUploading: false,
            uploadFailed: false,
            clearUploadError: true,
          ),
          isAppropriate: true,
        );
        notifier.replaceMessage(chatId: normalizedChatId, message: updated);
      }
      await _persistCurrentZenoraChats();
      await _clearAutomaticMediaRetry(normalizedChatId, operationLocalId);
      return true;
    } catch (error, stackTrace) {
      if (cancelToken.isCancelled) {
        await removeCancelledAlbum();
      } else {
        notifier.updateImageUploadState(
          chatId: normalizedChatId,
          localMessageId: operationLocalId,
          progress: 0,
          isUploading: false,
          uploadFailed: true,
          uploadError: error is ZenoraApiException
              ? error.message
              : 'Album upload failed. Check your connection and tap to retry.',
        );
        debugPrint('Zenora album send failed: $error');
        debugPrint(stackTrace.toString());
        await _handleAutomaticMediaFailure(
          chatId: normalizedChatId, localMessageId: operationLocalId,
          attemptNumber: attemptNumber,
          error: error is ZenoraApiException ? error.message : 'Album upload failed.',
          statusCode: error is ZenoraApiException ? error.statusCode : null,
        );
        await _persistCurrentZenoraChats();
      }
      return false;
    } finally {
      _albumUploadCancelTokens.remove(albumOperationKey);
      _albumUploadLastProgress.remove(albumOperationKey);
      _albumSendInProgress.remove(albumOperationKey);
    }
  }

  /// Persists an album attachment's downloaded local path independently of
  /// the other files in the same logical message.

  /// Persists an album attachment's downloaded local path independently of
  /// the other files in the same logical message.
  void updateMessageMediaItemFilePath(
    String chatId,
    String messageId,
    int uploadId,
    String filePath,
  ) {
    final chat = _ref.read(chatsViewModelProvider.notifier).getChatById(chatId);
    if (chat == null) return;
    final index = chat.messages.indexWhere(
      (message) => message.id == messageId || message.localId == messageId,
    );
    if (index < 0) return;
    final existingContent = chat.messages[index].content;
    if (existingContent is VideoContent) {
      if (existingContent.uploadId != null && existingContent.uploadId != uploadId) return;
      final updated = chat.messages[index].copyWith(
        content: existingContent.copyWith(filePath: filePath),
      );
      _ref.read(chatsViewModelProvider.notifier).replaceMessage(
        chatId: chatId,
        message: updated,
      );
      unawaited(_persistCurrentZenoraChats());
      return;
    }
    if (existingContent is! ImageContent) return;
    final current = existingContent;
    final items = (current.mediaItems ?? <Map<String, dynamic>>[])
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    var itemIndex = items.indexWhere((item) =>
        int.tryParse((item['uploadId'] ?? item['upload_id'] ?? '0').toString()) == uploadId);
    if (itemIndex < 0 && items.length == 1) itemIndex = 0;
    if (itemIndex < 0 || itemIndex >= items.length) return;
    items[itemIndex]['filePath'] = filePath;
    final updated = chat.messages[index].copyWith(
      content: current.copyWith(mediaItems: items),
    );
    _ref.read(chatsViewModelProvider.notifier).replaceMessage(
      chatId: chatId,
      message: updated,
    );
    unawaited(_persistCurrentZenoraChats());
  }

  Future<String?> uploadMedia(String filePath, String contentType) async {
    if (USE_MOCK_DATA) {
      switch (contentType) {
        case 'image':
          return 'assets/images/moamen.jpeg';
        case 'video':
          return 'assets/video/demo.mp4';
        case 'audio':
          return 'assets/audio/test8.mp3';
        case 'file':
          return 'assets/docs/Async Js Requirment.pdf';
        default:
          return null;
      }
    }
    final response = await _remoteRepository.uploadMedia(
        _ref.read(tokenProvider)!, filePath);
    if (response.appError != null) {
      debugPrint('Error: Could not create the media');
    } else {
      return response.url;
    }
    return null;
  }

  void editMessageFilePath(
      String chatID, String msgLocalID, String newFilePath) {
    _ref
        .read(chatsViewModelProvider.notifier)
        .updateMessageFilePath(chatID, msgLocalID, newFilePath);
    _localRepository.setChats(
        _ref.read(chatsViewModelProvider), _ref.read(userProvider)!.id!);
  }

  /// Apply a server-authoritative multi-chat action, then wait for a fresh
  /// rooms.php snapshot before returning to the UI.
  Future<Map<String, dynamic>> performBulkChatAction({
    required String action,
    required List<String> roomIds,
    Map<String, String> deleteScopes = const <String, String>{},
  }) async {
    if (USE_MOCK_DATA) {
      throw const ZenoraApiException(
        'Bulk chat actions require the authenticated Zenora session.',
        400,
      );
    }
    final ids = roomIds.map((id) => int.tryParse(id.trim()) ?? 0).toList();
    if (ids.isEmpty || ids.any((id) => id <= 0) || ids.length > 500) {
      throw const ZenoraApiException('INVALID_BULK_LIMIT', 422);
    }

    final response = await ZenoraApiClient.instance.bulkChatAction(
      action: action,
      roomIds: ids,
      operationId: const Uuid().v4(),
      deleteScopes: deleteScopes,
    );
    final processedCount =
        int.tryParse((response['processed_count'] ?? '').toString()) ?? -1;
    if (response['action'] != action || processedCount != ids.length) {
      throw const ZenoraApiException('BULK_ACTION_NOT_CONFIRMED', 502);
    }
    if (action == 'mute' || action == 'unmute') {
      final expectedMuted = action == 'mute' ? 1 : 0;
      final confirmedMuted =
          int.tryParse((response['is_muted'] ?? '').toString()) ?? -1;
      if (confirmedMuted != expectedMuted) {
        throw const ZenoraApiException('MUTE_STATE_NOT_CONFIRMED', 502);
      }
    }

    await getUserChats(forceRefresh: true);
    return response;
  }

  /// Persists an exact pinned-chat order using the current Zenora Web API
  /// contract, then verifies the order from a fresh authoritative rooms snapshot.
  Future<void> reorderPinnedChats(List<String> orderedRoomIds) async {
    if (USE_MOCK_DATA) {
      throw const ZenoraApiException(
        'Pinned chat ordering requires the authenticated Zenora session.',
        400,
      );
    }
    final ids = orderedRoomIds
        .map((id) => int.tryParse(id.trim()) ?? 0)
        .toList(growable: false);
    if (ids.isEmpty ||
        ids.length > 3 ||
        ids.any((id) => id <= 0) ||
        ids.toSet().length != ids.length) {
      throw const ZenoraApiException('INVALID_PINNED_CHAT_ORDER', 422);
    }

    final currentChats = _ref.read(chatsViewModelProvider);
    final currentPinnedIds = currentChats
        .where((chat) => chat.isPinned && !chat.isArchived)
        .map((chat) => int.tryParse(chat.id ?? '') ?? 0)
        .where((id) => id > 0)
        .toSet();
    if (ids.toSet().length != currentPinnedIds.length ||
        !ids.toSet().containsAll(currentPinnedIds)) {
      throw const ZenoraApiException('PINNED_CHAT_SET_CHANGED', 409);
    }

    final response = await ZenoraApiClient.instance.bulkChatAction(
      action: 'move_pin_top',
      roomIds: PinnedChatOrder.apiOrderForMoveToTop(ids),
      operationId: const Uuid().v4(),
    );
    final processedCount =
        int.tryParse((response['processed_count'] ?? '').toString()) ?? -1;
    final reorderedCount =
        int.tryParse((response['reordered_count'] ?? '').toString()) ?? -1;
    if (response['action'] != 'move_pin_top' ||
        processedCount != ids.length ||
        reorderedCount != ids.length) {
      throw const ZenoraApiException('PIN_ORDER_NOT_CONFIRMED', 502);
    }

    // getUserChats intentionally keeps the previous cache on request errors.
    // Therefore, compare the actual provider snapshot instead of treating a
    // completed Future<void> as proof that the server order was refreshed.
    await getUserChats(forceRefresh: true);
    final refreshedPinnedChats = _ref
        .read(chatsViewModelProvider)
        .where((chat) => chat.isPinned && !chat.isArchived)
        .toList()
      ..sort((a, b) {
        if (a.pinOrder == 0 && b.pinOrder != 0) return 1;
        if (b.pinOrder == 0 && a.pinOrder != 0) return -1;
        return a.pinOrder.compareTo(b.pinOrder);
      });
    final refreshedIds = refreshedPinnedChats
        .map((chat) => int.tryParse(chat.id ?? '') ?? 0)
        .toList(growable: false);
    if (!listEquals(refreshedIds, ids)) {
      throw const ZenoraApiException('PIN_ORDER_REFRESH_NOT_CONFIRMED', 502);
    }
  }

  Future<void> muteChat(ChatModel chatModel, DateTime? muteUntil) async {
    debugPrint('!!! muteChat called');
    final String chatID = chatModel.id!;
    final String userId = _ref.read(userProvider)!.id!;
    final muteUntilSeconds =
        muteUntil == null ? -1 : muteUntil.difference(DateTime.now()).inSeconds;

    if (USE_MOCK_DATA) {
      final chats = _localRepository.getChats(userId);
      chatModel = chatModel.copyWith(isMuted: true, muteUntil: muteUntil);
      final updatedChats =
          chats.map((e) => e.id == chatID ? chatModel : e).toList();
      _localRepository.setChats(updatedChats, userId);
      _ref.read(chatsViewModelProvider.notifier).setChats(updatedChats);
      debugPrint('!!! chat muted until: ${chatModel.muteUntil}');
      return;
    }

    final response = await _remoteRepository.muteChat(
        _ref.read(tokenProvider)!, chatID, muteUntilSeconds);

    if (response.appError != null) {
      debugPrint('Error: Could not mute the chat');
    } else {
      final chats = _localRepository.getChats(userId);
      chatModel = chatModel.copyWith(isMuted: true, muteUntil: muteUntil);
      final updatedChats =
          chats.map((e) => e.id == chatID ? chatModel : e).toList();
      _localRepository.setChats(updatedChats, userId);
      _ref.read(chatsViewModelProvider.notifier).setChats(updatedChats);
      debugPrint('!!! chat muted until: ${chatModel.muteUntil}');
    }
  }

  Future<void> unmuteChat(ChatModel chatModel) async {
    final String chatID = chatModel.id!;
    final String userId = _ref.read(userProvider)!.id!;
    debugPrint('!!! unmuteChat called');
    if (USE_MOCK_DATA) {
      final chats = _localRepository.getChats(userId);
      chatModel = chatModel.copyWith(isMuted: false, muteUntil: null);
      final updatedChats =
          chats.map((e) => e.id == chatID ? chatModel : e).toList();
      _localRepository.setChats(updatedChats, userId);
      _ref.read(chatsViewModelProvider.notifier).setChats(updatedChats);
      debugPrint('!!! chat unmuted ${chatModel.isMuted}');
      return;
    }

    final response = await _remoteRepository.unmuteChat(
      _ref.read(tokenProvider)!,
      chatID,
    );

    if (response.appError != null) {
      debugPrint('Error: Could not unmute the chat');
    } else {
      final chats = _localRepository.getChats(userId);
      chatModel.copyWith(isMuted: false, muteUntil: null);
      final updatedChats =
          chats.map((e) => e.id == chatID ? chatModel : e).toList();
      _localRepository.setChats(updatedChats, userId);
      _ref.read(chatsViewModelProvider.notifier).setChats(updatedChats);
    }
  }

  Future<void> updateMessageId({
    required String msgId,
    required String msgLocalId,
    required String chatId,
    required bool isAppropriate,
    Map<String, dynamic>? replyPreview,
  }) async {
    _ref.read(chatsViewModelProvider.notifier).updateMsgId(
          newMsgId: msgId,
          msgLocalId: msgLocalId,
          chatId: chatId,
          isAppropriate: isAppropriate,
          replyPreview: replyPreview,
        );
    await _persistCurrentZenoraChats();
  }

  void editMessageIdAck({
    required String msgId,
    required String content,
    required String chatId,
  }) {
    _ref.read(chatsViewModelProvider.notifier).editMessage(
          msgId: msgId,
          content: content,
          chatId: chatId,
        );

    _localRepository.setChats(
        _ref.read(chatsViewModelProvider), _ref.read(userProvider)!.id!);
  }

  void setEventsQueue(Queue<MessageEvent> queue) {
    _localRepository.setEventQueue(queue, _ref.read(userProvider)!.id!);
  }

  void updateDraft(ChatModel chatModel, String draft, bool updateLocal) {
    _lastOpenedChatId = chatModel.id;
    debugPrint('!!! updateDraft called');
    final String? chatID = chatModel.id;
    final String userId = _ref.read(userProvider)!.id!;
    if (chatID == null) {
      // final chats = _localRepository.getChats();
      // if (draft.isEmpty) {
      //   print('!!! chatID is null and draft is empty');
      //   final updatedChats = chats.where((chat) => chat.id != chatID).toList();
      //   _localRepository.setChats(updatedChats);
      // } else {
      //   print('!!! chatID is null and draft is not empty');
      //   final chat = chats.firstWhere((element) => element.id == null,
      //       orElse: () => chatModel);
      //   final updatedChat = chat.copyWith(draft: draft);
      //   _localRepository.setChats([...chats, updatedChat]);
      // }
      return;
    }

    if (USE_MOCK_DATA) {
      _lastOpenedChatId = null;
      final chats = _localRepository.getChats(userId);
      final chat = chats.firstWhere((element) => element.id == chatID);
      final updatedChat = chat.copyWith(draft: draft);
      final updatedChats =
          chats.map((e) => e.id == chatID ? updatedChat : e).toList();
      _localRepository.setChats(updatedChats, userId);
      _ref.read(chatsViewModelProvider.notifier).setChats(updatedChats);
      return;
    }

    // create send draft event
    final msgEvent = UpdateDraftEvent({
      'chatId': chatID,
      'content': draft,
    }, controller: this, msgId: '', chatId: chatID);
    _eventHandler.addEvent(msgEvent);
    if (updateLocal) {
      _lastOpenedChatId = null;
      final chats = _localRepository.getChats(userId);
      final chat = chats.firstWhere((element) => element.id == chatID);
      final updatedChat = chat.copyWith(draft: draft);
      final updatedChats =
          chats.map((e) => e.id == chatID ? updatedChat : e).toList();
      _localRepository.setChats(updatedChats, userId);
      _ref.read(chatsViewModelProvider.notifier).setChats(updatedChats);
    }
  }

  void receiveUpdatedDraft(String chatID, String draft) {
    if (chatID == _lastOpenedChatId) return;
    final String userId = _ref.read(userProvider)!.id!;
    final chats = _localRepository.getChats(userId);
    final chat = chats.firstWhere((element) => element.id == chatID);
    final updatedChat = chat.copyWith(draft: draft);
    final updatedChats =
        chats.map((e) => e.id == chatID ? updatedChat : e).toList();
    _localRepository.setChats(updatedChats, userId);
    _ref.read(chatsViewModelProvider.notifier).setChats(updatedChats);
  }

  Future<void> receiveCall(Map<String, dynamic> response) async {
    // Check if user is in a call already
    if (_ref.read(callStateProvider.notifier).isInCall()) {
      // Send busy signal
      debugPrint('!!! Call rejected: ${response['voiceCallId']}');
      return;
    }

    UserModel? caller = await getOtherUser(response['snederId']);
    _ref
        .read(callStateProvider.notifier)
        .receiveCall(response['voiceCallId'], caller);
    debugPrint('!!! Call received: ${response['voiceCallId']}');
  }

  Future<void> _refreshRoomsAfterCreation() async {
    // Background polling can already own the single-flight room refresh.
    // Wait for that request to release its lock, then perform a post-create fetch.
    var attempts = 0;
    while (_isFetchingRooms && attempts < 120) {
      await Future.delayed(const Duration(milliseconds: 100));
      attempts++;
    }
    await getUserChats();
  }

  Future<bool> createGroup({
    required String type,
    required String name,
    required List<String> members,
    required Function(Map<String, dynamic> res) onEventComplete,
    String visibility = 'private',
    String chatId = '',
    String description = '',
    File? avatar,
  }) async {
    if (_roomCreationInProgress) return false;

    final normalizedMembers = members.map((id) => id.trim())
        .where((id) => id.isNotEmpty).toSet().toList()..sort();
    final fingerprint = <String>[
      type.trim().toLowerCase(),
      name.trim(),
      visibility.trim().toLowerCase(),
      chatId.trim().toLowerCase(),
      description.trim(),
      normalizedMembers.join(','),
      avatar?.path ?? '',
    ].join('\u001f');

    if (!_roomCreationRequestIds.containsKey(fingerprint) &&
        _roomCreationRequestIds.length >= 64) {
      _roomCreationRequestIds.remove(_roomCreationRequestIds.keys.first);
    }
    final requestId = _roomCreationRequestIds.putIfAbsent(
      fingerprint,
      () => const Uuid().v4().replaceAll('-', '').toLowerCase(),
    );

    _roomCreationInProgress = true;
    try {
      final created = await ZenoraRoomRepository(ZenoraApiClient.instance).createRoom(
        type: type,
        name: name,
        userIds: normalizedMembers,
        clientRequestId: requestId,
        visibility: visibility,
        chatId: chatId,
        roomBio: description,
        avatar: avatar,
      );
      await _refreshRoomsAfterCreation();

      final memberRows = <Map<String, dynamic>>[
        {'user': (_ref.read(userProvider)?.id ?? '').toString()},
        ...normalizedMembers.map((id) => <String, dynamic>{'user': id}),
      ];
      await Future.sync(() => onEventComplete({
        'success': true,
        'data': {
          '_id': (created['id'] ?? '').toString(),
          'name': (created['name'] ?? name).toString(),
          'type': (created['type'] ?? type).toString(),
          'members': memberRows,
          'visibility': created['visibility'],
          'chat_id': created['chat_id'],
          'invite_token': created['invite_token'],
          'avatar_error': created['avatar_error'],
        },
      }));
      _roomCreationRequestIds.remove(fingerprint);
      return true;
    } catch (error, stackTrace) {
      debugPrint('Zenora room creation failed: $error\n$stackTrace');
      try {
        await Future.sync(() => onEventComplete({
          'success': false,
          'error': error is ZenoraApiException ? error.message : error.toString(),
        }));
      } catch (callbackError) {
        debugPrint('Room creation failure callback failed: $callbackError');
      }
      // Retain this key so retrying the same payload cannot create a duplicate
      // if the server committed but the client did not receive its response.
      return false;
    } finally {
      _roomCreationInProgress = false;
    }
  }

  Future<bool> deleteGroup({
    required String chatId,
    required Function(Map<String, dynamic> res) onEventComplete,
  }) async {
    Map<String, dynamic> payload = {
      "chatId": chatId,
    };
    final msgEvent = DeleteGroupEvent(payload,
        controller: this,
        msgId: '',
        chatId: '',
        onEventComplete: onEventComplete);
    _eventHandler.addEvent(msgEvent);
    getUserChats();
    return true;
  }

  Future<bool> leaveGroup({
    required String chatId,
    required Function(Map<String, dynamic> res) onEventComplete,
  }) async {
    Map<String, dynamic> payload = {
      "chatId": chatId,
    };
    final msgEvent = LeaveGroupEvent(payload,
        controller: this,
        msgId: '',
        chatId: '',
        onEventComplete: onEventComplete);
    _eventHandler.addEvent(msgEvent);
    getUserChats();
    return true;
  }

  Future<bool> addMembers({
    required String chatId,
    required List<String> members,
    required Function(Map<String, dynamic> res) onEventComplete,
  }) async {
    Map<String, dynamic> payload = {
      "chatId": chatId,
      "users": members,
    };
    final msgEvent = AddMembersEvent(payload,
        controller: this,
        msgId: '',
        chatId: '',
        onEventComplete: onEventComplete);
    _eventHandler.addEvent(msgEvent);
    getUserChats();
    return true;
  }

  Future<bool> addAdmin({
    required String chatId,
    required List<String> members,
    required Function(Map<String, dynamic> res) onEventComplete,
  }) async {
    Map<String, dynamic> payload = {
      "chatId": chatId,
      "members": members,
    };
    final msgEvent = AddAdminEvent(payload,
        controller: this,
        msgId: '',
        chatId: '',
        onEventComplete: onEventComplete);
    _eventHandler.addEvent(msgEvent);
    getUserChats();
    return true;
  }

  Future<bool> removeMember({
    required String chatId,
    required List<String> members,
    required Function(Map<String, dynamic> res) onEventComplete,
  }) async {
    Map<String, dynamic> payload = {
      "chatId": chatId,
      "members": members,
    };
    final msgEvent = RemoveMemberEvent(payload,
        controller: this,
        msgId: '',
        chatId: '',
        onEventComplete: onEventComplete);
    _eventHandler.addEvent(msgEvent);
    getUserChats();
    return true;
  }

  Future<bool> setPermissions({
    required String chatId,
    required Function(Map<String, dynamic> res) onEventComplete,
    required String type,
    required String who,
  }) async {
    Map<String, dynamic> payload = {
      "chatId": chatId,
      "type": type,
      "who": who,
    };
    final msgEvent = SetPermissions(payload,
        controller: this,
        msgId: '',
        chatId: '',
        onEventComplete: onEventComplete);
    getUserChats();
    _eventHandler.addEvent(msgEvent);
    return true;
  }

  Future<void> filterGroup({
    required String chatId,
  }) async {
    final sessionID = _ref.read(tokenProvider);
    final response = await _remoteRepository.filterGroup(sessionID!, chatId);
    if (response.appError != null) {
      debugPrint('Error: Could not filter the group');
    } else {
      await getUserChats();
      _ref
          .read(chatsViewModelProvider.notifier)
          .setChats(_localRepository.getChats(_ref.read(userProvider)!.id!));
      debugPrint('!!! group filtered');
    }
  }

  Future<void> unFilterGroup({
    required String chatId,
  }) async {
    final sessionID = _ref.read(tokenProvider);
    final response = await _remoteRepository.unFilterGroup(sessionID!, chatId);
    if (response.appError != null) {
      debugPrint('Error: Could not un filter the group');
    } else {
      await getUserChats();
      _ref
          .read(chatsViewModelProvider.notifier)
          .setChats(_localRepository.getChats(_ref.read(userProvider)!.id!));
      debugPrint('!!! group unfiltered');
    }
  }
}
