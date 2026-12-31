// ignore_for_file: must_be_immutable

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:dio/dio.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_cupertino_datetime_picker/flutter_cupertino_datetime_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/mock/constants_mock.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/theme/zenora_avatar_accent.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/core/view/widget/popup_menu_widget.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/models/gif_models.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/services/audio_recording_service.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_reaction_animation_controller.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_mini_player.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:telware_cross_platform/features/chat/utils/mention_reply_visibility.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_channel_composer_policy.dart';
import 'package:telware_cross_platform/features/chat/utils/composer_text_policy.dart';
import 'package:telware_cross_platform/features/chat/view/widget/bottom_input_bar_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/call_overlay_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/avatar_generator.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_header_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_chat_glass_surface.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_messages_list.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_chat_history_skeleton.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_history_presentation.dart';
import 'package:telware_cross_platform/features/chat/models/sticker_models.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_reaction_details_sheet.dart';
import 'package:telware_cross_platform/features/chat/models/zenora_reaction_policy.dart';
import 'package:telware_cross_platform/features/chat/models/zenora_reaction_policy_refresh.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_dm_pin_scope_dialog.dart';
import 'package:telware_cross_platform/features/chat/view/widget/date_label_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/magic_recording_button.dart';
import 'package:telware_cross_platform/features/chat/view/widget/composer_recording_overlay_controller.dart';
import 'package:telware_cross_platform/features/chat/view/widget/new_chat_screen_sticker.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/home/repository/home_remote_repository.dart';
import 'package:telware_cross_platform/features/chat/utils/message_selection_state.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_message_delete_policy.dart';
import 'package:telware_cross_platform/features/chat/utils/forward_message_navigation.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_message_delete_dialog.dart';
import 'package:telware_cross_platform/features/contacts/view/widget/zenora_contact_dialogs.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_security_repository.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart'
    as utils;

import '../../../../core/routes/routes.dart';
import '../widget/reply_widget.dart';
import 'create_chat_screen.dart';

class ChatScreen extends ConsumerStatefulWidget {
  static const String route = '/chat';
  final String chatId;
  final ChatModel? chatModel;
  final List<MessageModel>? forwardedMessages;
  final String? initialMessageId;
  final int? initialUploadId;
  final bool isRoomPreview;

  const ChatScreen({
    super.key,
    this.chatId = "",
    this.chatModel,
    this.forwardedMessages,
    this.initialMessageId,
    this.initialUploadId,
    this.isRoomPreview = false,
  });

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreen();
}

class _ChatScreen extends ConsumerState<ChatScreen>
    with WidgetsBindingObserver {
  late AudioRecorderService _audioRecorderService;
  final ComposerRecordingOverlayController _recordingOverlayController =
      ComposerRecordingOverlayController();

  List<dynamic> chatContent = [];
  final TextEditingController _messageController = TextEditingController();
  final TextEditingController _chatSearchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  Timer? _messageSyncTimer;
  Timer? _chatSearchDebounce;
  CancelToken? _chatSearchCancelToken;
  int _chatSearchRequestSequence = 0;
  Timer? _pinnedMessagesSyncTimer;
  Timer? _groupReadStateTimer;
  Timer? _historyReadDebounceTimer;
  Timer? _scrollPositionSaveTimer;
  Timer? _historyRetryTimer;
  bool _didRestoreScrollPosition = false;
  Timer? _typingStatusTimer;
  Timer? _typingStopTimer;
  Timer? _typingHeartbeatTimer;
  final GlobalKey _chatMessagesListKey = GlobalKey();
  bool _autoHistoryLoadInProgress = false;
  bool _historyCheckScheduled = false;
  String? _blockedHistoryCursor;
  String? _blockedNewerHistoryCursor;
  bool _typingStateSent = false;
  bool _typingStatusRequestInFlight = false;
  List<String> _activeTypingNames = <String>[];
  String _lastVisibleReadRangeKey = '';
  Timer? _pinnedHighlightTimer;
  Timer? _notificationStatusTimer;
  Timer? _reactionNotificationHighlightTimer;
  final List<Map<String, dynamic>> _unreadMentionNotifications = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> _unreadReactionNotifications = <Map<String, dynamic>>[];
  bool _notificationStatusRequestInFlight = false;
  bool _mentionJumpInProgress = false;
  bool _reactionJumpInProgress = false;
  bool _jumpToLatestInProgress = false;
  bool _showScrollToLatestButton = false;
  double _composerPanelHeight = 0;
  final GlobalKey _chatTopChromeKey = GlobalKey();
  final GlobalKey _chatBottomChromeKey = GlobalKey();
  double _chatTopChromeHeight = 0;
  double _chatBottomChromeHeight = 96;
  bool _chatChromeMeasureScheduled = false;
  int _notificationStatusGeneration = 0;
  int _lastObservedNewestMessageId = 0;
  int _unreadNewMessagesCount = 0;
  String? _highlightedReactionMessageId;
  String? _highlightedReactionEmoji;
  final Map<String, GlobalKey> _messageKeys = <String, GlobalKey>{};
  String? _highlightedPinnedMessageId;
  Color? _highlightedPinnedMessageAccentColor;
  late String _chosenAnimation;
  MessageModel? replyMessage;
  MessageModel? editMessage;
  final MessageSelectionState _messageSelection = MessageSelectionState(maxSelection: 50);

  List<MessageModel> get selectedMessages => _currentSelectedMessages();
  List<MessageModel> pinnedMessages = [];
  int indexInPinnedMessage = 0;
  ZenoraReactionPolicy _reactionPolicy = const ZenoraReactionPolicy(
    enabled: false,
    canUseAnyEmoji: false,
  );
  bool _reactionPolicyLoading = false;
  String _reactionPolicyRoomId = '';
  String _reactionPolicyAttemptedRoomId = '';
  Timer? _reactionPolicyRetryTimer;
  int _reactionPolicyRetryAttempt = 0;
  int _reactionPolicyGeneration = 0;

  late ChatModel chatModel;
  bool isSearching = false;
  bool isShowAsList = false;
  int _numberOfMatches = 0;
  bool _isMuted = false;
  bool isLoading = true;
  bool _initialHistoryLoadFailed = false;
  bool _greetingStickerSending = false;
  bool isTextEmpty = true;
  bool _isRoomPreview = false;
  bool _joiningPreviewRoom = false;
  bool _blockActionBusy = false;
  bool _botStartBusy = false;
  bool _chatActionBusy = false;
  bool _channelMuteActionBusy = false;
  bool _previewJoinRequestSent = false;
  bool showMuteOptions = false;
  // ignore: prefer_final_fields
  int _currentMatch = 1;

  // ignore: unused_field
  int _currentMatchIndex = 0;
  Map<int, List<MapEntry<int, int>>> _messageMatches = {};

  List<MessageModel> _chatSearchResults = <MessageModel>[];
  List<Map<String, dynamic>> _chatSearchSenders = <Map<String, dynamic>>[];
  bool _chatSearchSendersLoaded = false;
  bool _chatSearchLoading = false;
  String? _chatSearchError;
  String _chatSearchScope = 'messages';
  int? _chatSearchSenderId;
  DateTime? _chatSearchDateFrom;
  DateTime? _chatSearchDateTo;
  String? _chatSearchNextCursor;
  bool _chatSearchHasMore = false;

  bool get _hasActiveChatSearchFilters =>
      _chatSearchScope != 'messages' ||
      _chatSearchSenderId != null ||
      _chatSearchDateFrom != null ||
      _chatSearchDateTo != null;

  late ChatType type;

  @override
  void initState() {
    super.initState();
    _isRoomPreview = widget.isRoomPreview;
    _messageController.text = widget.chatModel?.draft ?? "";
    _messageController.addListener(_onComposerChanged);
    _scrollController.addListener(_scheduleAutoHistoryLoadCheck);
    _scrollController.addListener(_scheduleVisibleReadReceiptSync);
    _scrollController.addListener(_scheduleScrollPositionSave);
    _scrollController.addListener(_updateFloatingJumpControls);
    ZenoraReactionPolicyRefresh.revision.addListener(
      _onReactionPolicyRevisionChanged,
    );

    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final roomId = widget.chatModel?.id ?? widget.chatId;
      if (roomId.isNotEmpty) {
        final currentChat = _currentChatModel();
        if (!_isRoomPreview) _ensureReactionPolicyForChat(currentChat);
        // Hold normal edge pagination until the first history request settles.
        _autoHistoryLoadInProgress = true;
        unawaited(_loadInitialChatHistory(roomId));
        if (!_isRoomPreview) {
          unawaited(_refreshPinnedMessages(roomId));
          _startPinnedMessagesPolling(roomId);
        }
      } else if (mounted) {
        setState(() {
          isLoading = false;
          _initialHistoryLoadFailed = false;
        });
      }
    });
    _chosenAnimation = utils.getRandomLottieAnimation();
    // Initialize the AudioRecorderService
    _audioRecorderService = AudioRecorderService(updateUI: setState);
  }

  Future<void> _loadInitialChatHistory(String roomId) async {
    var loaded = false;
    try {
      final controller = ref.read(chattingControllerProvider);
      final targetMessageId = widget.initialMessageId?.trim();
      if (targetMessageId != null && targetMessageId.isNotEmpty) {
        // Search navigation must have the complete around-message page before
        // regular edge pagination starts.
        _didRestoreScrollPosition = true;
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
        loaded = await _jumpToPinnedMessageId(
          targetMessageId,
          forceAroundFetch: true,
        );
      } else {
        loaded = await controller.loadOldMsgs(
          chatId: roomId,
          pageMsgId: '',
        );
        if (!mounted) return;
        if (!_isRoomPreview) await _restoreSavedScrollPosition(roomId);
      }

      if (!mounted) return;
      _resetNewestMessageBaseline();
      if (!_isRoomPreview) {
        _startChatMessagePolling(roomId);
        _startGroupReadStatePolling(roomId);
        _startTypingStatusPolling(roomId);
        _startChatNotificationStatusPolling(roomId);
        _scheduleVisibleReadReceiptSync();
      }
    } catch (error, stackTrace) {
      debugPrint('Zenora initial chat history load failed: $error');
      debugPrint(stackTrace.toString());
    } finally {
      _autoHistoryLoadInProgress = false;
      if (mounted) {
        final currentChat = _currentChatModel();
        final hasCachedMessages = currentChat?.messages.isNotEmpty ?? false;
        setState(() {
          isLoading = false;
          // Keep locally cached history usable during a network outage.
          _initialHistoryLoadFailed = !loaded && !hasCachedMessages;
        });
        _scheduleAutoHistoryLoadCheck();
      }
    }
  }

  Future<void> _retryInitialHistoryLoad() async {
    if (isLoading) return;
    final roomId = (widget.chatModel?.id ?? widget.chatId).trim();
    if (roomId.isEmpty || !mounted) return;
    setState(() {
      isLoading = true;
      _initialHistoryLoadFailed = false;
    });
    _autoHistoryLoadInProgress = true;
    await _loadInitialChatHistory(roomId);
  }

  int _newestMessageId(ChatModel chat) {
    var newestId = chat.lastMessageId;
    for (final message in chat.messages) {
      final id = int.tryParse(message.id ?? '') ?? 0;
      if (id > newestId) newestId = id;
    }
    return newestId;
  }

  void _resetNewestMessageBaseline() {
    final chat = _currentChatModel();
    _lastObservedNewestMessageId = chat == null ? 0 : _newestMessageId(chat);
    _unreadNewMessagesCount = 0;
    _updateFloatingJumpControls();
  }

  void _recordNewIncomingMessages(String roomId) {
    final chat = _currentChatModel();
    if (!mounted || chat == null || (chat.id ?? widget.chatId) != roomId) return;
    final newestId = _newestMessageId(chat);
    if (_lastObservedNewestMessageId <= 0) {
      _lastObservedNewestMessageId = newestId;
      return;
    }
    if (newestId <= _lastObservedNewestMessageId) return;
    final newMessageCount = chat.messages.where((message) {
      final id = int.tryParse(message.id ?? '') ?? 0;
      return id > _lastObservedNewestMessageId && id <= newestId;
    }).length;
    _lastObservedNewestMessageId = newestId;
    final isAwayFromLatest = _scrollController.hasClients &&
        _scrollController.position.hasContentDimensions &&
        _scrollController.position.extentBefore > 120;
    if (isAwayFromLatest && newMessageCount > 0) {
      setState(() {
        _unreadNewMessagesCount =
            (_unreadNewMessagesCount + newMessageCount).clamp(0, 1000000).toInt();
        _showScrollToLatestButton = true;
      });
    } else if (!isAwayFromLatest && _scrollController.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        _scrollController.animateTo(
          _scrollController.position.minScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      });
    }
  }

  void _updateFloatingJumpControls() {
    if (!mounted || !_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (!position.hasContentDimensions) return;
    final roomId = chatModel.id ?? widget.chatId;
    final controller = ref.read(chattingControllerProvider);
    final hasNewerHistory = roomId.isNotEmpty &&
        controller.hasMoreNewerHistory(roomId);
    final distanceFromLatest = position.extentBefore;
    final atLatest = distanceFromLatest <= 80 && !hasNewerHistory;
    final showScrollButton = distanceFromLatest > 120 ||
        hasNewerHistory || _unreadNewMessagesCount > 0;
    if (atLatest && _unreadNewMessagesCount > 0) {
      setState(() {
        _unreadNewMessagesCount = 0;
        _showScrollToLatestButton = false;
      });
      return;
    }
    if (_showScrollToLatestButton != showScrollButton) {
      setState(() => _showScrollToLatestButton = showScrollButton);
    }
  }

  Future<void> _jumpToNewestMessages() async {
    if (_jumpToLatestInProgress || !mounted || !_scrollController.hasClients) return;
    _jumpToLatestInProgress = true;
    final roomId = chatModel.id ?? widget.chatId;
    final controller = ref.read(chattingControllerProvider);
    try {
      var pageCount = 0;
      while (controller.hasMoreNewerHistory(roomId) && pageCount < 40) {
        final cursorBefore = controller.newerHistoryCursor(roomId);
        if (cursorBefore == null || cursorBefore <= 0) break;
        final loaded = await controller.loadNewerHistory(
          chatId: roomId,
          count: 100,
        );
        if (!mounted) return;
        await WidgetsBinding.instance.endOfFrame;
        final cursorAfter = controller.newerHistoryCursor(roomId);
        pageCount++;
        if (!loaded || cursorAfter == null || cursorAfter <= cursorBefore) break;
      }
      if (!mounted || !_scrollController.hasClients) return;
      if (controller.hasMoreNewerHistory(roomId)) {
        _scheduleAutoHistoryLoadCheck();
        return;
      }
      await _scrollController.animateTo(
        _scrollController.position.minScrollExtent,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
      if (!mounted) return;
      _lastObservedNewestMessageId = _newestMessageId(_currentChatModel() ?? chatModel);
      setState(() {
        _unreadNewMessagesCount = 0;
        _showScrollToLatestButton = false;
      });
    } finally {
      _jumpToLatestInProgress = false;
      if (mounted) _scheduleAutoHistoryLoadCheck();
    }
  }

  Future<void> _jumpToNextMentionNotification() async {
    if (!shouldShowMentionReplyJump(chatModel.type) ||
        _mentionJumpInProgress ||
        _unreadMentionNotifications.isEmpty) return;
    final notification = _unreadMentionNotifications.first;
    final notificationId = int.tryParse((notification['id'] ?? '').toString()) ?? 0;
    final messageId = int.tryParse((notification['message_id'] ?? '').toString()) ?? 0;
    final roomId = chatModel.id ?? widget.chatId;
    if (notificationId <= 0 || messageId <= 0 || roomId.isEmpty) return;
    _mentionJumpInProgress = true;
    try {
      final jumped = await _jumpToPinnedMessageId(messageId.toString());
      if (!jumped || !mounted) return;
      await ref.read(chattingControllerProvider).markMentionNotificationRead(
        chatId: roomId,
        mentionId: notificationId,
      );
      if (mounted) await _refreshChatNotificationStatus(roomId);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not mark mention as read: $error')),
        );
      }
    } finally {
      _mentionJumpInProgress = false;
    }
  }

  Future<void> _jumpToNextReactionNotification() async {
    if (_reactionJumpInProgress || _unreadReactionNotifications.isEmpty) return;
    final notification = _unreadReactionNotifications.first;
    final notificationId = int.tryParse((notification['id'] ?? '').toString()) ?? 0;
    final messageId = int.tryParse((notification['message_id'] ?? '').toString()) ?? 0;
    final emoji = (notification['emoji'] ?? '').toString();
    final roomId = chatModel.id ?? widget.chatId;
    if (notificationId <= 0 || messageId <= 0 || roomId.isEmpty) return;
    _reactionJumpInProgress = true;
    try {
      final jumped = await _jumpToPinnedMessageId(messageId.toString());
      if (!jumped || !mounted) return;
      _reactionNotificationHighlightTimer?.cancel();
      setState(() {
        _highlightedReactionMessageId = messageId.toString();
        _highlightedReactionEmoji = emoji.isEmpty ? null : emoji;
      });
      _reactionNotificationHighlightTimer = Timer(
        const Duration(milliseconds: 1400),
        () {
          if (!mounted) return;
          setState(() {
            _highlightedReactionMessageId = null;
            _highlightedReactionEmoji = null;
          });
        },
      );
      await ref.read(chattingControllerProvider).markReactionNotificationRead(
        chatId: roomId,
        reactionId: notificationId,
      );
      if (mounted) await _refreshChatNotificationStatus(roomId);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not mark reaction as read: $error')),
        );
      }
    } finally {
      _reactionJumpInProgress = false;
    }
  }

  Widget _buildFloatingJumpButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    int count = 0,
    Color? iconColor,
  }) {
    final surface = Theme.of(context).colorScheme.surface;
    return Tooltip(
      message: tooltip,
      child: SizedBox(
        width: 48,
        height: 48,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: Material(
                color: surface,
                elevation: 4,
                shadowColor: Colors.black.withOpacity(0.20),
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onPressed,
                  child: Icon(
                    icon,
                    size: 23,
                    color: iconColor ?? Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            ),
            if (count > 0)
              Positioned(
                top: -4,
                right: -5,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 19, minHeight: 19),
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE53935),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: surface, width: 1.5),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    count > 99 ? '99+' : count.toString(),
                    style: TextStyle(
                      color: ZenoraThemeColors.of(context).composerText,
                      fontSize: 10,
                      height: 1,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _startChatMessagePolling(String roomId) {
    _messageSyncTimer?.cancel();
    if (_isRoomPreview) return;
    _messageSyncTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted) return;
      unawaited(() async {
        await ref.read(chattingControllerProvider).syncNewMessages(chatId: roomId);
        if (!mounted) return;
        _recordNewIncomingMessages(roomId);
        _scheduleVisibleReadReceiptSync();
        unawaited(_refreshChatNotificationStatus(roomId));
      }());
    });
  }

  void _startChatNotificationStatusPolling(String roomId) {
    _notificationStatusTimer?.cancel();
    if (_isRoomPreview) return;
    _notificationStatusGeneration++;
    _unreadMentionNotifications.clear();
    _unreadReactionNotifications.clear();
    unawaited(_refreshChatNotificationStatus(roomId));
    _notificationStatusTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (mounted) unawaited(_refreshChatNotificationStatus(roomId));
    });
  }

  List<Map<String, dynamic>> _parseNotificationItems(dynamic rawItems) {
    if (rawItems is! List) return <Map<String, dynamic>>[];
    final parsed = <Map<String, dynamic>>[];
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final item = raw.map((key, value) => MapEntry(key.toString(), value));
      final notificationId = int.tryParse((item['id'] ?? '').toString()) ?? 0;
      final messageId = int.tryParse((item['message_id'] ?? '').toString()) ?? 0;
      if (notificationId <= 0 || messageId <= 0) continue;
      parsed.add(item);
    }
    parsed.sort((a, b) =>
        (int.tryParse((a['id'] ?? '').toString()) ?? 0).compareTo(
          int.tryParse((b['id'] ?? '').toString()) ?? 0,
        ));
    return parsed;
  }

  Future<void> _refreshChatNotificationStatus(String roomId) async {
    if (!mounted || roomId.isEmpty || _notificationStatusRequestInFlight) return;
    _notificationStatusRequestInFlight = true;
    final generation = ++_notificationStatusGeneration;
    final controller = ref.read(chattingControllerProvider);
    try {
      final results = await Future.wait<Map<String, dynamic>?>(<Future<Map<String, dynamic>?>>[
        () async {
          try {
            return await controller.fetchMentionNotificationStatus(chatId: roomId);
          } catch (error) {
            debugPrint('Zenora mention status refresh deferred: $error');
            return null;
          }
        }(),
        () async {
          try {
            return await controller.fetchReactionNotificationStatus(chatId: roomId);
          } catch (error) {
            debugPrint('Zenora reaction status refresh deferred: $error');
            return null;
          }
        }(),
      ]);
      if (!mounted || generation != _notificationStatusGeneration ||
          (chatModel.id ?? widget.chatId) != roomId) return;
      final mentionPayload = results[0];
      final reactionPayload = results[1];
      final mentions = mentionPayload == null
          ? null
          : mentionPayload['enabled'] == false
              ? <Map<String, dynamic>>[]
              : _parseNotificationItems(mentionPayload['mentions']);
      final reactions = reactionPayload == null
          ? null
          : reactionPayload['enabled'] == false
              ? <Map<String, dynamic>>[]
              : _parseNotificationItems(reactionPayload['mentions']);
      final mentionsChanged = mentions != null &&
          !const DeepCollectionEquality().equals(
            _unreadMentionNotifications,
            mentions,
          );
      final reactionsChanged = reactions != null &&
          !const DeepCollectionEquality().equals(
            _unreadReactionNotifications,
            reactions,
          );
      if (mentionsChanged || reactionsChanged) {
        setState(() {
          if (mentionsChanged) {
            _unreadMentionNotifications
              ..clear()
              ..addAll(mentions!);
          }
          if (reactionsChanged) {
            _unreadReactionNotifications
              ..clear()
              ..addAll(reactions!);
          }
        });
      }
    } finally {
      _notificationStatusRequestInFlight = false;
    }
  }

  void _startGroupReadStatePolling(String roomId) {
    _groupReadStateTimer?.cancel();
    if (_isRoomPreview) return;
    final chat = _currentChatModel();
    if (chat == null || chat.type != ChatType.group || roomId.isEmpty) return;
    unawaited(_syncCurrentGroupReadStates(roomId));
    _groupReadStateTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted) return;
      unawaited(_syncCurrentGroupReadStates(roomId));
    });
  }

  Future<void> _toggleChannelMute() async {
    if (_channelMuteActionBusy || !mounted) return;
    final roomId = int.tryParse((chatModel.id ?? widget.chatId).trim()) ?? 0;
    if (roomId <= 0) {
      showToastMessage('Could not identify this channel. Refresh and try again.');
      return;
    }

    final shouldMute = !chatModel.isMuted;
    setState(() => _channelMuteActionBusy = true);
    try {
      final result = await ref.read(chattingControllerProvider).performBulkChatAction(
        action: shouldMute ? 'mute' : 'unmute',
        roomIds: <String>[roomId.toString()],
      );
      final confirmedMuted =
          int.tryParse((result['is_muted'] ?? '').toString()) ?? -1;
      if (confirmedMuted != (shouldMute ? 1 : 0)) {
        throw StateError('The server did not confirm the requested channel notification state.');
      }
      final refreshed = ref
          .read(chatsViewModelProvider.notifier)
          .getChatById(roomId.toString());
      if (refreshed == null || refreshed.isMuted != shouldMute) {
        throw StateError('The channel notification state could not be refreshed.');
      }
      if (mounted) {
        showToastMessage(shouldMute ? 'Channel muted' : 'Channel unmuted');
      }
    } catch (error, stackTrace) {
      debugPrint('[Zenora channel mute] update failed: $error');
      debugPrint(stackTrace.toString());
      if (mounted) {
        showToastMessage(
          'Could not ${shouldMute ? 'mute' : 'unmute'} channel. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _channelMuteActionBusy = false);
    }
  }

  Widget _buildChannelMuteBar({required bool showUnmute}) {
    return Container(
      width: double.infinity,
      color: ZenoraThemeColors.of(context).composerSurface,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: SafeArea(
        top: false,
        child: SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton.icon(
            onPressed: _channelMuteActionBusy ? null : _toggleChannelMute,
            style: FilledButton.styleFrom(
              backgroundColor: ZenoraThemeColors.of(context).divider,
              foregroundColor: ZenoraThemeColors.of(context).composerText,
              disabledBackgroundColor: ZenoraThemeColors.of(context).composerSurface,
              disabledForegroundColor: ZenoraThemeColors.of(context).composerSecondaryText,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: _channelMuteActionBusy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    showUnmute
                        ? Icons.notifications_active_outlined
                        : Icons.notifications_off_outlined,
                    size: 19,
                  ),
            label: Text(
              _channelMuteActionBusy
                  ? 'Please wait…'
                  : showUnmute
                      ? 'Unmute'
                      : 'Mute',
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _unblockCurrentPeer() async {
    if (_blockActionBusy) return;
    final currentUserId = ref.read(userProvider)?.id ?? '';
    final peerId = chatModel.userIds.firstWhere(
      (userId) => userId.isNotEmpty && userId != currentUserId,
      orElse: () => '',
    );
    final targetUserId = int.tryParse(peerId) ?? 0;
    if (targetUserId <= 0) {
      showToastMessage('Could not identify this user. Refresh the chat and try again.');
      return;
    }

    final confirmed = await showZenoraContactConfirmationDialog(
      context: context,
      title: 'Unblock user?',
      message: 'Allow ${chatModel.title} to message you again and view the profile information permitted by your privacy settings?',
      confirmLabel: 'UNBLOCK',
      destructive: false,
    );
    if (!confirmed || !mounted) return;

    setState(() => _blockActionBusy = true);
    try {
      await ZenoraSecurityRepository().setUserBlocked(
        userId: targetUserId,
        blocked: false,
      );
      // Refresh rooms immediately. If the other person has also blocked you,
      // blockedMe remains true and the non-actionable notice stays in place.
      try {
        await ref.read(chattingControllerProvider).getUserChats(forceRefresh: true);
      } catch (refreshError) {
        // The block mutation is already committed. The regular rooms poll will
        // reconcile UI state even if this optional immediate refresh fails.
        debugPrint('[Zenora chat] post-unblock room refresh failed: $refreshError');
      }
      if (mounted) showToastMessage('User unblocked');
    } catch (error) {
      if (mounted) {
        showToastMessage(
          'Could not unblock user: ${error.toString().replaceAll('_', ' ')}',
        );
      }
    } finally {
      if (mounted) setState(() => _blockActionBusy = false);
    }
  }

  Widget _buildPrivateBlockBar({required bool showUnblock}) {
    return Container(
      width: double.infinity,
      color: ZenoraThemeColors.of(context).composerSurface,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: SafeArea(
        top: false,
        child: showUnblock
            ? SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  onPressed: _blockActionBusy ? null : _unblockCurrentPeer,
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    foregroundColor: ZenoraThemeColors.of(context).composerText,
                    disabledBackgroundColor: ZenoraThemeColors.of(context).composerSurface,
                    disabledForegroundColor: ZenoraThemeColors.of(context).composerSecondaryText,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: _blockActionBusy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(Icons.lock_open_rounded, size: 19),
                  label: Text(_blockActionBusy ? 'Please wait…' : 'Unblock user'),
                ),
              )
            : Padding(
                padding: EdgeInsets.symmetric(vertical: 14, horizontal: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.lock_outline_rounded,
                        size: 18, color: ZenoraThemeColors.of(context).composerSecondaryText),
                    SizedBox(width: 9),
                    Flexible(
                      child: Text(
                        "You can't send messages to this user.",
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: ZenoraThemeColors.of(context).composerSecondaryText,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildBotStartBar() {
    return Container(
      width: double.infinity,
      color: ZenoraThemeColors.of(context).composerSurface,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: SafeArea(
        top: false,
        child: SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton.icon(
            onPressed: _botStartBusy ? null : () => unawaited(_startBotConversation()),
            icon: _botStartBusy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(Icons.play_arrow_rounded),
            label: Text(_botStartBusy ? 'PLEASE WAIT…' : 'START'),
          ),
        ),
      ),
    );
  }

  Future<void> _startBotConversation() async {
    if (_botStartBusy || !mounted || chatModel.accountType != 'bot') return;
    setState(() => _botStartBusy = true);
    try {
      _messageController.text = '/start';
      await _sendMessage(ref: ref, contentType: 'text');
    } catch (error) {
      if (mounted) showToastMessage('Could not start this bot. Please try again.');
      debugPrint('[Zenora StickerBot] start command failed: $error');
    } finally {
      if (mounted) setState(() => _botStartBusy = false);
    }
  }

  String _privatePresenceLabel(ChatModel chat) {
    if (!chat.presenceVisible) return 'last seen a long time ago';
    if (chat.isOnline) return 'online';
    final lastSeen = DateTime.tryParse((chat.lastSeenAt ?? '').trim());
    if (lastSeen == null) return 'last seen a long time ago';
    final age = DateTime.now().difference(lastSeen.toLocal());
    if (age.isNegative || age.inSeconds < 60) return 'last seen just now';
    if (age.inMinutes < 60) return 'last seen ${age.inMinutes} minutes ago';
    if (age.inHours < 24) return 'last seen ${age.inHours} hours ago';
    if (age.inDays < 7) return 'last seen ${age.inDays} days ago';
    return 'last seen a long time ago';
  }

  String _typingStatusLabel(ChatModel chat) {
    if (chat.type == ChatType.private) return 'is typing';

    final names = _activeTypingNames
        .map((name) => name.trim())
        .where((name) => name.isNotEmpty)
        .toList(growable: false);
    if (names.isEmpty) return 'is typing';
    if (names.length == 1) return '${names.first} is typing';
    if (names.length == 2) return '${names[0]} and ${names[1]} are typing';

    final otherCount = names.length - 2;
    final otherLabel = otherCount == 1 ? 'other' : 'others';
    return '${names[0]}, ${names[1]} and $otherCount $otherLabel are typing';
  }


  void _startPinnedMessagesPolling(String roomId) {
    _pinnedMessagesSyncTimer?.cancel();
    _pinnedMessagesSyncTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted) return;
      unawaited(_refreshPinnedMessages(roomId));
    });
  }

  Future<void> _refreshPinnedMessages(String roomId) async {
    if (_isRoomPreview || roomId.isEmpty || !mounted) return;
    final items = await ref.read(chattingControllerProvider).loadPinnedMessages(roomId);
    if (!mounted ||
        const DeepCollectionEquality().equals(pinnedMessages, items)) {
      return;
    }
    setState(() {
      pinnedMessages = items;
      if (pinnedMessages.isEmpty) {
        indexInPinnedMessage = 0;
      } else if (indexInPinnedMessage >= pinnedMessages.length) {
        indexInPinnedMessage = pinnedMessages.length - 1;
      }
    });
  }

  /// Loads reaction permissions once the actual conversation model is
  /// available. Some entry points navigate with only a chat ID; in that case
  /// the first frame is built before the provider has hydrated the chat.
  /// Retrying from build prevents the reaction policy from remaining disabled
  /// for the entire screen lifetime.
  void _ensureReactionPolicyForChat(ChatModel? chat) {
    if (_isRoomPreview) return;
    final roomId = chat?.id ?? '';
    if (chat == null ||
        roomId.isEmpty ||
        _reactionPolicyAttemptedRoomId == roomId ||
        (_reactionPolicyRoomId == roomId && !_reactionPolicyLoading)) {
      return;
    }

    _reactionPolicyAttemptedRoomId = roomId;
    if (chat.type == ChatType.group || chat.type == ChatType.channel) {
      unawaited(_loadReactionPolicy(roomId));
      return;
    }

    if (chat.type == ChatType.private) {
      _reactionPolicyRoomId = roomId;
      if (_reactionPolicy.enabled && _reactionPolicy.canReact) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || (_currentChatModel()?.id ?? widget.chatId) != roomId) {
          return;
        }
        if (_reactionPolicy.enabled && _reactionPolicy.canReact) return;
        setState(() {
          _reactionPolicy = const ZenoraReactionPolicy();
        });
      });
    }
  }

  void _onReactionPolicyRevisionChanged() {
    final changedRoomId = ZenoraReactionPolicyRefresh.changedRoomId;
    final activeRoomId = _currentChatModel()?.id ?? widget.chatId;
    if (!mounted || changedRoomId == null || changedRoomId != activeRoomId) {
      return;
    }

    // Invalidate any in-flight response too; it must not overwrite the newer
    // policy snapshot loaded after the settings change.
    _reactionPolicyGeneration++;
    _reactionPolicyLoading = false;
    _reactionPolicyRetryTimer?.cancel();
    _reactionPolicyRetryAttempt = 0;
    _reactionPolicyRoomId = '';
    _reactionPolicyAttemptedRoomId = '';
    setState(() {
      _reactionPolicy = const ZenoraReactionPolicy(
        enabled: false,
        canUseAnyEmoji: false,
        canReact: false,
      );
    });
    _ensureReactionPolicyForChat(_currentChatModel());
  }

  Future<void> _loadReactionPolicy(String roomId) async {
    final chat = _currentChatModel();
    final parsedRoomId = int.tryParse(roomId) ?? 0;
    if (parsedRoomId <= 0 ||
        chat == null ||
        (chat.type != ChatType.group && chat.type != ChatType.channel) ||
        _reactionPolicyLoading ||
        _reactionPolicyRoomId == roomId) {
      return;
    }
    final requestGeneration = ++_reactionPolicyGeneration;
    _reactionPolicyLoading = true;
    try {
      final profile =
          await ZenoraApiClient.instance.fetchRoomProfile(roomId: parsedRoomId);
      if (!mounted ||
          requestGeneration != _reactionPolicyGeneration ||
          (_currentChatModel()?.id ?? widget.chatId) != roomId) {
        return;
      }
      final currentUser = ref.read(userProvider);
      final next = ZenoraReactionPolicy.fromRoomProfile(
        profile,
        currentUserId: currentUser?.id ?? '',
        isSiteAdmin: currentUser?.isAdmin == true,
      );
      _reactionPolicyRetryTimer?.cancel();
      _reactionPolicyRetryAttempt = 0;
      _reactionPolicyAttemptedRoomId = roomId;
      setState(() {
        _reactionPolicy = next;
        _reactionPolicyRoomId = roomId;
      });
    } catch (error) {
      if (requestGeneration != _reactionPolicyGeneration) return;
      debugPrint('[Zenora reactions] room policy preload failed: $error');
      // A failed attempt must not permanently poison this room's lifecycle.
      // Retry with bounded exponential backoff; the server remains
      // authoritative for every reaction write.
      if (mounted && (_currentChatModel()?.id ?? widget.chatId) == roomId) {
        _reactionPolicyAttemptedRoomId = '';
        _reactionPolicyRetryTimer?.cancel();
        final delaySeconds = (2 << _reactionPolicyRetryAttempt).clamp(2, 30).toInt();
        _reactionPolicyRetryAttempt = (_reactionPolicyRetryAttempt + 1).clamp(0, 4).toInt();
        _reactionPolicyRetryTimer = Timer(
          Duration(seconds: delaySeconds),
          () {
            if (!mounted || (_currentChatModel()?.id ?? widget.chatId) != roomId) return;
            _ensureReactionPolicyForChat(_currentChatModel());
          },
        );
      }
    } finally {
      if (requestGeneration == _reactionPolicyGeneration) {
        _reactionPolicyLoading = false;
        // If navigation changed rooms while the previous policy request was
        // still in flight, the new room's first attempt may have been skipped.
        // Re-arm the new room now rather than leaving its reactions disabled.
        if (mounted) {
          final currentRoomId = _currentChatModel()?.id ?? widget.chatId;
          if (currentRoomId.isNotEmpty &&
              currentRoomId != roomId &&
              _reactionPolicyAttemptedRoomId == currentRoomId &&
              _reactionPolicyRoomId != currentRoomId) {
            _reactionPolicyAttemptedRoomId = '';
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _ensureReactionPolicyForChat(_currentChatModel());
            });
          }
        }
      }
    }
  }

  Future<void> _onMessageReaction(
    MessageModel message,
    String emoji,
  ) async {
    if (_isRoomPreview) return;
    final roomId = _currentChatModel()?.id ?? widget.chatId;
    final messageId = int.tryParse(message.id ?? '') ?? 0;
    // A user must still be able to remove their own reaction if the room's
    // allowlist changed after that reaction was stored. New selections remain
    // subject to the latest policy snapshot and the server-side check.
    final removingExistingReaction = message.reactions.any(
      (reaction) => reaction.emoji == emoji && reaction.reacted,
    );
    if ((!_reactionPolicy.allows(emoji) && !removingExistingReaction) ||
        roomId.isEmpty ||
        messageId <= 0) {
      return;
    }
    try {
      await ref.read(chattingControllerProvider).reactToMessage(
            chatId: roomId,
            messageId: messageId,
            emoji: emoji,
          );
      if (!removingExistingReaction) {
        ZenoraReactionAnimationController.play(
          messageId: messageId,
          emoji: emoji,
          source: ZenoraReactionAnimationSource.local,
        );
      }
    } catch (error) {
      if (!mounted) return;
      final detail = error is ZenoraApiException
          ? error.message
          : error.toString();
      final messageText = switch (detail) {
        'ROOM_REACTIONS_DISABLED' => 'Reactions are disabled in this chat.',
        'REACTION_EMOJI_NOT_ALLOWED' => 'This reaction is not allowed here.',
        'FORBIDDEN' => 'You are not allowed to react to this message.',
        'MESSAGE_DELETED' || 'MESSAGE_NOT_FOUND' =>
          'This message is no longer available.',
        _ => 'Could not send reaction. Please try again.',
      };
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(messageText)));
    }
  }

  void _openReactionDetails(MessageModel message) {
    final messageId = int.tryParse(message.id ?? '') ?? 0;
    if (messageId <= 0 || !_reactionPolicy.enabled) return;
    ZenoraReactionDetailsSheet.show(
      context,
      messageId: messageId,
      identitiesHidden: _currentChatModel()?.type == ChatType.channel ||
          message.reactionIdentitiesHidden,
    );
  }

  ChatModel? _currentChatModel() {
    final roomId = widget.chatModel?.id ?? widget.chatId;
    final cached = roomId.isEmpty
        ? null
        : ref.read(chatsViewModelProvider.notifier).getChatById(roomId);
    return cached ?? widget.chatModel;
  }

  bool _supportsTyping(ChatModel? chat) =>
      !_isRoomPreview &&
      chat != null &&
      (chat.type == ChatType.private || chat.type == ChatType.group);

  void _startTypingStatusPolling(String roomId) {
    _typingStatusTimer?.cancel();
    _typingHeartbeatTimer?.cancel();
    if (!_supportsTyping(_currentChatModel())) return;
    unawaited(_refreshTypingStatus(roomId));
    _typingStatusTimer = Timer.periodic(const Duration(milliseconds: 1400), (_) {
      if (mounted) unawaited(_refreshTypingStatus(roomId));
    });
    _typingHeartbeatTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (mounted && _typingStateSent) {
        unawaited(_setTypingState(true, force: true));
      }
    });
  }

  Future<void> _refreshTypingStatus(String roomId) async {
    if (_typingStatusRequestInFlight || !mounted) return;
    if (!_supportsTyping(_currentChatModel())) {
      if (_activeTypingNames.isNotEmpty) {
        setState(() => _activeTypingNames = <String>[]);
      }
      return;
    }
    _typingStatusRequestInFlight = true;
    try {
      final payload = await ref
          .read(chattingControllerProvider)
          .fetchTypingStatus(chatId: roomId);
      if (!mounted || (widget.chatModel?.id ?? widget.chatId) != roomId) return;
      final typers = payload['typers'] is List
          ? payload['typers'] as List
          : <dynamic>[];
      final names = typers
          .whereType<Map>()
          .map((value) {
            final row = value.map((key, item) => MapEntry(key.toString(), item));
            final displayName = (row['display_name'] ?? '').toString().trim();
            final username = (row['username'] ?? '').toString().trim();
            return displayName.isNotEmpty ? displayName : username;
          })
          .where((name) => name.isNotEmpty)
          .take(3)
          .toList(growable: false);
      if (names.join('|') != _activeTypingNames.join('|')) {
        setState(() => _activeTypingNames = names);
      }
    } catch (error) {
      debugPrint('Zenora typing status refresh deferred: $error');
    } finally {
      _typingStatusRequestInFlight = false;
    }
  }

  Future<void> _setTypingState(bool isTyping, {bool force = false}) async {
    final chat = _currentChatModel();
    if (!_supportsTyping(chat)) return;
    if (!force && _typingStateSent == isTyping) return;
    final roomId = chat?.id ?? widget.chatId;
    if (roomId.isEmpty) return;
    try {
      await ref.read(chattingControllerProvider).updateTypingState(
            chatId: roomId,
            isTyping: isTyping,
          );
      _typingStateSent = isTyping;
    } catch (error) {
      debugPrint('Zenora typing update deferred: $error');
    }
  }

  void _onComposerChanged() {
    if (!mounted) return;
    _updateDraft(false);
    final hasText = _messageController.text.trim().isNotEmpty;
    _typingStopTimer?.cancel();
    if (hasText) {
      if (!_typingStateSent) unawaited(_setTypingState(true));
      _typingStopTimer = Timer(const Duration(milliseconds: 1400), () {
        unawaited(_setTypingState(false));
      });
    } else if (_typingStateSent) {
      unawaited(_setTypingState(false));
    }
  }

  void _scheduleVisibleReadReceiptSync() {
    if (_isRoomPreview || !mounted || _historyReadDebounceTimer != null) return;
    _historyReadDebounceTimer = Timer(const Duration(milliseconds: 350), () {
      _historyReadDebounceTimer = null;
      unawaited(_syncVisibleReadRange());
    });
  }

  List<int> _currentVisibleMessageIds(ChatModel chat) {
    if (!_scrollController.hasClients) return <int>[];
    final viewportObject =
        _chatMessagesListKey.currentContext?.findRenderObject();
    if (viewportObject is! RenderBox || !viewportObject.attached) {
      return <int>[];
    }
    final viewportRect =
        viewportObject.localToGlobal(Offset.zero) & viewportObject.size;
    final visibleIds = <int>[];
    final knownIds = chat.messages
        .map((message) => message.id)
        .whereType<String>()
        .toSet();

    _messageKeys.removeWhere((_, key) => key.currentContext == null);
    for (final entry in _messageKeys.entries) {
      if (!knownIds.contains(entry.key)) continue;
      final object = entry.value.currentContext?.findRenderObject();
      if (object is! RenderBox || !object.attached) continue;
      final rect = object.localToGlobal(Offset.zero) & object.size;
      if (!rect.overlaps(viewportRect)) continue;
      final id = int.tryParse(entry.key);
      if (id != null && id > 0) visibleIds.add(id);
    }
    visibleIds.sort();
    return visibleIds;
  }

  Future<void> _syncCurrentGroupReadStates(String roomId) async {
    if (_isRoomPreview || !mounted) return;
    final chat = _currentChatModel();
    if (chat == null || chat.type != ChatType.group) return;
    final visibleIds = _currentVisibleMessageIds(chat);
    await ref.read(chattingControllerProvider).syncGroupReadStates(
      chatId: roomId,
      fromMessageId: visibleIds.isEmpty ? null : visibleIds.first,
      toMessageId: visibleIds.isEmpty ? null : visibleIds.last,
    );
  }

  Future<void> _syncVisibleReadRange() async {
    if (_isRoomPreview) return;
    final chat = _currentChatModel();
    if (!mounted ||
        chat == null ||
        !supportsZenoraVisibleReadState(
          isGroup: chat.type == ChatType.group,
          isPrivate: chat.type == ChatType.private,
          isChannel: chat.type == ChatType.channel,
        ) ||
        !_scrollController.hasClients) {
      return;
    }
    final visibleIds = _currentVisibleMessageIds(chat);
    if (visibleIds.isEmpty) return;
    final fromId = visibleIds.first;
    final toId = visibleIds.last;
    final rangeKey = '$fromId:$toId';
    if (rangeKey == _lastVisibleReadRangeKey) return;

    final succeeded = await ref
        .read(chattingControllerProvider)
        .markVisibleMessagesRead(
          chatId: chat.id ?? widget.chatId,
          visibleFromId: fromId,
          visibleToId: toId,
        );
    if (succeeded && mounted) _lastVisibleReadRangeKey = rangeKey;
  }

  String _scrollPositionKey(String roomId) {
    final userId = ref.read(userProvider)?.id ?? 'anonymous';
    return 'zenora-chat-scroll:$userId:$roomId';
  }

  Future<void> _restoreSavedScrollPosition(String roomId) async {
    if (_didRestoreScrollPosition || roomId.isEmpty) return;
    try {
      final saved = Hive.box<List>('chats-box').get(_scrollPositionKey(roomId));
      final pixels = saved != null && saved.isNotEmpty
          ? (saved.first as num?)?.toDouble()
          : null;
      await WidgetsBinding.instance.endOfFrame;
      if (mounted && _scrollController.hasClients && pixels != null) {
        final position = _scrollController.position;
        _scrollController.jumpTo(pixels.clamp(0.0, position.maxScrollExtent).toDouble());
      }
    } catch (error) {
      debugPrint('Zenora chat scroll restore deferred: $error');
    } finally {
      _didRestoreScrollPosition = true;
      if (mounted) _scheduleAutoHistoryLoadCheck();
    }
  }

  void _scheduleScrollPositionSave() {
    if (_isRoomPreview ||
        !_didRestoreScrollPosition ||
        !mounted ||
        !_scrollController.hasClients) return;
    _scrollPositionSaveTimer?.cancel();
    _scrollPositionSaveTimer = Timer(const Duration(milliseconds: 300), () {
      unawaited(_saveScrollPositionNow());
    });
  }

  Future<void> _saveScrollPositionNow() async {
    if (_isRoomPreview || !_didRestoreScrollPosition || !_scrollController.hasClients) return;
    final roomId = chatModel.id ?? widget.chatId;
    if (roomId.isEmpty) return;
    try {
      await Hive.box<List>('chats-box').put(
        _scrollPositionKey(roomId),
        <double>[_scrollController.position.pixels],
      );
    } catch (error) {
      debugPrint('Zenora chat scroll position save deferred: $error');
    }
  }

  void _scheduleAutoHistoryLoadCheck() {
    if (!mounted || _autoHistoryLoadInProgress || _historyCheckScheduled) return;
    _historyCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _historyCheckScheduled = false;
      if (mounted) {
        _maybeLoadOlderNearHistoryEdge();
        _maybeLoadNewerNearHistoryEdge();
      }
    });
  }

  void _maybeLoadOlderNearHistoryEdge() {
    if (!mounted ||
        _autoHistoryLoadInProgress ||
        chatModel.nextPage == ChatModel.noMoreHistoryCursor ||
        !_scrollController.hasClients) {
      return;
    }
    final cursor = chatModel.nextPage;
    if (cursor == null || cursor.isEmpty) return;
    final position = _scrollController.position;
    if (!position.hasContentDimensions) return;

    // ChatMessagesList uses reverse:true and reverses the builder index so
    // older history is at the visual top. extentAfter is the remaining
    // scroll distance to that older edge for this reversed list.
    final distanceToOlderEdge = position.extentAfter;
    if (distanceToOlderEdge > 900) {
      // A stalled cursor may be retried after the user leaves the edge and
      // later scrolls back to it, without creating an automatic request loop.
      if (_blockedHistoryCursor == cursor) _blockedHistoryCursor = null;
      return;
    }
    if (cursor == _blockedHistoryCursor) return;
    unawaited(_loadOlderMessagesAutomatically());
  }


  void _maybeLoadNewerNearHistoryEdge() {
    if (!mounted || _autoHistoryLoadInProgress || !_scrollController.hasClients) {
      return;
    }
    final roomId = chatModel.id ?? widget.chatId;
    if (roomId.isEmpty) return;
    final controller = ref.read(chattingControllerProvider);
    if (!controller.hasMoreNewerHistory(roomId)) return;
    final cursor = controller.newerHistoryCursor(roomId);
    if (cursor == null || cursor <= 0) return;

    final position = _scrollController.position;
    if (!position.hasContentDimensions) return;

    // reverse:true places the newest edge at extentBefore == 0.
    final distanceToNewerEdge = position.extentBefore;
    if (distanceToNewerEdge > 900) {
      if (_blockedNewerHistoryCursor == cursor.toString()) {
        _blockedNewerHistoryCursor = null;
      }
      return;
    }
    if (_blockedNewerHistoryCursor == cursor.toString()) return;
    unawaited(_loadNewerMessagesAutomatically());
  }

  Future<void> _loadNewerMessagesAutomatically() async {
    if (!mounted || _autoHistoryLoadInProgress) return;
    final roomId = chatModel.id ?? widget.chatId;
    if (roomId.isEmpty) return;

    final controller = ref.read(chattingControllerProvider);
    final cursorBefore = controller.newerHistoryCursor(roomId);
    if (!controller.hasMoreNewerHistory(roomId) ||
        cursorBefore == null ||
        cursorBefore <= 0 ||
        _blockedNewerHistoryCursor == cursorBefore.toString()) {
      return;
    }

    _autoHistoryLoadInProgress = true;
    var retryScheduled = false;
    try {
      final loaded = await controller.loadNewerHistory(
        chatId: roomId,
        count: 60,
      );
      if (!mounted) return;
      if (!loaded) {
        retryScheduled = true;
        _historyRetryTimer?.cancel();
        _historyRetryTimer = Timer(const Duration(seconds: 2), () {
          if (mounted) _scheduleAutoHistoryLoadCheck();
        });
        return;
      }

      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final cursorAfter = controller.newerHistoryCursor(roomId);
      _blockedNewerHistoryCursor =
          cursorAfter == null || cursorAfter <= cursorBefore
              ? cursorBefore.toString()
              : null;
    } finally {
      _autoHistoryLoadInProgress = false;
      if (mounted && !retryScheduled) _scheduleAutoHistoryLoadCheck();
    }
  }

  Future<void> _loadOlderMessagesAutomatically({bool force = false}) async {
    if (!mounted || _autoHistoryLoadInProgress) return;
    final roomId = chatModel.id ?? widget.chatId;
    final cursor = chatModel.nextPage;
    if (roomId.isEmpty ||
        cursor == null ||
        cursor.isEmpty ||
        cursor == ChatModel.noMoreHistoryCursor ||
        (!force && cursor == _blockedHistoryCursor)) {
      return;
    }
    _autoHistoryLoadInProgress = true;
    var retryScheduled = false;
    try {
      final loaded = await ref.read(chattingControllerProvider).loadOldMsgs(
            chatId: roomId,
            pageMsgId: cursor,
          );
      if (!mounted) return;
      if (!loaded) {
        // A live sync may still be completing or the network may be
        // temporarily unavailable. Retry once the list is still near its edge.
        retryScheduled = true;
        _historyRetryTimer?.cancel();
        _historyRetryTimer = Timer(const Duration(seconds: 2), () {
          if (mounted) _scheduleAutoHistoryLoadCheck();
        });
        return;
      }
      await WidgetsBinding.instance.endOfFrame;
      final latestChat = ref
          .read(chatsViewModelProvider.notifier)
          .getChatById(roomId);
      if (latestChat?.nextPage == cursor) {
        _blockedHistoryCursor = cursor;
      } else {
        _blockedHistoryCursor = null;
      }
    } finally {
      _autoHistoryLoadInProgress = false;
      // Do not immediately spin on a failed request. The delayed retry above
      // will check the edge again after the in-flight request releases.
      if (mounted && !retryScheduled) _scheduleAutoHistoryLoadCheck();
    }
  }

  List<MessageModel> _currentSelectedMessages() {
    final roomId = chatModel.id ?? widget.chatId;
    if (roomId.isEmpty || !_messageSelection.isActive) {
      return <MessageModel>[];
    }
    final chat = ref.read(chatsViewModelProvider.notifier).getChatById(roomId) ??
        (widget.chatModel?.id == roomId ? widget.chatModel : null);
    if (chat == null) return <MessageModel>[];
    final selectedKeys = _messageSelection.keys;
    // Resolve from canonical chat history so every action receives the same
    // order, regardless of the order in which the user tapped the messages.
    // Selection is never mutated while build() is running.
    return chat.messages
        .where((message) => selectedKeys.contains(messageSelectionKey(roomId, message)))
        .toList(growable: false);
  }

  bool _canDeleteMessageForCurrentUser(MessageModel message) {
    final roomId = chatModel.id ?? widget.chatId;
    final currentChat =
        ref.read(chatsViewModelProvider.notifier).getChatById(roomId) ??
            chatModel;
    final currentUser = ref.read(userProvider);
    return canDeleteZenoraMessage(
      isOwnMessage: message.senderId == currentUser?.id,
      chatType: currentChat.type,
      isSavedMessages: currentChat.isSavedMessages,
      isSiteAdmin: currentUser?.isAdmin ?? false,
      isRoomOwner: currentChat.isOwner,
      canDeleteMessages: currentChat.canDeleteMessages,
    );
  }

  bool get _canDeleteSelectedMessages {
    final messages = _currentSelectedMessages();
    return messages.isNotEmpty &&
        messages.every(_canDeleteMessageForCurrentUser);
  }

  void _toggleMessageSelection(MessageModel message) {
    final roomId = chatModel.id ?? widget.chatId;
    final key = messageSelectionKey(roomId, message);
    if (key.isEmpty) return;
    var limitReached = false;
    setState(() {
      final wasSelected = _messageSelection.contains(key);
      final changed = _messageSelection.toggle(key);
      limitReached = !changed && !wasSelected;
      if (limitReached) return;
      if (_messageSelection.isActive) {
        replyMessage = null;
        editMessage = null;
      }
    });
    if (limitReached && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('You can select up to 50 messages.')));
    }
  }

  void _clearMessageSelection() {
    if (!_messageSelection.isActive) return;
    setState(_messageSelection.clear);
  }

  Future<void> _copySelectedMessages() async {
    final copiedText = _currentSelectedMessages()
        .map((message) => message.content?.getContent() ?? '')
        .where((value) => value.trim().isNotEmpty)
        .join('\n');
    if (copiedText.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: copiedText));
    if (mounted) showToastMessage('Messages copied');
  }

  Future<void> _forwardSelectedMessages() async {
    final messages = _currentSelectedMessages();
    if (messages.isEmpty) return;
    if (messages.any((message) => (int.tryParse(message.id ?? '') ?? 0) <= 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Wait until the selected messages finish syncing before forwarding.')),
      );
      return;
    }
    await openForwardDestination(
      context: context,
      ref: ref,
      sourceRoomId: chatModel.id ?? widget.chatId,
      messages: messages,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (_isRoomPreview) {
      if (state == AppLifecycleState.resumed) _scheduleAutoHistoryLoadCheck();
      return;
    }
    final roomId = widget.chatModel?.id ?? widget.chatId;
    if (roomId.isEmpty) return;
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(chattingControllerProvider).syncNewMessages(chatId: roomId));
      unawaited(_refreshPinnedMessages(roomId));
      _startChatMessagePolling(roomId);
      _startGroupReadStatePolling(roomId);
      _startPinnedMessagesPolling(roomId);
      _startTypingStatusPolling(roomId);
      _scheduleAutoHistoryLoadCheck();
      _scheduleVisibleReadReceiptSync();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _messageSyncTimer?.cancel();
      _messageSyncTimer = null;
      _groupReadStateTimer?.cancel();
      _groupReadStateTimer = null;
      _pinnedMessagesSyncTimer?.cancel();
      _pinnedMessagesSyncTimer = null;
      _typingStatusTimer?.cancel();
      _typingStatusTimer = null;
      _typingHeartbeatTimer?.cancel();
      _typingHeartbeatTimer = null;
      _typingStopTimer?.cancel();
      _typingStopTimer = null;
      unawaited(_setTypingState(false, force: true));
      _historyReadDebounceTimer?.cancel();
      _historyReadDebounceTimer = null;
      unawaited(_saveScrollPositionNow());
    }
  }

  @override
  void dispose() {
    ZenoraReactionPolicyRefresh.revision.removeListener(
      _onReactionPolicyRevisionChanged,
    );
    _reactionPolicyGeneration++;
    _reactionPolicyRetryTimer?.cancel();
    _messageSyncTimer?.cancel();
    _messageSyncTimer = null;
    _groupReadStateTimer?.cancel();
    _groupReadStateTimer = null;
    _pinnedMessagesSyncTimer?.cancel();
    _pinnedMessagesSyncTimer = null;
    _pinnedHighlightTimer?.cancel();
    _pinnedHighlightTimer = null;
    _notificationStatusTimer?.cancel();
    _notificationStatusTimer = null;
    _reactionNotificationHighlightTimer?.cancel();
    _reactionNotificationHighlightTimer = null;
    _historyReadDebounceTimer?.cancel();
    _scrollPositionSaveTimer?.cancel();
    _historyRetryTimer?.cancel();
    if (_isRoomPreview) {
      ref.read(chattingControllerProvider)
          .closePublicRoomPreview(widget.chatModel?.id ?? widget.chatId);
    } else {
      unawaited(_saveScrollPositionNow());
    }
    _typingStatusTimer?.cancel();
    _typingStopTimer?.cancel();
    _typingHeartbeatTimer?.cancel();
    unawaited(_setTypingState(false, force: true));
    _chatSearchDebounce?.cancel();
    _chatSearchCancelToken?.cancel('Chat screen disposed.');
    _messageController.dispose();
    _chatSearchController.dispose();
    _scrollController.dispose();
    _audioRecorderService.dispose();
    _recordingOverlayController.dispose();
    SystemChannels.textInput.invokeMethod('TextInput.hide');
    WidgetsBinding.instance.removeObserver(this); // Remove the observer

    super.dispose();
  }

  void _updateDraft(bool saveLocal) {
    if (_isRoomPreview || !mounted) return;
    final currentDraft = _messageController.text;
    ref
        .read(chattingControllerProvider)
        .updateDraft(chatModel, currentDraft, saveLocal);
  }

  void _updateChatMessages(List<MessageModel> messages) async {
    setState(() {
      chatContent = _generateChatContentWithDateLabels(messages);
    });
  }

  List<dynamic> _generateChatContentWithDateLabels(
      List<MessageModel> messages) {
    // rooms.php supplies compact previews, not authoritative message history.
    // Keep them available to the chat list, but render them only after the
    // corresponding messages_fetch.php row hydrates system/reply/sender metadata.
    final visibleMessages = messages
        .where((message) => !message.isPreviewOnly)
        .toList(growable: false);
    final List<dynamic> chatContent = [];
    for (int i = 0; i < visibleMessages.length; i++) {
      if (i == 0 ||
          !isSameDay(visibleMessages[i - 1].timestamp, visibleMessages[i].timestamp)) {
        chatContent.add(DateLabelWidget(
            label: DateFormat('MMMM d').format(visibleMessages[i].timestamp)));
      }
      chatContent.add(visibleMessages[i]);
    }
    return chatContent;
  }

  bool isSameDay(DateTime date1, DateTime date2) {
    return date1.year == date2.year &&
        date1.month == date2.month &&
        date1.day == date2.day;
  }

  // Called when the keyboard visibility changes
  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (_scrollController.hasClients && _isAtBottom()) {
      // When the keyboard is shown and the user is at the bottom, scroll to the bottom
      // _scrollToBottom();
    }
  }

  // Check if the user is already at the bottom of the scroll view
  bool _isAtBottom() {
    if (_scrollController.position.pixels ==
        _scrollController.position.maxScrollExtent) {
      return true;
    }
    return false;
  }

  void _scrollToTimeStamp(DateTime date) {
    final DateTime timestamp = DateTime(date.year, date.month, date.day);
    final int index = chatContent.indexWhere((element) {
      if (element is MessageModel) {
        return element.timestamp.isAfter(timestamp);
      }
      return false;
    });
    if (index != -1) {
      _scrollController.jumpTo(index * 20.0);
    }
  }

  // Scroll the chat view to the bottom
  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  //TODO: Implement the sendMsg method with another types of messages
  Future<void> _sendMessage({
    required WidgetRef ref,
    required String contentType,
    String? fileName,
    String? caption,
    String? filePath,
    bool? getRecordingPath,
    bool isMusic = false,
    int? durationSeconds,
    String? thumbnailPath,
    String? title,
    String? artist,
    String? album,
    String? mime,
    int? sizeBytes,
    String? artworkPath,
    bool? clearReplyAfterSend,
  }) async {
    if (_isRoomPreview) return;
    if (contentType.trim().toLowerCase() == 'text' &&
        !hasSendableComposerText(_messageController.text)) {
      return;
    }

    // Snapshot the selected reply before any asynchronous work. A reply to a
    // locally pending message has no durable server ID yet and must not silently
    // degrade into a normal message.
    final selectedReply = replyMessage;
    final replyToMessageId = selectedReply?.id;
    if (selectedReply != null &&
        (int.tryParse(replyToMessageId ?? '') ?? 0) <= 0) {
      showToastMessage('Wait until the selected message finishes sending before replying.');
      return;
    }

    if (contentType.trim().toLowerCase() == 'file') {
      if (filePath == null || filePath.trim().isEmpty) {
        showToastMessage('Media file is missing');
        return;
      }
      final sent = await ref.read(chattingControllerProvider).sendDocumentMessage(
        chatId: chatModel.id ?? '',
        filePath: filePath,
        fileName: fileName,
        caption: caption ?? _messageController.text,
        replyToMessageId: replyToMessageId,
      );
      if (!sent) {
        showToastMessage('Failed to send file');
        return;
      }
      _messageController.clear();
      _updateDraft(true);
      if (clearReplyAfterSend != false) _unreferenceMessages();
      return;
    }
    // Still photos use Zenora's authenticated chunk API and idempotent photo message path.
    // Animated GIFs are classified separately by the existing media picker and do not enter here.
    if (contentType.trim().toLowerCase() == 'image') {
      if (filePath == null || filePath.trim().isEmpty) {
        showToastMessage("Media file is missing");
        return;
      }
      final sent = await ref.read(chattingControllerProvider).sendPhotoMessage(
        chatId: chatModel.id ?? '',
        filePath: filePath,
        fileName: fileName,
        caption: caption ?? _messageController.text,
        replyToMessageId: replyToMessageId,
      );
      if (!sent) {
        showToastMessage("Failed to send photo. The pending send can be retried after reconnecting.");
        return;
      }
      _messageController.clear();
      _updateDraft(true);
      if (clearReplyAfterSend != false) _unreferenceMessages();
      return;
    }


    if (contentType.trim().toLowerCase() == 'video') {
      if (filePath == null || filePath.trim().isEmpty) {
        showToastMessage("Media file is missing");
        return;
      }
      final sent = await ref.read(chattingControllerProvider).sendVideoMessage(
        chatId: chatModel.id ?? '',
        filePath: filePath,
        fileName: fileName,
        caption: caption ?? _messageController.text,
        durationSeconds: durationSeconds ?? 0,
        replyToMessageId: replyToMessageId,
      );
      if (!sent) {
        showToastMessage("Failed to send video. The pending send can be retried after reconnecting.");
        return;
      }
      _messageController.clear();
      _updateDraft(true);
      if (clearReplyAfterSend != false) _unreferenceMessages();
      return;
    }

    // Route voice recordings through the authenticated Zenora chunk API.
    // The existing recorder, composer, and audio message bubble remain unchanged.
    if (contentType.trim().toLowerCase() == 'audio') {
      if (filePath == null || filePath.trim().isEmpty) {
        showToastMessage("Media file is missing");
        return;
      }
      final path = filePath.trim();
      final voiceContent = AudioContent(
        filePath: path,
        fileName: (fileName ?? '').trim().isNotEmpty
            ? fileName!.trim()
            : path.split('/').last,
        duration: durationSeconds != null && durationSeconds > 0
            ? durationSeconds
            : null,
        isMusic: isMusic,
        title: title,
        artist: artist,
        album: album,
        artworkPath: artworkPath,
        mime: mime,
        sizeBytes: sizeBytes,
      );
      final beforeLocalIds = <String>{};
      final beforeChat = ref
          .read(chatsViewModelProvider.notifier)
          .getChatById(chatModel.id ?? '');
      if (beforeChat != null) {
        beforeLocalIds.addAll(
          beforeChat.messages.map((message) => message.localId),
        );
      }

      await ref.read(chattingControllerProvider).sendMsg(
            content: voiceContent,
            msgType: MessageType.normal,
            contentType: MessageContentType.audio,
            chatType: ChatType.private,
            chatModel: chatModel,
            parentMessgeId: replyToMessageId,
            encryptionKey: chatModel.encryptionKey,
            initializationVector: chatModel.initializationVector,
          );

      final latestChat = ref
          .read(chatsViewModelProvider.notifier)
          .getChatById(chatModel.id ?? '');
      MessageModel? sentVoice;
      for (final candidate in latestChat?.messages ?? <MessageModel>[]) {
        if (!beforeLocalIds.contains(candidate.localId) &&
            candidate.content is AudioContent &&
            (candidate.content as AudioContent).filePath == path) {
          sentVoice = candidate;
          break;
        }
      }
      final voiceSucceeded = sentVoice != null &&
          sentVoice.id != null &&
          !(sentVoice.content as AudioContent).uploadFailed;
      if (!voiceSucceeded) {
        // Keep the Reply target selected while the failed voice remains
        // retryable from its optimistic bubble.
        return;
      }

      _messageController.clear();
      _updateDraft(true);
      if (clearReplyAfterSend != false) _unreferenceMessages();
      return;
    }

    // Video notes use the dedicated Zenora upload_chunk.php + message_send.php
    // path. Ordinary videos continue through their existing Telware widget and
    // legacy message path; no composer UI is changed here.
    if (contentType.trim().toLowerCase() == 'video_note') {
      if (filePath == null || filePath.trim().isEmpty) {
        showToastMessage("Media file is missing");
        return;
      }
      final sent = await ref.read(chattingControllerProvider).sendVideoNote(
            chatId: chatModel.id ?? '',
            filePath: filePath,
            fileName: fileName,
            caption: caption ?? _messageController.text,
            durationSeconds: durationSeconds ?? 0,
            thumbnailPath: thumbnailPath,
            replyToMessageId: replyToMessageId,
          );
      if (!sent) {
        showToastMessage("Failed to send video note");
        return;
      }
      _messageController.clear();
      _updateDraft(true);
      if (clearReplyAfterSend != false) _unreferenceMessages();
      return;
    }

    MessageContentType messageContentType =
        MessageContentType.getType(contentType);
    MessageContent content;
    bool needUploadMedia = contentType != 'text';
    String? mediaUrl;
    String messageText = _messageController.text;
    // Upload the media file before sending the message
    if (needUploadMedia) {
      if (filePath != null) {
        if (UPLOAD_MEDIA) {
          mediaUrl = await ref
              .read(chattingControllerProvider)
              .uploadMedia(filePath, contentType);
          if (mediaUrl == null) {
            showToastMessage("Failed to upload media file");
            return;
          }
        }
      } else {
        showToastMessage("Media file is missing");
        return;
      }
    }

    if (mediaUrl != null || (!UPLOAD_MEDIA && needUploadMedia)) {
      messageText = caption ?? '';
      if (isMusic == false && contentType == 'audio') {
        UserModel me = ref.read(userProvider)!;
        String displayName =
            (me.screenFirstName.isEmpty) && (me.screenLastName.isEmpty)
                ? me.username
                : '${me.screenFirstName} ${me.screenLastName}'.trim();
        fileName = '$displayName ➜ ${chatModel.title}';
      }
    }

    content = createMessageContent(
      contentType: messageContentType,
      filePath: filePath,
      fileName: fileName,
      mediaUrl: mediaUrl,
      isMusic: isMusic,
      text: messageText,
    );
    // TODO : Handle media attribute in the request of sending a message
    MessageModel newMessage = MessageModel(
      senderId: ref.read(userProvider)!.id!,
      messageContentType: messageContentType,
      content: content,
      timestamp: DateTime.now(),
      messageType: MessageType.normal,
      userStates: {},
      parentMessage: replyToMessageId,
    );
    _messageController.clear();
    _updateDraft(true);
    ref.read(chattingControllerProvider).sendMsg(
          content: newMessage.content!,
          msgType: newMessage.messageType,
          contentType: newMessage.messageContentType,
          chatType: ChatType.private,
          chatModel: chatModel,
          parentMessgeId: replyToMessageId,

          encryptionKey: chatModel.encryptionKey,
          initializationVector: chatModel.initializationVector,
        );
    if (clearReplyAfterSend != false) _unreferenceMessages();
  }


  Future<bool> _sendSavedGifMessage(GifItem gif) async {
    if (_isRoomPreview || editMessage != null || !chatModel.canSendMessages) {
      return false;
    }
    final sent = await ref.read(chattingControllerProvider).sendSavedGifMessage(
      chatId: chatModel.id ?? widget.chatId,
      uploadId: gif.uploadId,
      filePath: gif.filePath.trim().isNotEmpty ? gif.filePath : null,
      mediaUrl: gif.url,
      downloadUrl: gif.downloadUrl,
      thumbnailUrl: gif.previewUrl,
      fileName: gif.name,
      mime: gif.mime,
      gifWidth: gif.width,
      gifHeight: gif.height,
      sizeBytes: gif.sizeBytes,
      duration: gif.duration,
      replyToMessageId: replyMessage?.id,
    );
    if (!sent) {
      showToastMessage('Failed to send GIF');
      return false;
    }
    _unreferenceMessages();
    return true;
  }

  Future<bool> _sendVideoAsGif({
    required String filePath,
    required String fileName,
    required int durationSeconds,
    required WidgetRef ref,
    String? caption,
  }) async {
    if (_isRoomPreview || editMessage != null || !chatModel.canSendMessages) {
      return false;
    }
    final sent = await ref.read(chattingControllerProvider).sendVideoAsGifMessage(
      chatId: chatModel.id ?? widget.chatId,
      filePath: filePath,
      fileName: fileName,
      durationSeconds: durationSeconds,
      caption: caption ?? '',
      replyToMessageId: replyMessage?.id,
    );
    if (!sent) {
      showToastMessage('Failed to send GIF');
      return false;
    }
    _messageController.clear();
    _updateDraft(true);
    _unreferenceMessages();
    return true;
  }

  Future<bool> _sendStickerMessage(String stickerName) async {
    if (_isRoomPreview || editMessage != null || !chatModel.canSendMessages) {
      return false;
    }
    final sent = await ref.read(chattingControllerProvider).sendStickerMessage(
      chatId: chatModel.id ?? widget.chatId,
      stickerName: stickerName,
      replyToMessageId: replyMessage?.id,
    );
    if (!sent) {
      showToastMessage('Failed to send sticker');
      return false;
    }
    if (mounted && replyMessage != null) {
      setState(() => replyMessage = null);
    }
    _unreferenceMessages();
    return true;
  }


  Future<void> _sendGreetingStickerMessage(String assetPath) async {
    if (_greetingStickerSending ||
        _isRoomPreview ||
        isSearching ||
        editMessage != null ||
        !chatModel.canSendMessages ||
        !isSendableZenoraGreetingStickerAsset(assetPath)) {
      return;
    }

    setState(() => _greetingStickerSending = true);
    try {
      final sent = await ref.read(chattingControllerProvider)
          .sendGreetingStickerMessage(
        chatId: chatModel.id ?? widget.chatId,
        assetPath: assetPath,
        replyToMessageId: replyMessage?.id,
      );
      if (!mounted) return;
      if (!sent) {
        showToastMessage('Failed to send sticker');
        return;
      }
      _unreferenceMessages();
    } catch (error) {
      debugPrint('Zenora greeting sticker send failed: $error');
      if (mounted) showToastMessage('Failed to send sticker');
    } finally {
      if (mounted) setState(() => _greetingStickerSending = false);
    }
  }

  Future<void> _sendPhotoAlbum({
    required List<String> filePaths,
    required List<int> durationsSeconds,
    required WidgetRef ref,
    String? caption,
  }) async {
    if (_isRoomPreview) return;
    final sent = await ref.read(chattingControllerProvider).sendPhotoAlbum(
      chatId: chatModel.id ?? '',
      filePaths: filePaths,
      caption: caption ?? _messageController.text,
      replyToMessageId: replyMessage?.id,
      durationsSeconds: durationsSeconds,
    );
    if (!sent) {
      showToastMessage("Failed to send photo album");
      return;
    }
    _messageController.clear();
    _updateDraft(true);
    _unreferenceMessages();
  }

  Future<void> _editMessage() async {
    final selectedMessage = editMessage;
    final messageId = selectedMessage?.id;
    final roomId = chatModel.id ?? widget.chatId;
    final updatedText = _messageController.text;
    if (selectedMessage == null ||
        (int.tryParse(messageId ?? '') ?? 0) <= 0 ||
        roomId.isEmpty ||
        !hasSendableComposerText(updatedText)) {
      if (selectedMessage != null &&
          (int.tryParse(messageId ?? '') ?? 0) <= 0) {
        showToastMessage('Wait until the message finishes sending before editing.');
      }
      return;
    }

    try {
      await ref.read(chattingControllerProvider).editMsg(
            messageId!,
            roomId,
            updatedText,
            chatType: ChatType.private,
            encryptionKey: widget.chatModel?.encryptionKey,
            initializationVector: widget.chatModel?.initializationVector,
          );
      if (!mounted) return;
      if (editMessage?.id == messageId) _unreferenceMessages();
      _messageController.clear();
      _updateDraft(true);
    } catch (error, stackTrace) {
      debugPrint('[Zenora composer] edit failed: $error\n$stackTrace');
      if (mounted) showToastMessage('Could not edit message. Please try again.');
    }
  }

  void _setChatMute(bool mute, DateTime? muteUntil) async {
    if (!mute) {
      ref.read(chattingControllerProvider).unmuteChat(chatModel).then((_) {
        debugPrint('Unmuted until: $muteUntil, chat: $chatModel');
        setState(() {
          _isMuted = false;
        });
      });
    } else {
      ref
          .read(chattingControllerProvider)
          .muteChat(chatModel, muteUntil)
          .then((_) {
        debugPrint('Muted until: $muteUntil, chat: $chatModel');
        setState(() {
          _isMuted = true;
        });
      });
    }
  }

  void _unreferenceMessages() {
    setState(() {
      replyMessage = null;
      editMessage = null;
    });
  }

  void _searchForText(String _) {
    _scheduleChatSearch(immediate: true);
  }

  void _scheduleChatSearch({bool immediate = false}) {
    _chatSearchDebounce?.cancel();
    _chatSearchCancelToken?.cancel('Search query changed.');
    final requestId = ++_chatSearchRequestSequence;
    final query = _chatSearchController.text.trim();
    final hasSearchInput = query.isNotEmpty || _hasActiveChatSearchFilters;

    if (!hasSearchInput) {
      if (!mounted) return;
      setState(() {
        _chatSearchResults = <MessageModel>[];
        _chatSearchNextCursor = null;
        _chatSearchHasMore = false;
        _chatSearchError = null;
        _chatSearchLoading = false;
        _numberOfMatches = 0;
        _currentMatch = 0;
        _currentMatchIndex = 0;
        _messageMatches.clear();
      });
      return;
    }

    if (isShowAsList) {
      setState(() => isShowAsList = false);
    }
    if (immediate) {
      unawaited(_runChatSearch(requestId: requestId, query: query));
    } else {
      _chatSearchDebounce = Timer(
        const Duration(milliseconds: 260),
        () => unawaited(_runChatSearch(requestId: requestId, query: query)),
      );
    }
  }

  Future<void> _runChatSearch({
    required int requestId,
    required String query,
  }) async {
    if (!mounted || requestId != _chatSearchRequestSequence) return;
    final roomId = int.tryParse(chatModel.id ?? widget.chatId) ?? 0;
    if (roomId <= 0) {
      if (mounted && requestId == _chatSearchRequestSequence) {
        setState(() {
          _chatSearchLoading = false;
          _chatSearchError = 'This chat cannot be searched yet.';
          _chatSearchResults = <MessageModel>[];
          _numberOfMatches = 0;
        });
      }
      return;
    }

    final cancelToken = CancelToken();
    _chatSearchCancelToken = cancelToken;
    setState(() {
      _chatSearchLoading = true;
      _chatSearchError = null;
      _chatSearchResults = <MessageModel>[];
      _chatSearchNextCursor = null;
      _chatSearchHasMore = false;
      _numberOfMatches = 0;
      _currentMatch = 0;
      _currentMatchIndex = 0;
      _messageMatches.clear();
    });

    try {
      final page = await ref.read(homeRemoteRepositoryProvider).searchRoomMessages(
            roomId: roomId,
            query: query,
            scope: _chatSearchScope,
            senderId: _chatSearchSenderId,
            dateFrom: _chatSearchDateFrom,
            dateTo: _chatSearchDateTo,
            cancelToken: cancelToken,
          );
      if (!mounted ||
          requestId != _chatSearchRequestSequence ||
          cancelToken.isCancelled) {
        return;
      }
      setState(() {
        _chatSearchResults = page.messages;
        _chatSearchNextCursor = page.nextCursor;
        _chatSearchHasMore = page.hasMore;
        _numberOfMatches = page.totalCount;
        _currentMatchIndex = 0;
        _currentMatch = page.messages.isEmpty ? 0 : 1;
        _chatSearchLoading = false;
      });
      if (page.messages.isNotEmpty) {
        await _openChatSearchResult(
          page.messages.first,
          index: 0,
          requestId: requestId,
        );
      }
    } on DioException catch (error) {
      if (CancelToken.isCancel(error) ||
          requestId != _chatSearchRequestSequence ||
          !mounted) {
        return;
      }
      setState(() {
        _chatSearchLoading = false;
        _chatSearchError = 'Search failed. Check your connection and try again.';
      });
    } catch (error) {
      if (!mounted || requestId != _chatSearchRequestSequence) return;
      debugPrint('Zenora in-chat search failed: $error');
      setState(() {
        _chatSearchLoading = false;
        _chatSearchError = 'Search failed. Check your connection and try again.';
      });
    }
  }

  Future<void> _loadMoreChatSearchResults() async {
    final cursor = _chatSearchNextCursor;
    final roomId = int.tryParse(chatModel.id ?? widget.chatId) ?? 0;
    if (_chatSearchLoading ||
        !_chatSearchHasMore ||
        cursor == null ||
        cursor.isEmpty ||
        roomId <= 0) {
      return;
    }

    final requestId = _chatSearchRequestSequence;
    final cancelToken = CancelToken();
    _chatSearchCancelToken?.cancel('Loading the next search page.');
    _chatSearchCancelToken = cancelToken;
    setState(() {
      _chatSearchLoading = true;
      _chatSearchError = null;
    });
    try {
      final page = await ref.read(homeRemoteRepositoryProvider).searchRoomMessages(
            roomId: roomId,
            query: _chatSearchController.text.trim(),
            scope: _chatSearchScope,
            senderId: _chatSearchSenderId,
            dateFrom: _chatSearchDateFrom,
            dateTo: _chatSearchDateTo,
            cursor: cursor,
            cancelToken: cancelToken,
          );
      if (!mounted ||
          requestId != _chatSearchRequestSequence ||
          cancelToken.isCancelled) {
        return;
      }
      final knownIds = _chatSearchResults
          .map((message) => message.id)
          .whereType<String>()
          .toSet();
      final incoming = page.messages
          .where((message) =>
              message.id != null && knownIds.add(message.id!))
          .toList(growable: false);
      final cursorAdvanced = page.nextCursor != null &&
          page.nextCursor!.isNotEmpty &&
          page.nextCursor != cursor;
      setState(() {
        _chatSearchResults = <MessageModel>[
          ..._chatSearchResults,
          ...incoming,
        ];
        _numberOfMatches = page.totalCount;
        _chatSearchNextCursor = page.nextCursor;
        _chatSearchHasMore = page.hasMore && cursorAdvanced;
        _chatSearchLoading = false;
      });
    } on DioException catch (error) {
      if (CancelToken.isCancel(error) ||
          requestId != _chatSearchRequestSequence ||
          !mounted) {
        return;
      }
      setState(() {
        _chatSearchLoading = false;
        _chatSearchError = 'Could not load more search results.';
      });
    } catch (error) {
      if (!mounted || requestId != _chatSearchRequestSequence) return;
      debugPrint('Zenora in-chat search pagination failed: $error');
      setState(() {
        _chatSearchLoading = false;
        _chatSearchError = 'Could not load more search results.';
      });
    }
  }

  Future<void> _openChatSearchResult(
    MessageModel message, {
    required int index,
    int? requestId,
  }) async {
    final messageId = message.id ?? '';
    if (messageId.isEmpty ||
        !mounted ||
        (requestId != null && requestId != _chatSearchRequestSequence)) {
      return;
    }
    setState(() {
      isShowAsList = false;
      _currentMatchIndex = index;
      _currentMatch = index + 1;
    });
    await _jumpToPinnedMessageId(
      messageId,
      forceAroundFetch: true,
      preserveSearch: true,
    );
    if (!mounted ||
        (requestId != null && requestId != _chatSearchRequestSequence)) {
      return;
    }
    _rebuildChatSearchHighlights();
  }

  void _rebuildChatSearchHighlights() {
    final query = _chatSearchController.text.trim();
    final matches = <int, List<MapEntry<int, int>>>{};
    if (query.isNotEmpty) {
      for (var index = 0; index < chatContent.length; index++) {
        final item = chatContent[index];
        if (item is! MessageModel) continue;
        final messageText = item.content?.getContent() ?? '';
        if (messageText.isEmpty) continue;
        final messageMatches = kmp(messageText, query);
        if (messageMatches.isNotEmpty) matches[index] = messageMatches;
      }
    }
    if (mounted) setState(() => _messageMatches = matches);
  }

  Future<void> _navigateChatSearchMatches(int direction) async {
    if (_chatSearchResults.isEmpty) return;
    var targetIndex = _currentMatchIndex + direction;
    if (targetIndex < 0) return;
    if (targetIndex >= _chatSearchResults.length && direction > 0) {
      final previousLength = _chatSearchResults.length;
      await _loadMoreChatSearchResults();
      if (!mounted || _chatSearchResults.length <= previousLength) return;
      targetIndex = previousLength;
    }
    if (targetIndex < 0 || targetIndex >= _chatSearchResults.length) return;
    await _openChatSearchResult(
      _chatSearchResults[targetIndex],
      index: targetIndex,
    );
  }

  void _scrollToPrevMatch() {
    unawaited(_navigateChatSearchMatches(-1));
  }

  void _scrollToNextMatch() {
    unawaited(_navigateChatSearchMatches(1));
  }

  void _enableSearching() {
    _chatSearchDebounce?.cancel();
    _chatSearchCancelToken?.cancel('A new chat search was opened.');
    _chatSearchRequestSequence++;
    _chatSearchController.clear();
    setState(() {
      isSearching = true;
      isShowAsList = false;
      _chatSearchResults = <MessageModel>[];
      _chatSearchNextCursor = null;
      _chatSearchHasMore = false;
      _chatSearchError = null;
      _chatSearchLoading = false;
      _chatSearchScope = 'messages';
      _chatSearchSenderId = null;
      _chatSearchDateFrom = null;
      _chatSearchDateTo = null;
      _numberOfMatches = 0;
      _currentMatch = 0;
      _currentMatchIndex = 0;
      _messageMatches.clear();
    });
  }

  void _closeChatSearch() {
    _chatSearchDebounce?.cancel();
    _chatSearchCancelToken?.cancel('Chat search closed.');
    _chatSearchRequestSequence++;
    if (!mounted) return;
    setState(() {
      isSearching = false;
      isShowAsList = false;
      _chatSearchResults = <MessageModel>[];
      _chatSearchNextCursor = null;
      _chatSearchHasMore = false;
      _chatSearchError = null;
      _chatSearchLoading = false;
      _chatSearchScope = 'messages';
      _chatSearchSenderId = null;
      _chatSearchDateFrom = null;
      _chatSearchDateTo = null;
      _numberOfMatches = 0;
      _currentMatch = 0;
      _currentMatchIndex = 0;
      _messageMatches.clear();
      _chatSearchController.clear();
    });
  }

  void _toggleSearchDisplay() {
    setState(() => isShowAsList = !isShowAsList);
  }

  String _chatSearchSenderLabel(MessageModel message) {
    final displayName = message.searchSenderDisplayName?.trim() ?? '';
    if (displayName.isNotEmpty) return displayName;
    final username = message.searchSenderUsername?.trim() ?? '';
    if (username.isNotEmpty) return '@$username';
    return 'User ${message.senderId}';
  }

  String _chatSearchPreview(MessageModel message) {
    final text = message.content?.getContent().trim() ?? '';
    if (text.isNotEmpty) return text;
    final kind = message.messageContentType.name.replaceAll('_', ' ').trim();
    if (kind.isEmpty) return 'Message';
    return '${kind[0].toUpperCase()}${kind.substring(1)}';
  }

  Widget _buildChatSearchResultsList() {
    if (_chatSearchLoading && _chatSearchResults.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_chatSearchResults.isEmpty) {
      final message = _chatSearchError ??
          (_chatSearchController.text.trim().isEmpty && !_hasActiveChatSearchFilters
              ? 'Search messages in this chat'
              : 'No results found.');
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _chatSearchError == null ? Icons.search_off_rounded : Icons.error_outline,
                size: 38,
                color: ZenoraThemeColors.of(context).composerSecondaryText,
              ),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(color: ZenoraThemeColors.of(context).composerSecondaryText),
              ),
            ],
          ),
        ),
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.pixels >=
            notification.metrics.maxScrollExtent - 260) {
          unawaited(_loadMoreChatSearchResults());
        }
        return false;
      },
      child: ListView.builder(
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top +
              kToolbarHeight +
              _chatTopChromeHeight +
              8,
          bottom: _chatBottomChromeHeight + 8,
        ),
        itemCount: _chatSearchResults.length +
            ((_chatSearchHasMore || _chatSearchLoading) ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= _chatSearchResults.length) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Center(
                child: _chatSearchLoading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : TextButton(
                        onPressed: _loadMoreChatSearchResults,
                        child: Text('Load older results'),
                      ),
              ),
            );
          }
          final message = _chatSearchResults[index];
          final avatarUrl = message.searchSenderAvatarUrl?.trim() ?? '';
          return ListTile(
            key: ValueKey('chat-search-result-${message.id ?? index}'),
            selected: index == _currentMatchIndex,
            selectedTileColor: ZenoraThemeColors.of(context).composerSurface,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
            leading: SizedBox(
              width: 40,
              height: 40,
              child: _buildChatSearchResultAvatar(message),
            ),
            title: Text(
              _chatSearchSenderLabel(message),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              _chatSearchPreview(message),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Text(
              DateFormat('MMM d').format(message.timestamp),
              style: TextStyle(
                color: ZenoraThemeColors.of(context).composerSecondaryText,
                fontSize: 11,
              ),
            ),
            onTap: () => _openChatSearchResult(message, index: index),
          );
        },
      ),
    );
  }

  Widget _buildChatSearchResultAvatar(MessageModel message) {
    final avatarUrl = message.searchSenderAvatarUrl?.trim() ?? '';
    final senderId = message.senderId.trim();
    final senderName = _chatSearchSenderLabel(message);
    Widget fallback() => AvatarGenerator(
          name: senderName,
          backgroundColor: ZenoraAvatarAccent.forUserId(senderId),
          size: 40,
        );

    if (avatarUrl.isEmpty) return fallback();
    return FutureBuilder<Uint8List?>(
      future: ZenoraApiClient.instance.downloadAvatarBytes(avatarUrl),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) return fallback();
        return ClipOval(
          child: Image.memory(
            bytes,
            width: 40,
            height: 40,
            fit: BoxFit.cover,
          ),
        );
      },
    );
  }

  Future<void> _loadChatSearchSenders() async {
    if (_chatSearchSendersLoaded) return;
    final roomId = int.tryParse(chatModel.id ?? widget.chatId) ?? 0;
    if (roomId <= 0) return;
    try {
      final senders = await ref
          .read(homeRemoteRepositoryProvider)
          .fetchRoomSearchSenders(roomId);
      if (!mounted) return;
      setState(() {
        _chatSearchSenders = senders;
        _chatSearchSendersLoaded = true;
      });
    } catch (error) {
      debugPrint('Zenora chat search sender directory failed: $error');
    }
  }

  Future<void> _openChatSearchFilters() async {
    await _loadChatSearchSenders();
    if (!mounted) return;

    var scope = _chatSearchScope;
    int? senderId = _chatSearchSenderId;
    DateTime? dateFrom = _chatSearchDateFrom;
    DateTime? dateTo = _chatSearchDateTo;
    String? validationError;

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, updateDialog) => AlertDialog(
          backgroundColor: ZenoraThemeColors.of(context).composerSurface,
          title: Text('Search filters'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  value: scope,
                  decoration: InputDecoration(labelText: 'Content type'),
                  items: const <DropdownMenuItem<String>>[
                    DropdownMenuItem(value: 'messages', child: Text('Messages')),
                    DropdownMenuItem(value: 'media', child: Text('Photos and Videos')),
                    DropdownMenuItem(value: 'links', child: Text('Links')),
                    DropdownMenuItem(value: 'files', child: Text('Files')),
                    DropdownMenuItem(value: 'music', child: Text('Music')),
                    DropdownMenuItem(value: 'voice', child: Text('Voice Messages')),
                  ],
                  onChanged: (value) => updateDialog(() {
                    scope = value ?? 'messages';
                  }),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int?>(
                  value: senderId,
                  decoration: InputDecoration(labelText: 'Sender'),
                  items: <DropdownMenuItem<int?>>[
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('Any sender'),
                    ),
                    ..._chatSearchSenders.map((sender) {
                      final id = int.tryParse(
                        (sender['user_id'] ?? '').toString(),
                      );
                      final displayName =
                          (sender['display_name'] ?? 'User').toString();
                      final username = (sender['username'] ?? '').toString();
                      return DropdownMenuItem<int?>(
                        value: id,
                        child: Text(
                          username.isEmpty
                              ? displayName
                              : '$displayName (@$username)',
                          overflow: TextOverflow.ellipsis,
                        ),
                      );
                    }).where((item) => item.value != null),
                  ],
                  onChanged: (value) => updateDialog(() {
                    senderId = value;
                  }),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextButton.icon(
                        icon: Icon(Icons.calendar_today, size: 16),
                        label: Text(
                          dateFrom == null
                              ? 'From date'
                              : DateFormat('MMM d, yyyy').format(dateFrom!),
                        ),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: dateFrom ?? DateTime.now(),
                            firstDate: DateTime(2000),
                            lastDate: DateTime.now(),
                          );
                          if (picked != null) {
                            updateDialog(() {
                              dateFrom = DateTime(picked.year, picked.month, picked.day);
                              validationError = null;
                            });
                          }
                        },
                      ),
                    ),
                    Expanded(
                      child: TextButton.icon(
                        icon: Icon(Icons.calendar_today, size: 16),
                        label: Text(
                          dateTo == null
                              ? 'To date'
                              : DateFormat('MMM d, yyyy').format(dateTo!),
                        ),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: dateTo ?? DateTime.now(),
                            firstDate: DateTime(2000),
                            lastDate: DateTime.now(),
                          );
                          if (picked != null) {
                            updateDialog(() {
                              dateTo = DateTime(picked.year, picked.month, picked.day);
                              validationError = null;
                            });
                          }
                        },
                      ),
                    ),
                  ],
                ),
                if (validationError != null)
                  Text(
                    validationError!,
                    style: TextStyle(color: ZenoraThemeColors.of(context).error, fontSize: 12),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(
                dialogContext,
                <String, dynamic>{'clear': true},
              ),
              child: Text('Clear'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                if (dateFrom != null &&
                    dateTo != null &&
                    dateFrom!.isAfter(dateTo!)) {
                  updateDialog(() {
                    validationError = 'The start date must be before the end date.';
                  });
                  return;
                }
                Navigator.pop(
                  dialogContext,
                  <String, dynamic>{
                    'scope': scope,
                    'sender_id': senderId,
                    'date_from': dateFrom,
                    'date_to': dateTo,
                  },
                );
              },
              child: Text('Apply'),
            ),
          ],
        ),
      ),
    );

    if (!mounted || result == null) return;
    if (result['clear'] == true) {
      setState(() {
        _chatSearchScope = 'messages';
        _chatSearchSenderId = null;
        _chatSearchDateFrom = null;
        _chatSearchDateTo = null;
      });
    } else {
      setState(() {
        _chatSearchScope = (result['scope'] ?? 'messages').toString();
        _chatSearchSenderId = result['sender_id'] as int?;
        _chatSearchDateFrom = result['date_from'] as DateTime?;
        _chatSearchDateTo = result['date_to'] as DateTime?;
      });
    }
    _scheduleChatSearch(immediate: true);
  }



  Widget _buildHistoryLoadError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_outlined,
              size: 38,
              color: ZenoraThemeColors.of(context).composerSecondaryText,
            ),
            const SizedBox(height: 12),
            Text(
              'Could not load messages',
              style: TextStyle(
                color: ZenoraThemeColors.of(context).composerText,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Check your connection and try again.',
              textAlign: TextAlign.center,
              style: TextStyle(color: ZenoraThemeColors.of(context).composerSecondaryText, fontSize: 13),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _retryInitialHistoryLoad,
              child: Text('Try Again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPublicJoinBar() {
    final roomId = int.tryParse(chatModel.id ?? widget.chatId) ?? 0;
    final label = _previewJoinRequestSent
        ? 'Request sent'
        : chatModel.type == ChatType.channel
            ? 'Join Channel'
            : 'Join Group';
    return Container(
      decoration: BoxDecoration(
        color: ZenoraThemeColors.of(context).composerSurface,
        border: Border(
          top: BorderSide(color: Theme.of(context).dividerColor, width: 0.7),
        ),
      ),
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 10),
      child: SizedBox(
        width: double.infinity,
        height: 46,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.primary,
            foregroundColor: ZenoraThemeColors.of(context).composerText,
            disabledBackgroundColor: ZenoraThemeColors.of(context).composerSurface,
            disabledForegroundColor: ZenoraThemeColors.of(context).composerSecondaryText,
            elevation: 0,
            minimumSize: const Size.fromHeight(46),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: _joiningPreviewRoom || _previewJoinRequestSent || roomId <= 0
              ? null
              : _joinPreviewRoom,
          icon: _joiningPreviewRoom
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(_previewJoinRequestSent ? Icons.check : Icons.person_add_alt_1),
          label: Text(_joiningPreviewRoom ? 'Please wait…' : label),
        ),
      ),
    );
  }

  Future<void> _joinPreviewRoom() async {
    if (!_isRoomPreview || _joiningPreviewRoom) return;
    final roomId = int.tryParse(chatModel.id ?? widget.chatId) ?? 0;
    if (roomId <= 0) return;
    setState(() => _joiningPreviewRoom = true);
    try {
      final result = await ref.read(chattingControllerProvider)
          .joinPublicRoom(roomId: roomId);
      if (result['join_request_pending'] == true) {
        if (mounted) {
          setState(() {
            _previewJoinRequestSent = true;
            _joiningPreviewRoom = false;
          });
        }
        return;
      }
      if (!mounted) return;
      setState(() {
        _isRoomPreview = false;
        _joiningPreviewRoom = false;
      });
      _ensureReactionPolicyForChat(_currentChatModel());
      _startChatMessagePolling(roomId.toString());
      _startGroupReadStatePolling(roomId.toString());
      _startTypingStatusPolling(roomId.toString());
      _startChatNotificationStatusPolling(roomId.toString());
      unawaited(_refreshPinnedMessages(roomId.toString()));
      _startPinnedMessagesPolling(roomId.toString());
      _scheduleVisibleReadReceiptSync();
      showToastMessage('You joined the conversation');
    } catch (error) {
      if (!mounted) return;
      setState(() => _joiningPreviewRoom = false);
      final raw = error is ZenoraApiException ? error.message : error.toString();
      final message = switch (raw) {
        'BANNED_FROM_ROOM' => 'You cannot join this conversation.',
        'ROOM_BLOCKED' => 'This conversation is currently unavailable.',
        'ROOM_JOINED_BUT_LIST_REFRESH_FAILED' => 'Membership was sent to Zenora, but the chat list could not be refreshed. Tap Join again to retry.',
        _ => 'Could not join this conversation. Please try again.',
      };
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final requestedChatId = widget.chatModel?.id ?? widget.chatId;
    // Subscribe only to the active conversation. Changes in another room
    // must not rebuild this screen; ChatModel equality is structural so an
    // unchanged active-room snapshot is also ignored.
    final ChatModel? chat = ref.watch(
      chatsViewModelProvider.select((chats) {
        final index = chats.indexWhere((item) => item.id == requestedChatId);
        return index == -1 ? null : chats[index];
      }),
    );
    if (chat == null && widget.chatModel == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    // Prefer the latest provider instance so polling and history updates
    // are reflected in the already-open conversation.
    chatModel = chat ?? widget.chatModel!;
    if (!_isRoomPreview) _ensureReactionPolicyForChat(chatModel);
    final type = chatModel.type;
    final String title = chatModel.title;
    final membersNumber = chatModel.memberCount > 0
        ? chatModel.memberCount
        : chatModel.userIds.length;
    final imageBytes = chatModel.photoBytes;
    final photo = chatModel.photo;
    final messages = chatModel.messages;
    final chatID = chatModel.id;
    final normalSubtitle = chatModel.isSavedMessages
        ? 'Personal cloud storage'
        : chatModel.type == ChatType.private && chatModel.accountType == 'bot'
            ? 'Bot'
            : chatModel.type == ChatType.private && chatModel.accountType == 'service_notification'
                ? 'Service Notification'
                : chatModel.type == ChatType.private
                    ? _privatePresenceLabel(chatModel)
        : chatModel.type == ChatType.group
            ? "$membersNumber Member${membersNumber > 1 ? "s" : ""}${chatModel.onlineMemberCount > 0 ? ", ${chatModel.onlineMemberCount} online" : ""}"
            : "$membersNumber subscribers${membersNumber > 1 ? "s" : ""}";
    final typingSubtitle = _activeTypingNames.isEmpty ||
            chatModel.accountType != 'user'
        ? null
        : _typingStatusLabel(chatModel);
    final String subtitle = typingSubtitle ?? normalSubtitle;
    final channelComposerMode = zenoraChannelComposerMode(
      isChannel: chatModel.type == ChatType.channel,
      canSendMessages: chatModel.canSendMessages,
      isMuted: chatModel.isMuted,
    );

    _isMuted = chatModel.isMuted;
    if (chatModel.draft != null && chatModel.draft!.isNotEmpty) {
      _messageController.text = chatModel.draft ?? '';
    }
    chatContent = _generateChatContentWithDateLabels(messages);
    final historyPresentation = resolveChatHistoryPresentation(
      isLoading: isLoading,
      hasMessages: chatContent.isNotEmpty,
      hasError: _initialHistoryLoadFailed,
    );
    _scheduleAutoHistoryLoadCheck();
    _scheduleVisibleReadReceiptSync();
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final activeComposerPanelHeight =
        (isSearching || isShowAsList || _messageSelection.isActive)
            ? 0.0
            : _composerPanelHeight;
    _scheduleChatChromeMeasurement();
    final chatListContentPadding = EdgeInsets.only(
      top: MediaQuery.paddingOf(context).top +
          kToolbarHeight +
          _chatTopChromeHeight +
          8,
      bottom: _chatBottomChromeHeight + 8,
    );

    return PopScope<void>(
      canPop: !_messageSelection.isActive && !isShowAsList && !isSearching,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          if (!_isRoomPreview) _updateDraft(true);
          return;
        }
        if (_messageSelection.isActive) {
          _clearMessageSelection();
        } else if (isShowAsList) {
          setState(() => isShowAsList = false);
        } else if (isSearching) {
          _closeChatSearch();
        }
      },
      child: GestureDetector(
        onTap: () {
          SystemChannels.textInput.invokeMethod('TextInput.hide');
        },
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          extendBodyBehindAppBar: true,
          appBar: !_messageSelection.isActive
              ? AppBar(
                  backgroundColor: Colors.transparent,
                  foregroundColor: ZenoraThemeColors.of(context).primaryText,
                  elevation: 0,
                  scrolledUnderElevation: 0,
                  shadowColor: Colors.transparent,
                  surfaceTintColor: Colors.transparent,
                  flexibleSpace: ClipRect(
                    child: ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (bounds) => const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          Colors.white,
                          Colors.white,
                          Color(0x00FFFFFF),
                        ],
                        stops: <double>[0, 0.68, 1],
                      ).createShader(bounds),
                      child: BackdropFilter(
                        filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: ZenoraThemeColors.of(context).isLight
                                  ? const <Color>[
                                      Color(0xC8EAF3F8),
                                      Color(0xA8EAF3F8),
                                      Color(0x00EAF3F8),
                                    ]
                                  : const <Color>[
                                      Color(0x84324F6D),
                                      Color(0x60324F6D),
                                      Color(0x00324F6D),
                                    ],
                              stops: const <double>[0, 0.72, 1],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  leading: IconButton(
                    style: IconButton.styleFrom(
                      foregroundColor: ZenoraThemeColors.of(context).primaryText,
                      backgroundColor: ZenoraThemeColors.of(context).isLight
                          ? const Color(0xA8FFFFFF)
                          : const Color(0x2DFFFFFF),
                      shape: CircleBorder(
                        side: BorderSide(
                          color: Colors.white.withOpacity(
                            ZenoraThemeColors.of(context).isLight ? 0.72 : 0.20,
                          ),
                        ),
                      ),
                      padding: EdgeInsets.zero,
                      fixedSize: const Size(42, 42),
                    ),
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () {
                      if (isShowAsList) {
                        setState(() {
                          isShowAsList = false;
                        });
                      } else if (isSearching) {
                        _closeChatSearch();
                      } else {
                        context.pop();
                      }
                    },
                  ),
                  title: !isSearching
                      ? GestureDetector(
                          onTap: () {
                            if (chatModel.isSavedMessages || _isRoomPreview) return;
                            if (chatModel.type == ChatType.private) {
                              final otherUserId = chatModel.userIds.firstWhere(
                                (element) =>
                                    element != ref.read(userProvider)!.id,
                              );
                              context.push(
                                Routes.userProfile,
                                extra: <String, dynamic>{
                                  'userId': otherUserId,
                                  'presenceRoomId':
                                      int.tryParse(chatModel.id ?? '') ?? 0,
                                },
                              );
                            } else {
                              context.push(Routes.chatInfoScreen,
                                  extra: chatModel);
                            }
                          },
                          child: ChatHeaderWidget(
                            title: title,
                            subtitle: subtitle,
                            photo: photo,
                            imageBytes: imageBytes,
                            avatarIdentity: chatModel.isSavedMessages
                                ? null
                                : chatModel.type == ChatType.private
                                    ? chatModel.userIds.firstWhere(
                                        (id) =>
                                            id.isNotEmpty &&
                                            id != (ref.read(userProvider)?.id ?? ''),
                                        orElse: () => '',
                                      )
                                    : ((chatModel.id?.trim().isNotEmpty ?? false)
                                        ? '${chatModel.type.type}:${chatModel.id!.trim()}'
                                        : ''),
                            isSavedMessages: chatModel.isSavedMessages,
                            isTyping: typingSubtitle != null,
                            subtitleColor: chatModel.accountType == 'bot'
                                ? const Color(0xFF35C759)
                                : chatModel.accountType == 'service_notification'
                                    ? const Color(0xFF3390EC)
                                    : null,
                            isOnline: chatModel.accountType == 'user' &&
                                typingSubtitle == null &&
                                chatModel.type == ChatType.private &&
                                chatModel.presenceVisible &&
                                chatModel.isOnline,
                          ),
                        )
                      : TextField(
                          key: ChatKeys.chatSearchInput,
                          controller: _chatSearchController,
                          autofocus: true,
                          decoration: InputDecoration(
                            hintText: 'Search',
                            hintStyle: TextStyle(
                                color: ZenoraThemeColors.of(context).composerSecondaryText,
                                fontWeight: FontWeight.w400),
                            border: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            enabledBorder: InputBorder.none,
                          ),
                          onSubmitted: _searchForText,
                          onChanged: (value) {
                            if (isShowAsList) {
                              setState(() => isShowAsList = false);
                            }
                            _scheduleChatSearch();
                          },
                        ),
                  actions: [
                    if (isSearching)
                      IconButton(
                        style: IconButton.styleFrom(
                          foregroundColor: ZenoraThemeColors.of(context).primaryText,
                          backgroundColor: ZenoraThemeColors.of(context).isLight
                              ? const Color(0xA8FFFFFF)
                              : const Color(0x2DFFFFFF),
                          shape: CircleBorder(
                            side: BorderSide(
                              color: Colors.white.withOpacity(
                                ZenoraThemeColors.of(context).isLight ? 0.72 : 0.20,
                              ),
                            ),
                          ),
                          padding: EdgeInsets.zero,
                          fixedSize: const Size(42, 42),
                        ),
                        tooltip: 'Search filters',
                        icon: Icon(
                          _hasActiveChatSearchFilters
                              ? Icons.filter_alt
                              : Icons.tune,
                          color: _hasActiveChatSearchFilters
                              ? Theme.of(context).colorScheme.primary
                              : ZenoraThemeColors.of(context).composerText,
                        ),
                        onPressed: _openChatSearchFilters,
                      )
                    else if (!_isRoomPreview)
                      IconButton(
                        style: IconButton.styleFrom(
                          foregroundColor: ZenoraThemeColors.of(context).primaryText,
                          backgroundColor: ZenoraThemeColors.of(context).isLight
                              ? const Color(0xA8FFFFFF)
                              : const Color(0x2DFFFFFF),
                          shape: CircleBorder(
                            side: BorderSide(
                              color: Colors.white.withOpacity(
                                ZenoraThemeColors.of(context).isLight ? 0.72 : 0.20,
                              ),
                            ),
                          ),
                          padding: EdgeInsets.zero,
                          fixedSize: const Size(42, 42),
                        ),
                        icon: const Icon(Icons.more_vert),
                        onPressed: _showMoreSettings,
                      ),
                  ],
                )
              : AppBar(
                  backgroundColor: Colors.transparent,
                  flexibleSpace: ClipRect(
                    child: ShaderMask(
                      blendMode: BlendMode.dstIn,
                      shaderCallback: (bounds) => const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          Colors.white,
                          Colors.white,
                          Color(0x00FFFFFF),
                        ],
                        stops: <double>[0, 0.68, 1],
                      ).createShader(bounds),
                      child: BackdropFilter(
                        filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: ZenoraThemeColors.of(context).isLight
                                ? const Color(0xB8EAF3F8)
                                : const Color(0x66324F6D),
                          ),
                        ),
                      ),
                    ),
                  ),
                  leading: IconButton(
                    tooltip: 'Clear selection',
                    onPressed: _clearMessageSelection,
                    icon: Icon(Icons.close, color: ZenoraThemeColors.of(context).composerText),
                  ),
                  title: Text(
                    '${selectedMessages.length} selected',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: ZenoraThemeColors.of(context).composerText, fontSize: 18),
                  ),
                  actions: [
                    if (selectedMessages.length == 1)
                      IconButton(
                        tooltip: 'Reply',
                        icon: Icon(Icons.reply, color: ZenoraThemeColors.of(context).composerText),
                        onPressed: () {
                          final messages = _currentSelectedMessages();
                          if (messages.length != 1) return;
                          setState(() {
                            replyMessage = messages.single;
                            _messageSelection.clear();
                          });
                        },
                      ),
                    IconButton(
                      tooltip: 'Copy',
                      icon: Icon(Icons.copy, color: ZenoraThemeColors.of(context).composerText),
                      onPressed: _copySelectedMessages,
                    ),
                    IconButton(
                      tooltip: 'Forward',
                      icon: Icon(FontAwesomeIcons.share, color: ZenoraThemeColors.of(context).composerText),
                      onPressed: _forwardSelectedMessages,
                    ),
                    if (_canDeleteSelectedMessages)
                      IconButton(
                        tooltip: 'Delete',
                        icon: Icon(Icons.delete_outline, color: ZenoraThemeColors.of(context).composerText),
                        onPressed: _confirmDeleteSelectedMessages,
                      ),
                  ],
                ),
          body: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Positioned.fill(
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    if (ZenoraThemeColors.of(context).isLight)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: ZenoraThemeColors.of(context).chatWallpaperGradient,
                        ),
                      )
                    else
                      SvgPicture.asset(
                        'assets/svg/zenora_glass_chat_wallpaper.svg',
                        fit: BoxFit.cover,
                      ),
                    if (ZenoraThemeColors.of(context).isLight)
                      SvgPicture.asset(
                        'assets/svg/default_pattern.svg',
                        fit: BoxFit.cover,
                        colorFilter: ColorFilter.mode(
                          ZenoraThemeColors.of(context).chatPatternTint,
                          BlendMode.srcIn,
                        ),
                      ),
                  ],
                ),
              ),
              Positioned.fill(
                          child: isShowAsList
                              ? Container(
                                  color: Colors.transparent,
                                  child: _buildChatSearchResultsList(),
                                )
                              : historyPresentation == ChatHistoryPresentation.loading
                                  ? const ZenoraChatHistorySkeleton()
                                  : historyPresentation == ChatHistoryPresentation.error
                                      ? _buildHistoryLoadError()
                                      : historyPresentation == ChatHistoryPresentation.empty
                                          ? NewChatScreenSticker(
                                              chosenAnimation: _chosenAnimation,
                                              isSending: _greetingStickerSending,
                                              onStickerTap: _isRoomPreview ||
                                                      isSearching ||
                                                      editMessage != null ||
                                                      !chatModel.canSendMessages
                                                  ? null
                                                  : () => unawaited(
                                                        _sendGreetingStickerMessage(
                                                          _chosenAnimation,
                                                        ),
                                                      ),
                                            )
                                          : ChatMessagesList(
                                      key: _chatMessagesListKey,
                                      messages: messages,
                                      scrollController: _scrollController,
                                      contentPadding: chatListContentPadding,
                                      chatContent: chatContent,
                                      selectedMessageKeys: _messageSelection.keys,
                                      selectionRoomId: chatModel.id ?? widget.chatId,
                                      type: type,
                                      messageMatches: _messageMatches,
                                      replyMessage: replyMessage,
                                      chatId: chatID,
                                      pinnedMessages: pinnedMessages,
                                      updateChatMessages:
                                          _generateChatContentWithDateLabels,
                                      onPin: _onPin,
                                      onLongPress: _onLongPress,
                                      onReply: _onReply,
                                      onEdit: _onEdit,
                                      messageKeys: _messageKeys,
                                      highlightedMessageId: _highlightedPinnedMessageId,
                                      highlightedUploadId: widget.initialUploadId,
                                      highlightedReactionMessageId: _highlightedReactionMessageId,
                                      highlightedReactionEmoji: _highlightedReactionEmoji,
                                      chat: chat,
                                      reactionPolicy: _reactionPolicy,
                                      onReact: _isRoomPreview ? null : _onMessageReaction,
                                      onReactionDetails: _isRoomPreview ? null : _openReactionDetails,
                                      onBotStart: _isRoomPreview ? null : _startBotConversation,
                                      onOpenReplyPreview: (messageId, accentColor) {
                                        unawaited(_jumpToPinnedMessageId(
                                          messageId,
                                          highlightColor: accentColor,
                                        ));
                                      },
                                      highlightedMessageColor:
                                          _highlightedPinnedMessageAccentColor,
                                    ),
                        ),
              Positioned(
                top: MediaQuery.paddingOf(context).top + kToolbarHeight,
                left: 0,
                right: 0,
                child: SizedBox(
                  key: _chatTopChromeKey,
                  width: double.infinity,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const CallOverlay(),
                        if (pinnedMessages.isNotEmpty) _buildPinnedMessagesBar(),
                        if (!_messageSelection.isActive)
                          ZenoraMediaMiniPlayer(
                            onOpenMessage: (roomId, messageId) async {
                              final activeRoomId = chatModel.id ?? widget.chatId;
                              if (activeRoomId == roomId) {
                                await _jumpToPinnedMessageId(
                                  messageId,
                                  forceAroundFetch: true,
                                );
                                return;
                              }
                              await context.push(
                                Routes.chatScreen,
                                extra: <String, Object>{
                                  'chat_id': roomId,
                                  'message_id': messageId,
                                },
                              );
                            },
                          ),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SizedBox(
                  key: _chatBottomChromeKey,
                  width: double.infinity,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                        if (replyMessage != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                            child: ZenoraChatGlassSurface(
                              blurSigma: 20,
                              edgeFeather: 5,
                              borderRadius: BorderRadius.circular(18),
                              tint: ZenoraThemeColors.of(context).isLight
                                  ? const Color(0xBFFFFFFF)
                                  : const Color(0x883B5875),
                              borderColor: Colors.white.withOpacity(0.22),
                              child: ReplyEditFieldHeader(
                            message: replyMessage!,
                            isReplyOrEdit: true,
                            accentColor: _replyAccentColor(replyMessage!),
                            onTap: () {
                              final targetId = replyMessage?.id ?? '';
                              if (targetId.trim().isNotEmpty) {
                                unawaited(_jumpToPinnedMessageId(
                                  targetId,
                                  highlightColor: _replyAccentColor(replyMessage!),
                                ));
                              }
                            },
                            onDiscard: () {
                              setState(() {
                                replyMessage = null;
                                editMessage = null;
                              });
                            },
                            ),
                            ),
                          ),
                        if (editMessage != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                            child: ZenoraChatGlassSurface(
                              blurSigma: 20,
                              edgeFeather: 5,
                              borderRadius: BorderRadius.circular(18),
                              tint: ZenoraThemeColors.of(context).isLight
                                  ? const Color(0xBFFFFFFF)
                                  : const Color(0x883B5875),
                              borderColor: Colors.white.withOpacity(0.22),
                              child: ReplyEditFieldHeader(
                            message: editMessage!,
                            isReplyOrEdit: false,
                            onDiscard: () {
                              setState(() {
                                replyMessage = null;
                                editMessage = null;
                                _messageController.text = '';
                              });
                            },
                            ),
                            ),
                          ),
                        if (_isRoomPreview &&
                            !_messageSelection.isActive &&
                            !isSearching)
                          _buildBottomChromeGlass(_buildPublicJoinBar())
                        else if (!_messageSelection.isActive &&
                            !isSearching &&
                            channelComposerMode == ZenoraChannelComposerMode.mute)
                          _buildBottomChromeGlass(_buildChannelMuteBar(showUnmute: false))
                        else if (!_messageSelection.isActive &&
                            !isSearching &&
                            channelComposerMode == ZenoraChannelComposerMode.unmute)
                          _buildBottomChromeGlass(_buildChannelMuteBar(showUnmute: true))
                        else if (!_messageSelection.isActive &&
                            !isSearching &&
                            chatModel.type == ChatType.private &&
                            !chatModel.isSavedMessages &&
                            chatModel.blockedByMe)
                          _buildBottomChromeGlass(_buildPrivateBlockBar(showUnblock: true))
                        else if (!_messageSelection.isActive &&
                            !isSearching &&
                            chatModel.type == ChatType.private &&
                            !chatModel.isSavedMessages &&
                            chatModel.blockedMe)
                          _buildBottomChromeGlass(_buildPrivateBlockBar(showUnblock: false))
                        else if (!_messageSelection.isActive &&
                            !isSearching &&
                            chatModel.type == ChatType.private &&
                            chatModel.accountType == 'bot' &&
                            chatContent.isEmpty &&
                            !isLoading &&
                            !_initialHistoryLoadFailed)
                          _buildBottomChromeGlass(_buildBotStartBar())
                        else if (!_messageSelection.isActive && !isSearching)
                          BottomInputBarWidget(
                            isEditing: editMessage != null,
                            controller: _messageController,
                            audioRecorderService: _audioRecorderService,
                            recordingOverlayController: _recordingOverlayController,
                            chatID: chatID,
                            sendMessage: _sendMessage,
                            onSendSticker: _sendStickerMessage,
                            onSendGif: _sendSavedGifMessage,
                            onSendVideoAsGif: _sendVideoAsGif,
                            sendAlbum: _sendPhotoAlbum,
                            unreferenceMessages: _unreferenceMessages,
                            editMessage: _editMessage,
                            notAllowedToSend: !chatModel.canSendMessages,
                            onComposerPanelHeightChanged: (height) {
                              if (!mounted ||
                                  (_composerPanelHeight - height).abs() < 0.5) {
                                return;
                              }
                              setState(() => _composerPanelHeight = height);
                            },
                          )
                        else if (!_messageSelection.isActive)
                          _buildBottomChromeGlass(Container(
                            color: Colors.transparent,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16.0, vertical: 8.0),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                IconButton(
                                  key: ChatKeys.chatSearchDatePicker,
                                  icon: Icon(Icons.edit_calendar),
                                  onPressed: () {
                                    // Show the Cupertino Date Picker when the icon is pressed
                                    DatePicker.showDatePicker(
                                      context,
                                      pickerTheme: DateTimePickerTheme(
                                        backgroundColor: ZenoraThemeColors.of(context).composerSurface,
                                        itemTextStyle: TextStyle(
                                          color: ZenoraThemeColors.of(context).composerText,
                                          fontSize: 20,
                                          fontWeight: FontWeight.w600,
                                        ),
                                        confirm: Text(
                                          'Jump to date',
                                          style: TextStyle(
                                            color: Theme.of(context).colorScheme.primary,
                                            fontSize: 18,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                        cancel: null,
                                      ),
                                      minDateTime: DateTime.now().subtract(
                                          const Duration(days: 365 * 10)),
                                      maxDateTime: DateTime.now(),
                                      initialDateTime: DateTime.now(),
                                      dateFormat: 'dd-MMMM-yyyy',
                                      locale: DateTimePickerLocale.en_us,
                                      onConfirm: (date, time) {
                                        _scrollToTimeStamp(date);
                                      },
                                    );
                                  },
                                ),
                                if (_chatSearchLoading)
                                  const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  ),
                                if (_numberOfMatches > 0)
                                  Text(
                                    isShowAsList
                                        ? '$_numberOfMatches result${_numberOfMatches != 1 ? 's' : ''}'
                                        : '$_currentMatch of $_numberOfMatches',
                                    style: TextStyle(
                                      color: ZenoraThemeColors.of(context).composerText,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  )
                                else if (!_chatSearchLoading &&
                                    (_chatSearchController.text.trim().isNotEmpty ||
                                        _hasActiveChatSearchFilters))
                                  Flexible(
                                    child: Text(
                                      _chatSearchError ?? 'No results',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: ZenoraThemeColors.of(context).composerSecondaryText,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.centerRight,
                                    child: GestureDetector(
                                      onTap: () {
                                        _toggleSearchDisplay();
                                      },
                                      child: Text(
                                        key: ChatKeys.chatSearchShowMode,
                                        isShowAsList
                                            ? 'Show as Chat'
                                            : 'Show as List',
                                        style: TextStyle(
                                          color: Theme.of(context).colorScheme.primary,
                                          fontSize: 16,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )),
                        if (keyboardInset > activeComposerPanelHeight)
                          SizedBox(
                            height: keyboardInset - activeComposerPanelHeight,
                          ),
                    ],
                  ),
                ),
              ),
                    if (isSearching && _numberOfMatches != 0) ...[
                      Positioned(
                        bottom: _chatBottomChromeHeight + 60,
                        right: 10,
                        child: GestureDetector(
                          onTap: _scrollToPrevMatch,
                          child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: ZenoraThemeColors.of(context).composerSurface,
                                borderRadius: BorderRadius.circular(50),
                              ),
                              child: const Center(
                                child: Icon(Icons.keyboard_arrow_up_sharp),
                              )),
                        ),
                      ),
                      Positioned(
                        bottom: _chatBottomChromeHeight,
                        right: 10,
                        child: GestureDetector(
                          onTap: _scrollToNextMatch,
                          child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: ZenoraThemeColors.of(context).composerSurface,
                                borderRadius: BorderRadius.circular(50),
                              ),
                              child: const Center(
                                child: Icon(Icons.keyboard_arrow_down_sharp),
                              )),
                        ),
                      ),
                    ],
                    MagicRecordingButton(
                        audioRecorderService: _audioRecorderService,
                        overlayController: _recordingOverlayController,
                        sendMessage: ({
                          required String contentType,
                          String? filePath,
                          int? durationSeconds,
                        }) {
                          _sendMessage(
                            ref: ref,
                            contentType: contentType,
                            filePath: filePath,
                            durationSeconds: durationSeconds,
                          );
                        }),

                    if (!isSearching && !isShowAsList && !_messageSelection.isActive &&
                        (_showScrollToLatestButton ||
                            _unreadMentionNotifications.isNotEmpty ||
                            _unreadReactionNotifications.isNotEmpty))
                      Positioned(
                        right: 12,
                        bottom: _chatBottomChromeHeight + 12,
                        child: SafeArea(
                          top: false,
                          bottom: false,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_unreadReactionNotifications.isNotEmpty) ...[
                                _buildFloatingJumpButton(
                                  icon: Icons.favorite_rounded,
                                  tooltip: 'Next reaction',
                                  count: _unreadReactionNotifications.length,
                                  iconColor: const Color(0xFFE85D8F),
                                  onPressed: () => unawaited(
                                    _jumpToNextReactionNotification(),
                                  ),
                                ),
                                const SizedBox(height: 9),
                              ],
                              if (shouldShowMentionReplyJump(chatModel.type) &&
                                  _unreadMentionNotifications.isNotEmpty) ...[
                                _buildFloatingJumpButton(
                                  icon: Icons.alternate_email_rounded,
                                  tooltip: 'Next mention or reply',
                                  count: _unreadMentionNotifications.length,
                                  onPressed: () => unawaited(
                                    _jumpToNextMentionNotification(),
                                  ),
                                ),
                                const SizedBox(height: 9),
                              ],
                              if (_showScrollToLatestButton)
                                _buildFloatingJumpButton(
                                  icon: Icons.keyboard_arrow_down_rounded,
                                  tooltip: 'Go to latest messages',
                                  count: _unreadNewMessagesCount,
                                  onPressed: () => unawaited(
                                    _jumpToNewestMessages(),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),

            ],
          ),
        ),
      ),
    );
  }

  void _showMoreSettings() {
    var items = [];
    bool isAdmin = ref.read(userProvider)!.isAdmin;
    //TODO(marwan): check for filter status to update the icon status.
    if (isAdmin) {
      items = [
        {'icon': Icons.search, 'text': 'Search', 'value': 'search'},
        {
          'icon': Icons.filter_alt,
          'text': 'Filter Content',
          'value': 'filter-content'
        },
      ];
    } else {
      if (showMuteOptions) {
        items = [
          {'icon': Icons.arrow_back, 'text': 'Back', 'value': 'no-close'},
          {
            'icon': Icons.music_off_outlined,
            'text': 'Disable sound',
            'value': 'disable-sound'
          },
          {
            'icon': Icons.access_time_rounded,
            'text': 'Mute for 30m',
            'value': 'mute-30m'
          },
          {
            'icon': Icons.notifications_paused_outlined,
            'text': 'Mute for...',
            'value': 'mute-custom'
          },
          {
            'icon': Icons.tune_outlined,
            'text': 'Customize',
            'value': 'customize'
          },
          {
            'icon': Icons.volume_off_outlined,
            'text': 'Mute Forever',
            'value': 'mute-forever',
            'color': ZenoraThemeColors.of(context).error
          },
        ];
      } else {
        if (_isMuted) {
          items = [
            {
              'icon': Icons.volume_off_outlined,
              'text': 'Unmute',
              'value': 'unmute-chat'
            },
          ];
        } else {
          items = [
            {
              'icon': Icons.volume_up_outlined,
              'text': 'Mute',
              'value': 'no-close',
              'trailing': Icon(Icons.arrow_forward_ios_rounded,
                  color: ZenoraThemeColors.of(context).composerSecondaryText, size: 16)
            },
          ];
        }
        items.addAll([
          {
            'icon': Icons.videocam_outlined,
            'text': 'Video Call',
            'value': 'video-call'
          },
          {'icon': Icons.search, 'text': 'Search', 'value': 'search'},
          {
            'icon': Icons.wallpaper_rounded,
            'text': 'Change Wallpaper',
            'value': 'change-wallpaper'
          },
          {
            'icon': Icons.cleaning_services,
            'text': 'Clear History',
            'value': 'clear-history'
          },
          {
            'icon': Icons.delete_outline,
            'text': 'Delete Chat',
            'value': 'delete-chat'
          },
        ]);
      }
    }
    final renderBox = context.findRenderObject() as RenderBox;
    final position = Offset(renderBox.size.width, -350);

    PopupMenuWidget.showPopupMenu(
        context: context,
        position: position,
        items: items,
        onSelected: _handlePopupMenuSelection);
  }

  Future<String?> _showPrivateChatDeleteScope({
    required bool clearHistory,
  }) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: ZenoraThemeColors.of(context).composerSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: ZenoraThemeColors.of(context).composerSecondaryText.withOpacity(0.55),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                clearHistory ? 'Clear chat history' : 'Delete chat',
                style: TextStyle(
                  color: ZenoraThemeColors.of(context).composerText,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                clearHistory
                    ? 'Choose who should lose the messages in this private chat.'
                    : 'Choose whether this private conversation is removed only for you or for both participants.',
                style: TextStyle(
                  color: ZenoraThemeColors.of(context).composerSecondaryText,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.person_outline_rounded,
                  color: ZenoraThemeColors.of(context).composerText,
                ),
                title: Text(
                  'Delete for me',
                  style: TextStyle(color: ZenoraThemeColors.of(context).composerText),
                ),
                subtitle: Text(
                  clearHistory
                      ? 'The other participant keeps their messages.'
                      : 'The chat remains available to the other participant.',
                  style: TextStyle(color: ZenoraThemeColors.of(context).composerSecondaryText, fontSize: 12),
                ),
                onTap: () => Navigator.of(sheetContext).pop('me'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  Icons.people_outline_rounded,
                  color: ZenoraThemeColors.of(context).error,
                ),
                title: Text(
                  'Delete for both participants',
                  style: TextStyle(color: ZenoraThemeColors.of(context).composerText),
                ),
                subtitle: Text(
                  'Remove the existing messages for both sides.',
                  style: TextStyle(color: ZenoraThemeColors.of(context).composerSecondaryText, fontSize: 12),
                ),
                onTap: () => Navigator.of(sheetContext).pop('both'),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  child: Text('CANCEL'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _clearCurrentChatHistory() async {
    if (_chatActionBusy || !mounted || _isRoomPreview) return;
    final roomId = int.tryParse(chatModel.id ?? '') ?? 0;
    if (roomId <= 0) {
      showToastMessage('This conversation is not ready yet.');
      return;
    }

    if (chatModel.type != ChatType.private) {
      showToastMessage('Clear History is available for private chats and Saved Messages.');
      return;
    }

    final isSavedMessages = chatModel.isSavedMessages;
    final scope = isSavedMessages
        ? 'me'
        : await _showPrivateChatDeleteScope(clearHistory: true);
    if (scope == null || !mounted) return;

    setState(() => _chatActionBusy = true);
    try {
      final controller = ref.read(chattingControllerProvider);
      if (isSavedMessages) {
        await controller.performBulkChatAction(
          action: 'delete',
          roomIds: <String>[roomId.toString()],
        );
        if (mounted) showToastMessage('Saved Messages history cleared.');
      } else {
        final result = await controller.clearPrivateChatHistory(
          roomId: roomId.toString(),
          deleteScope: scope,
        );
        final count =
            int.tryParse((result['deleted_count'] ?? '').toString()) ?? 0;
        if (mounted) {
          showToastMessage(
            count == 0 ? 'Chat history is already empty.' : 'Chat history cleared.',
          );
        }
      }
    } catch (error) {
      if (mounted) {
        showToastMessage(
          'Could not clear chat history: ${error.toString().replaceAll('_', ' ')}',
        );
      }
    } finally {
      if (mounted) setState(() => _chatActionBusy = false);
    }
  }

  Future<void> _deleteCurrentChat() async {
    if (_chatActionBusy || !mounted || _isRoomPreview) return;
    final roomId = int.tryParse(chatModel.id ?? '') ?? 0;
    if (roomId <= 0) {
      showToastMessage('This conversation is not ready yet.');
      return;
    }

    String scope = 'me';
    if (chatModel.type == ChatType.private && !chatModel.isSavedMessages) {
      final selectedScope =
          await _showPrivateChatDeleteScope(clearHistory: false);
      if (selectedScope == null || !mounted) return;
      scope = selectedScope;
    } else if (!chatModel.isSavedMessages) {
      final isConfirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: ZenoraThemeColors.of(context).composerSurface,
          title: Text(
            chatModel.type == ChatType.channel ? 'Leave channel?' : 'Leave group?',
            style: TextStyle(color: ZenoraThemeColors.of(context).composerText),
          ),
          content: Text(
            'You will leave this conversation and it will be removed from your chat list.',
            style: TextStyle(color: ZenoraThemeColors.of(context).composerSecondaryText),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text('CANCEL'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text('LEAVE', style: TextStyle(color: ZenoraThemeColors.of(context).error)),
            ),
          ],
        ),
      );
      if (isConfirmed != true || !mounted) return;
    }

    setState(() => _chatActionBusy = true);
    try {
      await ref.read(chattingControllerProvider).performBulkChatAction(
        action: 'delete',
        roomIds: <String>[roomId.toString()],
        deleteScopes: chatModel.type == ChatType.private && !chatModel.isSavedMessages
            ? <String, String>{roomId.toString(): scope}
            : const <String, String>{},
      );
      if (!mounted) return;
      if (chatModel.isSavedMessages) {
        showToastMessage('Saved Messages history cleared.');
      } else {
        context.pop();
      }
    } catch (error) {
      if (!mounted) return;
      showToastMessage(
        'Could not delete this chat: ${error.toString().replaceAll('_', ' ')}',
      );
    } finally {
      if (mounted) setState(() => _chatActionBusy = false);
    }
  }

  void _handlePopupMenuSelection(String value) {
    final bool noChat = chatModel.id == null;
    switch (value) {
      case 'no-close':
        showMuteOptions = !showMuteOptions;
        break;
      case 'search':
        if (noChat) {
          showToastMessage("There is nothing to search");
          return;
        }
        _enableSearching();
        break;
      case 'mute-custom':
        showMuteOptions = false;
        if (noChat) {
          showToastMessage("Maybe say something first...");
          return;
        }
        DatePicker.showDatePicker(
          context,
          pickerTheme: DateTimePickerTheme(
            backgroundColor: ZenoraThemeColors.of(context).composerSurface,
            itemTextStyle: TextStyle(
              color: ZenoraThemeColors.of(context).composerText,
              fontSize: 20,
              fontWeight: FontWeight.w600,
            ),
            confirm: Text(
              'Confirm',
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontSize: 18,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          pickerMode: DateTimePickerMode.time,
          minDateTime: DateTime.now(),
          maxDateTime: DateTime.now().add(const Duration(days: 365)),
          initialDateTime: DateTime.now(),
          dateFormat: 'dd-MMMM-yyyy',
          locale: DateTimePickerLocale.en_us,
          onConfirm: (date, time) {
            _setChatMute(true, date);
          },
        );
        break;
      case 'unmute-chat':
        _setChatMute(false, null);
        break;
      case 'clear-history':
        unawaited(_clearCurrentChatHistory());
        break;
      case 'delete-chat':
        unawaited(_deleteCurrentChat());
        break;
      case 'mute-30m':
        if (noChat) {
          showToastMessage("You can't mute nothing");
          return;
        }
        showMuteOptions = false;
        _setChatMute(true, DateTime.now().add(const Duration(minutes: 30)));
        break;
      case 'mute-forever':
        if (noChat) {
          showToastMessage("Seriously? Mute what?");
          return;
        }
        showMuteOptions = false;
        _setChatMute(true, null);
      case 'filter-content':
        // TODO(marwan): send request to backend to filter content for this group
        showToastMessage('Filter content');
        break;
      default:
        showToastMessage("No Bueno");
    }
  }

  String _pinnedMessagePreview(MessageModel message) {
    final content = message.content;
    if (content is TextContent) {
      final text = content.text.trim();
      return text.isNotEmpty ? text : 'Pinned message';
    }
    if (content is ImageContent) {
      final caption = content.caption?.trim() ?? '';
      return caption.isNotEmpty ? caption : 'Photo';
    }
    if (content is VideoContent) {
      final caption = content.caption?.trim() ?? '';
      if (caption.isNotEmpty) return caption;
      return content.isVideoNote ? 'Video message' : 'Video';
    }
    if (content is AudioContent) {
      if (content.isMusic == true) {
        final title = content.title?.trim() ?? '';
        if (title.isNotEmpty) return title;
        final name = content.fileName?.trim() ?? '';
        return name.isNotEmpty ? name : 'Music';
      }
      final name = (content.fileName ?? '').toLowerCase();
      return name.startsWith('voice') ? 'Voice message' : 'Audio';
    }
    if (content is GIFContent) return 'GIF';
    if (content is StickerContent) return 'Sticker';
    if (content is DocumentContent) {
      final name = content.fileName?.trim() ?? '';
      return name.isNotEmpty ? name : 'File';
    }
    final fallback = content?.getContent().trim() ?? '';
    return fallback.isNotEmpty ? fallback : 'Pinned message';
  }

  void _scheduleChatChromeMeasurement() {
    if (_chatChromeMeasureScheduled) return;
    _chatChromeMeasureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _chatChromeMeasureScheduled = false;
      if (!mounted) return;

      double measure(GlobalKey key, double fallback) {
        final renderObject = key.currentContext?.findRenderObject();
        if (renderObject is RenderBox && renderObject.hasSize) {
          return renderObject.size.height;
        }
        return fallback;
      }

      final measuredTop = measure(_chatTopChromeKey, _chatTopChromeHeight);
      final measuredBottom = measure(_chatBottomChromeKey, _chatBottomChromeHeight);
      if ((measuredTop - _chatTopChromeHeight).abs() > 0.75 ||
          (measuredBottom - _chatBottomChromeHeight).abs() > 0.75) {
        setState(() {
          _chatTopChromeHeight = measuredTop;
          _chatBottomChromeHeight = measuredBottom;
        });
      }
    });
  }

  Widget _buildBottomChromeGlass(Widget child) {
    final themeColors = ZenoraThemeColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ZenoraChatGlassSurface(
        blurSigma: 22,
        edgeFeather: 7,
        borderRadius: BorderRadius.circular(20),
        tint: themeColors.isLight
            ? const Color(0xBFFFFFFF)
            : const Color(0x883B5875),
        borderColor: themeColors.isLight
            ? const Color(0x70FFFFFF)
            : const Color(0x2EFFFFFF),
        padding: EdgeInsets.zero,
        boxShadows: const <BoxShadow>[
          BoxShadow(
            color: Color(0x24000000),
            blurRadius: 22,
            offset: Offset(0, 5),
          ),
        ],
        child: child,
      ),
    );
  }

  Widget _buildPinnedMessagesBar() {
    final pinnedMessage = pinnedMessages[indexInPinnedMessage];
    final themeColors = ZenoraThemeColors.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: ZenoraChatGlassSurface(
        blurSigma: 20,
        edgeFeather: 7,
        borderRadius: BorderRadius.circular(22),
        tint: themeColors.isLight
            ? const Color(0xA8FFFFFF)
            : const Color(0x663B5877),
        borderColor: themeColors.isLight
            ? const Color(0x99FFFFFF)
            : const Color(0x3DFFFFFF),
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
        boxShadows: const <BoxShadow>[
          BoxShadow(color: Color(0x24000000), blurRadius: 16, offset: Offset(0, 4)),
        ],
        child: Row(
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _jumpToPinnedMessage(pinnedMessage),
                child: Row(
                  children: [
                    Container(
                      width: 3,
                      height: 40,
                      decoration: BoxDecoration(
                        color: themeColors.isLight
                            ? const Color(0xFF4B9BE6)
                            : const Color(0xFF8BC7F4),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(width: 9),
                    _buildPinnedMessageThumbnail(pinnedMessage),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pinned Message',
                            style: TextStyle(
                              color: themeColors.isLight
                                  ? const Color(0xFF267BC2)
                                  : const Color(0xFF91C9F5),
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          Text(
                            _pinnedMessagePreview(pinnedMessage),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: themeColors.primaryText),
                          ),
                        ],
                      ),
                    ),
                    if (pinnedMessages.length > 1)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 7),
                        child: Text(
                          '${indexInPinnedMessage + 1}/${pinnedMessages.length}',
                          style: TextStyle(color: themeColors.secondaryText, fontSize: 12),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            GestureDetector(
              onTap: () async {
                final selectedId = await context.push<String>(
                  Routes.pinnedMessagesScreen,
                  extra: chatModel.copyWith(
                    messages: List<MessageModel>.from(pinnedMessages),
                  ),
                );
                if (selectedId != null && mounted) {
                  await _jumpToPinnedMessageId(selectedId);
                }
              },
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(Icons.menu_open_outlined, color: themeColors.primaryText, size: 25),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String? _pinnedMessageThumbnailUrl(MessageModel message) {
    final content = message.content;
    if (content is ImageContent) {
      return content.thumbnailUrl ?? content.mediaUrl;
    }
    if (content is VideoContent) {
      return content.thumbnailUrl;
    }
    if (content is AudioContent) {
      return content.artworkUrl;
    }
    if (content is GIFContent) {
      return content.mediaUrl;
    }
    if (content is StickerContent) {
      return content.mediaUrl;
    }
    return null;
  }

  Widget _buildPinnedMessageThumbnail(MessageModel message) {
    final url = _pinnedMessageThumbnailUrl(message);
    final content = message.content;
    final fallbackIcon = content is VideoContent
        ? Icons.play_circle_outline
        : content is AudioContent
            ? Icons.music_note
            : content is GIFContent
                ? Icons.gif
                : content is StickerContent
                    ? Icons.emoji_emotions_outlined
                    : content is ImageContent
                        ? Icons.photo_outlined
                        : Icons.push_pin_outlined;
    return ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: SizedBox(
        width: 30,
        height: 30,
        child: url == null || url.trim().isEmpty
            ? Container(
                color: ZenoraThemeColors.of(context).appBackground,
                alignment: Alignment.center,
                child: Icon(fallbackIcon, size: 18, color: ZenoraThemeColors.of(context).composerSecondaryText),
              )
            : Image.network(
                url,
                width: 30,
                height: 30,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  color: ZenoraThemeColors.of(context).appBackground,
                  alignment: Alignment.center,
                  child: Icon(
                    fallbackIcon,
                    size: 18,
                    color: ZenoraThemeColors.of(context).composerSecondaryText,
                  ),
                ),
              ),
      ),
    );
  }

  Future<BuildContext?> _buildLazyMessageTargetContext(String messageId) async {
    for (var attempt = 0; attempt < 4; attempt++) {
      final currentContext = _messageKeys[messageId]?.currentContext;
      if (currentContext != null) return currentContext;
      if (!_scrollController.hasClients) {
        await WidgetsBinding.instance.endOfFrame;
        continue;
      }

      final contentIndex = chatContent.indexWhere(
        (item) => item is MessageModel && item.id == messageId,
      );
      if (contentIndex < 0 || chatContent.isEmpty) return null;
      final builderIndex = chatContent.length - 1 - contentIndex;
      final position = _scrollController.position;
      final estimatedOffset = position.maxScrollExtent *
          (builderIndex / chatContent.length);
      final averageExtent =
          position.maxScrollExtent / chatContent.length.clamp(1, 100000);
      final adjustment = attempt == 0 ? 0.0 : averageExtent * (attempt * 2);
      final targetOffset = (estimatedOffset + adjustment)
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      position.jumpTo(targetOffset);
      await WidgetsBinding.instance.endOfFrame;
    }
    return _messageKeys[messageId]?.currentContext;
  }

  Color _replyAccentColor(MessageModel message) {
    final senderType = (message.searchSenderType ?? '').trim().toLowerCase();
    final senderRoomId = (message.searchSenderRoomId ?? '').trim();
    if (senderType == 'channel') {
      final roomId = senderRoomId.isNotEmpty
          ? senderRoomId
          : (chatModel.type == ChatType.channel
              ? (chatModel.id ?? widget.chatId)
              : '');
      if (roomId.isNotEmpty) {
        return ZenoraAvatarAccent.forIdentityKey('channel:$roomId');
      }
    }
    if (chatModel.type == ChatType.channel) {
      return ZenoraAvatarAccent.forChat(
        type: 'channel',
        roomId: chatModel.id ?? widget.chatId,
      );
    }
    return ZenoraAvatarAccent.forUserId(message.senderId);
  }

  Future<void> _jumpToPinnedMessage(MessageModel message) async {
    final id = message.id;
    if (id == null || id.isEmpty) return;
    await _jumpToPinnedMessageId(id);
  }

  Future<bool> _jumpToPinnedMessageId(
    String messageId, {
    bool forceAroundFetch = false,
    bool preserveSearch = false,
    Color? highlightColor,
  }) async {
    final numericId = int.tryParse(messageId);
    final roomId = chatModel.id ?? widget.chatId;
    if (numericId == null || numericId <= 0 || roomId.isEmpty) return false;

    if (isSearching && !preserveSearch) {
      _closeChatSearch();
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return false;
    }

    _pinnedHighlightTimer?.cancel();
    setState(() {
      _highlightedPinnedMessageId = messageId;
      _highlightedPinnedMessageAccentColor = highlightColor;
    });
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return false;

    var targetKey = _messageKeys[messageId];
    for (var attempt = 0;
        (forceAroundFetch && attempt == 0) ||
            (targetKey?.currentContext == null && attempt < 3);
        attempt++) {
      if (attempt > 0) {
        await Future.delayed(const Duration(milliseconds: 350));
      }
      await ref.read(chattingControllerProvider).loadOldMsgs(
        chatId: roomId,
        count: 60,
        pageMsgId: '',
        aroundMessageId: numericId,
      );
      if (!mounted) return false;
      setState(() {});
      await WidgetsBinding.instance.endOfFrame;
      targetKey = _messageKeys[messageId];
    }

    var targetContext = targetKey?.currentContext;
    targetContext ??= await _buildLazyMessageTargetContext(messageId);
    if (!mounted) return false;
    if (targetContext == null) {
      setState(() {
        _highlightedPinnedMessageId = null;
        _highlightedPinnedMessageAccentColor = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('This message is no longer available.')),
      );
      return false;
    }

    _pinnedHighlightTimer?.cancel();
    _pinnedHighlightTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() {
          _highlightedPinnedMessageId = null;
          _highlightedPinnedMessageAccentColor = null;
        });
      }
    });
    await Scrollable.ensureVisible(
      targetContext,
      duration: const Duration(milliseconds: 350),
      alignment: 0.3,
      curve: Curves.easeInOut,
    );
    return mounted;
  }

  Future<void> _onPin(MessageModel message) async {
    if (_isRoomPreview) return;
    final messageId = message.id ?? '';
    final roomId = chatModel.id ?? widget.chatId;
    if (messageId.isEmpty || roomId.isEmpty) {
      showToastMessage('This message has not synced with the server yet.');
      return;
    }

    try {
      final controller = ref.read(chattingControllerProvider);
      String? scope;
      if (chatModel.type == ChatType.private) {
        final pinContext = await controller.fetchMessagePinContext(messageId);
        if (!mounted) return;
        final pins = pinContext['pins'] is List
            ? (pinContext['pins'] as List)
                .whereType<Map>()
                .map((value) => value.map(
                      (key, item) => MapEntry(key.toString(), item),
                    ))
                .toList()
            : <Map<String, dynamic>>[];
        final selectedScope = await showZenoraDmPinScopeDialog(
          context: context,
          contactName: chatModel.title,
          hasPersonalPin: pins.any((pin) => pin['scope'] == 'me'),
          hasSharedPin: pins.any((pin) => pin['scope'] == 'shared'),
        );
        if (selectedScope == null || !mounted) return;
        scope = selectedScope;
      }

      await controller.toggleMessagePin(messageId, roomId, scope: scope);
      await _refreshPinnedMessages(roomId);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update the pinned message. Please try again.')),
        );
      }
    }
  }

  Future<void> _confirmDeleteSelectedMessages() async {
    final messages = _currentSelectedMessages();
    if (messages.isEmpty) return;
    if (!messages.every(_canDeleteMessageForCurrentUser)) {
      showToastMessage('You do not have permission to delete one or more selected messages.');
      return;
    }
    if (messages.any((message) => (int.tryParse(message.id ?? '') ?? 0) <= 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Wait until the selected messages finish syncing before deleting.')),
      );
      return;
    }
    final scope = await showZenoraMessageDeleteDialog(
      context: context,
      messageCount: messages.length,
      isPrivateChat: chatModel.type == ChatType.private && !chatModel.isSavedMessages,
      isSavedMessages: chatModel.isSavedMessages,
      counterpartName: chatModel.title,
    );
    if (scope == null || !mounted) return;
    try {
      await ref.read(chattingControllerProvider).deleteMessages(
        roomId: chatModel.id ?? widget.chatId,
        messages: messages,
        deleteScope: scope,
      );
      if (mounted) {
        setState(_messageSelection.clear);
        showToastMessage(messages.length == 1 ? 'Message deleted' : 'Messages deleted');
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete selected messages. Please try again.')),
      );
    }
  }

  void _onLongPress(MessageModel message) {
    if (_isRoomPreview) return;
    _toggleMessageSelection(message);
  }

  void _onReply(MessageModel message) {
    if (_isRoomPreview) return;
    setState(() {
      debugPrint('reply');
      replyMessage = message;
      editMessage = null;
    });
  }

  void _onEdit(MessageModel message) {
    if (_isRoomPreview) return;
    setState(() {
      debugPrint('edit');
      editMessage = message;
      replyMessage = null;
      debugPrint(message.content?.getContent());
      _messageController.text =
          message.content?.getContent() ?? 'what about this';
      debugPrint('${_messageController.text} look here');
    });
  }
}
