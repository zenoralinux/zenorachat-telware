// ignore_for_file: must_be_immutable

import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/core/view/widget/popup_menu_widget.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/models/gif_models.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/providers/chat_provider.dart';
import 'package:telware_cross_platform/features/chat/services/audio_recording_service.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:telware_cross_platform/features/chat/view/widget/bottom_input_bar_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/call_overlay_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_header_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_messages_list.dart';
import 'package:telware_cross_platform/features/chat/view/widget/date_label_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/magic_recording_button.dart';
import 'package:telware_cross_platform/features/chat/view/widget/composer_recording_overlay_controller.dart';
import 'package:telware_cross_platform/features/chat/view/widget/new_chat_screen_sticker.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/chat/utils/message_selection_state.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_option_widget.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart'
    as utils;

import '../../../../core/routes/routes.dart';
import '../widget/reply_widget.dart';
import 'create_chat_screen.dart';

class ThreadScreen extends ConsumerStatefulWidget {
  static const String route = '/thread-screen';
  final String chatId;
  final MessageModel announcement;
  final List<MessageModel> thread;
  final ChatModel? chatModel;

  const ThreadScreen({
    super.key,
    this.chatId = "",
    this.chatModel,
    required this.announcement,
    required this.thread,
  });

  @override
  ConsumerState<ThreadScreen> createState() => _ThreadScreen();
}

class _ThreadScreen extends ConsumerState<ThreadScreen>
    with WidgetsBindingObserver {
  late AudioRecorderService _audioRecorderService;
  final ComposerRecordingOverlayController _recordingOverlayController =
      ComposerRecordingOverlayController();
  List<dynamic> chatContent = [];
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late String _chosenAnimation;
  MessageModel? replyMessage;
  MessageModel? editMessage;
  final MessageSelectionState _messageSelection = MessageSelectionState(maxSelection: 50);

  List<MessageModel> get selectedMessages => _currentSelectedMessages();
  List<MessageModel> pinnedMessages = [];
  int indexInPinnedMessage = 0;

  late ChatModel chatModel;
  bool isSearching = false;
  bool isShowAsList = false;
  int _numberOfMatches = 0;
  bool _isMuted = false;
  bool isLoading = true;
  bool isTextEmpty = true;
  bool showMuteOptions = false;

  // ignore: prefer_final_fields
  int _currentMatch = 1;

  // ignore: unused_field
  int _currentMatchIndex = 0;
  Map<int, List<MapEntry<int, int>>> _messageMatches = {};
  List<int> _messageIndices = [];

  late Timer _draftTimer;
  Timer? _commentsPollingTimer;
  List<MessageModel> _threadMessages = <MessageModel>[];
  MessageModel? _threadRootDisplay;
  ChatModel? _discussionChatModel;
  int _discussionRoomId = 0;
  int _discussionRootMessageId = 0;
  int _commentCount = 0;
  int _oldestCommentId = 0;
  int _newestCommentId = 0;
  bool _threadHasMoreOlder = false;
  bool _discussionLoading = true;
  bool _discussionRequestInProgress = false;
  bool _canComment = false;
  bool _isDiscussionGuest = false;
  String _discussionGroupName = '';

  // String _previousDraft = "";

  late ChatType type;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);
    _chosenAnimation = utils.getRandomLottieAnimation();
    _audioRecorderService = AudioRecorderService(updateUI: setState);
    _threadMessages = List<MessageModel>.from(widget.thread);
    _scrollController.addListener(_onThreadScroll);
    unawaited(_loadChannelPostThread());
  }

  @override
  void dispose() {
    _commentsPollingTimer?.cancel();
    _scrollController.removeListener(_onThreadScroll);
    _messageController.dispose();
    _scrollController.dispose();
    _audioRecorderService.dispose();
    _recordingOverlayController.dispose();
    _draftTimer.cancel();
    SystemChannels.textInput.invokeMethod('TextInput.hide');
    WidgetsBinding.instance.removeObserver(this); // Remove the observer
    super.dispose();
  }

  Map<String, dynamic> _threadMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  int _threadInt(dynamic value) => value is num
      ? value.toInt()
      : int.tryParse((value ?? '').toString()) ?? 0;

  String _newCommentOperationId(String prefix) {
    final random = math.Random.secure().nextInt(0x7fffffff);
    return '$prefix-${DateTime.now().microsecondsSinceEpoch}-$random';
  }

  List<MessageModel> get _displayThreadMessages => <MessageModel>[
        if (_threadRootDisplay != null) _threadRootDisplay!,
        ..._threadMessages,
      ];

  ChatModel _buildDiscussionChatModel({
    required String roomId,
    required String title,
    required bool canComment,
    required bool isOwner,
  }) {
    final channel = widget.chatModel;
    return ChatModel(
      id: roomId,
      title: title,
      userIds: List<String>.from(channel?.userIds ?? <String>[]),
      admins: channel?.admins == null ? <String>[] : List<String>.from(channel!.admins!),
      creators: channel?.creators,
      photo: channel?.photo,
      type: ChatType.group,
      description: channel?.description,
      messages: List<MessageModel>.from(_threadMessages),
      messagingPermission: canComment,
      canSendMessages: canComment,
      downloadingPermission: channel?.downloadingPermission ?? true,
      isOwner: isOwner,
    );
  }

  Future<void> _loadChannelPostThread() async {
    if (_discussionRequestInProgress) return;
    _discussionRequestInProgress = true;
    final channelRoomId = int.tryParse(widget.chatId) ??
        int.tryParse(widget.chatModel?.id ?? '') ?? 0;
    final channelMessageId = int.tryParse(widget.announcement.id ?? '') ?? 0;
    if (channelRoomId <= 0 || channelMessageId <= 0) {
      _discussionRequestInProgress = false;
      if (mounted) setState(() => _discussionLoading = false);
      showToastMessage('This channel post is unavailable.');
      return;
    }

    try {
      final payload = await ZenoraApiClient.instance.fetchChannelPostComments(
        channelRoomId: channelRoomId,
        channelMessageId: channelMessageId,
        limit: 1,
      );
      final thread = _threadMap(payload['thread']);
      final summary = _threadMap(payload['summary']);
      final groupRoomId = _threadInt(thread['group_room_id']);
      final rootMessageId = _threadInt(thread['root_message_id']);
      if (groupRoomId <= 0 || rootMessageId <= 0) {
        throw const ZenoraApiException('CHANNEL_POST_THREAD_NOT_FOUND', 404);
      }

      final canComment = payload['can_comment'] == true ||
          payload['can_comment'].toString() == '1';
      final groupName = (thread['group_name'] ?? '').toString().trim();
      final messages = await ref.read(chattingControllerProvider)
          .loadChannelPostThreadMessages(
        groupRoomId: groupRoomId,
        rootMessageId: rootMessageId,
        limit: 50,
      );
      if (!mounted) return;

      _discussionRoomId = groupRoomId;
      _discussionRootMessageId = rootMessageId;
      _commentCount = _threadInt(summary['comments_count']);
      _canComment = canComment;
      _isDiscussionGuest = thread['is_group_guest'] == true ||
          thread['is_group_guest'].toString() == '1';
      _discussionGroupName = groupName.isEmpty ? 'Discussion group' : groupName;
      _threadMessages = _sortThreadMessages(messages);
      _oldestCommentId = _threadMessages.isEmpty
          ? 0
          : (int.tryParse(_threadMessages.first.id ?? '') ?? 0);
      _newestCommentId = _threadMessages.isEmpty
          ? 0
          : (int.tryParse(_threadMessages.last.id ?? '') ?? 0);
      _threadHasMoreOlder = _threadMessages.length >= 50;
      final channel = widget.chatModel;
      _threadRootDisplay = widget.announcement.copyWith(
        id: rootMessageId.toString(),
        senderId: '0',
        isChannelGroupMirror: true,
        searchSenderDisplayName: channel?.title ?? 'Channel',
        searchSenderAvatarUrl: channel?.photo,
        searchSenderType: 'channel',
        searchSenderRoomId: channelRoomId.toString(),
      );
      _discussionChatModel = _buildDiscussionChatModel(
        roomId: groupRoomId.toString(),
        title: _discussionGroupName,
        canComment: canComment,
        isOwner: thread['is_group_owner'] == true ||
            thread['is_group_owner'].toString() == '1',
      );
      _discussionLoading = false;
      _messageController.text = widget.chatModel?.draft ?? '';
      setState(() {
        chatContent = _generateChatContentWithDateLabels(_displayThreadMessages);
      });
      _commentsPollingTimer?.cancel();
      _commentsPollingTimer = Timer.periodic(const Duration(seconds: 3), (_) {
        if (mounted) unawaited(_pollNewThreadMessages());
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _discussionLoading = false);
      showToastMessage('Couldn’t open comments. Please try again.');
    } finally {
      _discussionRequestInProgress = false;
    }
  }

  List<MessageModel> _sortThreadMessages(List<MessageModel> messages) {
    final byId = <String, MessageModel>{};
    for (final message in messages) {
      final id = message.id ?? '';
      if (id.isNotEmpty) byId[id] = message;
    }
    final result = byId.values.toList();
    result.sort((left, right) {
      final leftId = int.tryParse(left.id ?? '') ?? 0;
      final rightId = int.tryParse(right.id ?? '') ?? 0;
      return leftId.compareTo(rightId);
    });
    return result;
  }

  void _onThreadScroll() {
    if (!_scrollController.hasClients || !_threadHasMoreOlder ||
        _discussionLoading || _discussionRoomId <= 0) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 160) {
      unawaited(_loadOlderThreadMessages());
    }
  }

  Future<void> _loadOlderThreadMessages() async {
    if (!_threadHasMoreOlder || _oldestCommentId <= 0 ||
        _discussionRoomId <= 0 || _discussionRequestInProgress) return;
    _discussionRequestInProgress = true;
    try {
      final older = await ref.read(chattingControllerProvider)
          .loadChannelPostThreadMessages(
        groupRoomId: _discussionRoomId,
        rootMessageId: _discussionRootMessageId,
        limit: 50,
        beforeMessageId: _oldestCommentId,
      );
      if (!mounted) return;
      final oldCount = _threadMessages.length;
      _threadMessages = _sortThreadMessages(<MessageModel>[...older, ..._threadMessages]);
      _oldestCommentId = _threadMessages.isEmpty
          ? 0
          : (int.tryParse(_threadMessages.first.id ?? '') ?? 0);
      _threadHasMoreOlder = older.length >= 50;
      if (_threadMessages.length != oldCount) {
        setState(() {
          chatContent = _generateChatContentWithDateLabels(_displayThreadMessages);
        });
      }
    } catch (error) {
      debugPrint('Channel discussion older page deferred: $error');
    } finally {
      _discussionRequestInProgress = false;
    }
  }

  Future<void> _pollNewThreadMessages() async {
    if (_discussionRoomId <= 0 || _discussionRootMessageId <= 0 ||
        _discussionRequestInProgress) return;
    _discussionRequestInProgress = true;
    try {
      final channelRoomId = int.tryParse(widget.chatId) ??
          int.tryParse(widget.chatModel?.id ?? '') ?? 0;
      final channelMessageId = int.tryParse(widget.announcement.id ?? '') ?? 0;
      final summaryPayload = await ZenoraApiClient.instance.fetchChannelPostComments(
        channelRoomId: channelRoomId,
        channelMessageId: channelMessageId,
        limit: 1,
      );
      final summary = _threadMap(summaryPayload['summary']);
      final latest = await ref.read(chattingControllerProvider)
          .loadChannelPostThreadMessages(
        groupRoomId: _discussionRoomId,
        rootMessageId: _discussionRootMessageId,
        limit: 50,
      );
      if (!mounted) return;

      // Refresh the newest bounded window, not just new IDs. This reconciles
      // edits/deletes in the thread while preserving any older page already
      // loaded by the user.
      final refreshed = _sortThreadMessages(latest);
      if (refreshed.isNotEmpty) {
        final firstRefreshedId = int.tryParse(refreshed.first.id ?? '') ?? 0;
        final olderLoaded = _threadMessages.where((message) {
          final id = int.tryParse(message.id ?? '') ?? 0;
          return firstRefreshedId > 0 && id > 0 && id < firstRefreshedId;
        });
        final hadOlderLoaded = olderLoaded.isNotEmpty;
        _threadMessages = _sortThreadMessages(<MessageModel>[
          ...olderLoaded,
          ...refreshed,
        ]);
        _oldestCommentId = int.tryParse(_threadMessages.first.id ?? '') ?? 0;
        _newestCommentId = int.tryParse(_threadMessages.last.id ?? '') ?? 0;
        _threadHasMoreOlder = refreshed.length >= 50 ||
            (hadOlderLoaded && _threadHasMoreOlder);
      } else {
        _threadMessages = <MessageModel>[];
        _oldestCommentId = 0;
        _newestCommentId = 0;
        _threadHasMoreOlder = false;
      }
      _commentCount = _threadInt(summary['comments_count']);
      _canComment = summaryPayload['can_comment'] == true ||
          summaryPayload['can_comment'].toString() == '1';
      _discussionChatModel = _discussionChatModel?.copyWith(
        messages: List<MessageModel>.from(_threadMessages),
        messagingPermission: _canComment,
        canSendMessages: _canComment,
      );
      setState(() {
        chatContent = _generateChatContentWithDateLabels(_displayThreadMessages);
      });
    } catch (error) {
      debugPrint('Channel discussion live sync deferred: $error');
    } finally {
      _discussionRequestInProgress = false;
    }
  }

  Future<void> _sendChannelDiscussionMessage({
    required String contentType,
    bool clearReplyAfterSend = true,
    String? filePath,
    String? fileName,
    String? caption,
    bool isMusic = false,
    int? durationSeconds,
    String? thumbnailPath,
    String? title,
    String? artist,
    String? album,
    String? mime,
    int? sizeBytes,
    String? artworkPath,
  }) async {
    if (!_canComment || _discussionRoomId <= 0 || _discussionRootMessageId <= 0) {
      showToastMessage('You can’t comment in this discussion.');
      return;
    }
    if (_isDiscussionGuest && contentType.trim().toLowerCase() != 'text') {
      showToastMessage('Join the discussion group to send media.');
      return;
    }
    final client = ZenoraApiClient.instance;
    final text = (caption ?? _messageController.text).trim();
    final channelRoomId = int.tryParse(widget.chatId) ??
        int.tryParse(widget.chatModel?.id ?? '') ?? 0;
    final channelMessageId = int.tryParse(widget.announcement.id ?? '') ?? 0;
    try {
      switch (contentType.trim().toLowerCase()) {
        case 'text':
          if (text.isEmpty) return;
          await client.sendTextMessage(
            roomId: _discussionRoomId,
            text: text,
            clientMessageId: _newCommentOperationId('comment-text'),
            replyToId: _discussionRootMessageId,
            channelThreadChannelRoomId: channelRoomId,
            channelThreadChannelMessageId: channelMessageId,
          );
          break;
        case 'image':
          if (filePath == null || filePath.trim().isEmpty) return;
          await client.sendPhotoMessage(
            roomId: _discussionRoomId,
            filePath: filePath,
            clientMessageId: _newCommentOperationId('comment-photo'),
            caption: text,
            replyToId: _discussionRootMessageId,
            channelThreadChannelRoomId: channelRoomId,
            channelThreadChannelMessageId: channelMessageId,
          );
          break;
        case 'gif':
          if (filePath == null || filePath.trim().isEmpty) return;
          if (text.isNotEmpty) {
            showToastMessage('GIF captions aren’t supported. Send the text separately.');
            return;
          }
          await client.sendGifMessage(
            roomId: _discussionRoomId,
            filePath: filePath,
            replyToId: _discussionRootMessageId,
            channelThreadChannelRoomId: channelRoomId,
            channelThreadChannelMessageId: channelMessageId,
          );
          break;
        case 'file':
        case 'document':
          if (filePath == null || filePath.trim().isEmpty) return;
          await client.sendDocumentMessage(
            roomId: _discussionRoomId,
            filePath: filePath,
            caption: text,
            replyToId: _discussionRootMessageId,
            channelThreadChannelRoomId: channelRoomId,
            channelThreadChannelMessageId: channelMessageId,
          );
          break;
        case 'sticker':
          showToastMessage('This sticker format isn’t supported for comments yet.');
          return;
        case 'video':
          if (filePath == null || filePath.trim().isEmpty) return;
          await client.sendVideoMessage(
            roomId: _discussionRoomId,
            filePath: filePath,
            clientMessageId: _newCommentOperationId('comment-video'),
            caption: text,
            durationSeconds: durationSeconds ?? 0,
            replyToId: _discussionRootMessageId,
            channelThreadChannelRoomId: channelRoomId,
            channelThreadChannelMessageId: channelMessageId,
          );
          break;
        case 'video_note':
          if (filePath == null || filePath.trim().isEmpty) return;
          await client.sendVideoNote(
            roomId: _discussionRoomId,
            filePath: filePath,
            clientMessageId: _newCommentOperationId('comment-note'),
            caption: text,
            durationSeconds: durationSeconds ?? 0,
            replyToId: _discussionRootMessageId,
            thumbnailPath: thumbnailPath,
            channelThreadChannelRoomId: channelRoomId,
            channelThreadChannelMessageId: channelMessageId,
          );
          break;
        case 'audio':
          if (filePath == null || filePath.trim().isEmpty) return;
          await client.sendVoiceMessage(
            roomId: _discussionRoomId,
            filePath: filePath,
            clientMessageId: _newCommentOperationId(isMusic ? 'comment-music' : 'comment-voice'),
            caption: text,
            durationSeconds: durationSeconds ?? 0,
            replyToId: _discussionRootMessageId,
            isMusic: isMusic,
            audioTitle: title,
            audioArtist: artist,
            audioAlbum: album,
            artworkPath: artworkPath,
            channelThreadChannelRoomId: channelRoomId,
            channelThreadChannelMessageId: channelMessageId,
          );
          break;
        default:
          showToastMessage('This media type can’t be sent as a comment.');
          return;
      }
      _messageController.clear();
      if (clearReplyAfterSend && mounted) _unreferenceMessages();
      await _pollNewThreadMessages();
    } catch (error) {
      if (mounted) showToastMessage('Couldn’t send comment. Please try again.');
    }
  }

  void _updateChatMessages(List<MessageModel> messages) async {
    setState(() {
      chatContent = _generateChatContentWithDateLabels(messages);
    });
  }

  List<dynamic> _generateChatContentWithDateLabels(
      List<MessageModel> messages) {
    List<dynamic> chatContent = [];
    for (int i = 0; i < messages.length; i++) {
      if (i == 0 ||
          !isSameDay(messages[i - 1].timestamp, messages[i].timestamp)) {
        chatContent.add(DateLabelWidget(
            label: DateFormat('MMMM d').format(messages[i].timestamp)));
      }
      chatContent.add(messages[i]);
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

  Future<bool> _sendSavedGifMessage(GifItem gif) async {
    if (editMessage != null || gif.uploadId <= 0) return false;

    if (_discussionRoomId > 0) {
      if (!_canComment || _discussionRootMessageId <= 0) {
        showToastMessage('You can’t comment in this discussion.');
        return false;
      }
      if (_isDiscussionGuest) {
        showToastMessage('Join the discussion group to send GIFs.');
        return false;
      }
      try {
        final channelRoomId = int.tryParse(widget.chatId) ??
            int.tryParse(widget.chatModel?.id ?? '') ?? 0;
        final channelMessageId = int.tryParse(widget.announcement.id ?? '') ?? 0;
        await ZenoraApiClient.instance.sendSavedGifMessage(
          roomId: _discussionRoomId,
          uploadId: gif.uploadId,
          replyToId: _discussionRootMessageId,
          channelThreadChannelRoomId: channelRoomId,
          channelThreadChannelMessageId: channelMessageId,
        );
        await _pollNewThreadMessages();
        _unreferenceMessages();
        return true;
      } catch (error) {
        if (mounted) showToastMessage('Couldn’t send GIF comment. Please try again.');
        debugPrint('Thread GIF send failed: $error');
        return false;
      }
    }

    if (!_canComment) return false;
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
      replyToMessageId: replyMessage?.id ?? widget.announcement.id,
      channelThreadChannelRoomId: int.tryParse(widget.chatId) ??
          int.tryParse(widget.chatModel?.id ?? '') ?? 0,
      channelThreadChannelMessageId: int.tryParse(widget.announcement.id ?? '') ?? 0,
    );
    if (!sent) {
      showToastMessage('Failed to send GIF in this thread');
      return false;
    }
    _unreferenceMessages();
    return true;
  }

  Future<bool> _sendStickerMessage(String stickerName) async {
    if (editMessage != null) return false;
    final token = stickerName.trim();
    if (token.isEmpty) return false;

    if (_discussionRoomId > 0) {
      if (!_canComment || _discussionRootMessageId <= 0) {
        showToastMessage('You can’t comment in this discussion.');
        return false;
      }
      if (_isDiscussionGuest) {
        showToastMessage('Join the discussion group to send stickers.');
        return false;
      }
      try {
        final channelRoomId = int.tryParse(widget.chatId) ??
            int.tryParse(widget.chatModel?.id ?? '') ?? 0;
        final channelMessageId = int.tryParse(widget.announcement.id ?? '') ?? 0;
        await ZenoraApiClient.instance.sendStickerMessage(
          roomId: _discussionRoomId,
          stickerName: token,
          replyToId: _discussionRootMessageId,
          channelThreadChannelRoomId: channelRoomId,
          channelThreadChannelMessageId: channelMessageId,
        );
        await _pollNewThreadMessages();
        if (mounted) _unreferenceMessages();
        return true;
      } catch (error) {
        if (mounted) showToastMessage('Couldn’t send sticker comment. Please try again.');
        return false;
      }
    }

    if (!_canComment) return false;
    final sent = await ref.read(chattingControllerProvider).sendStickerMessage(
      chatId: chatModel.id ?? widget.chatId,
      stickerName: token,
      replyToMessageId: widget.announcement.id,
    );
    if (!sent) {
      showToastMessage('Failed to send sticker in this thread');
      return false;
    }
    if (mounted) _unreferenceMessages();
    return true;
  }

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
    if (_discussionRoomId > 0) {
      await _sendChannelDiscussionMessage(
        contentType: contentType,
        filePath: filePath,
        fileName: fileName,
        caption: caption,
        isMusic: isMusic,
        durationSeconds: durationSeconds,
        thumbnailPath: thumbnailPath,
        title: title,
        artist: artist,
        album: album,
        mime: mime,
        sizeBytes: sizeBytes,
        artworkPath: artworkPath,
        clearReplyAfterSend: clearReplyAfterSend != false,
      );
      return;
    }

    if (contentType.trim().toLowerCase() == 'file') {
      if (filePath == null || filePath.trim().isEmpty) {
        showToastMessage('Media file is missing');
        return;
      }
      final sent = await ref.read(chattingControllerProvider).sendDocumentMessage(
        chatId: chatModel.id ?? widget.chatId,
        filePath: filePath,
        fileName: fileName,
        caption: caption ?? _messageController.text,
        replyToMessageId: widget.announcement.id,
      );
      if (!sent) {
        showToastMessage('Failed to send file in this thread');
        return;
      }
      _messageController.clear();
      if (clearReplyAfterSend != false && mounted) _unreferenceMessages();
      return;
    }

    if (contentType.trim().toLowerCase() == 'video') {
      if (filePath == null || filePath.trim().isEmpty) {
        showToastMessage("Media file is missing");
        return;
      }
      final sent = await ref.read(chattingControllerProvider).sendVideoMessage(
        chatId: chatModel.id ?? widget.chatId,
        filePath: filePath,
        fileName: fileName,
        caption: caption ?? _messageController.text,
        durationSeconds: durationSeconds ?? 0,
        replyToMessageId: widget.announcement.id,
      );
      if (!sent) {
        showToastMessage("Failed to send video in this thread");
        return;
      }
      _messageController.clear();
      if (clearReplyAfterSend != false && mounted) _unreferenceMessages();
      return;
    }
    // Still-photo replies use the authenticated Zenora photo endpoint. Keep
    // the announcement as the reply parent so the message remains in this thread.
    if (contentType.trim().toLowerCase() == 'image') {
      if (filePath == null || filePath.trim().isEmpty) {
        showToastMessage("Media file is missing");
        return;
      }
      final sent = await ref.read(chattingControllerProvider).sendPhotoMessage(
        chatId: chatModel.id ?? widget.chatId,
        filePath: filePath,
        fileName: fileName,
        caption: caption ?? _messageController.text,
        replyToMessageId: widget.announcement.id,
      );
      if (!sent) {
        showToastMessage("Failed to send photo");
        return;
      }
      _messageController.clear();
      if (clearReplyAfterSend != false && mounted) _unreferenceMessages();
      return;
    }

    // Send voice replies through the authenticated Zenora voice endpoint.
    // Keep the existing thread composer and message presentation unchanged.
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
        duration: durationSeconds ?? 0,
        isMusic: isMusic,
        title: title,
        artist: artist,
        album: album,
        artworkPath: artworkPath,
        mime: mime,
        sizeBytes: sizeBytes,
      );
      await ref.read(chattingControllerProvider).sendMsg(
            content: voiceContent,
            msgType: MessageType.normal,
            contentType: MessageContentType.audio,
            chatType: ChatType.channel,
            chatModel: chatModel,
            parentMessgeId: widget.announcement.id,
            isReply: true,
            encryptionKey: chatModel.encryptionKey,
            initializationVector: chatModel.initializationVector,
          );
      _messageController.clear();
      if (clearReplyAfterSend != false && mounted) _unreferenceMessages();
      return;
    }
    // Thread replies use the same Zenora Video Note endpoint as normal chats.
    // The channel announcement remains the reply parent; regular videos and
    // other media continue through the existing Telware send path.
    if (contentType.trim().toLowerCase() == 'video_note') {
      if (filePath == null || filePath.trim().isEmpty) {
        showToastMessage("Media file is missing");
        return;
      }
      final sent = await ref.read(chattingControllerProvider).sendVideoNote(
            chatId: chatModel.id ?? widget.chatId,
            filePath: filePath,
            fileName: fileName,
            caption: caption ?? _messageController.text,
            durationSeconds: durationSeconds ?? 0,
            thumbnailPath: thumbnailPath,
            replyToMessageId: widget.announcement.id,
          );
      if (!sent) {
        showToastMessage("Failed to send video note");
        return;
      }
      _messageController.clear();
      if (clearReplyAfterSend != false && mounted) _unreferenceMessages();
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
        fileName = '$displayName ➜ ${widget.announcement.id}';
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
    print('##############3');
    print(widget.announcement);
    MessageModel newMessage = MessageModel(
      senderId: ref.read(userProvider)!.id!,
      messageContentType: messageContentType,
      content: content,
      timestamp: DateTime.now(),
      messageType: MessageType.normal,
      userStates: {},
      parentMessage: replyMessage?.id,
    );
    _messageController.clear();
    ref.read(chattingControllerProvider).sendMsg(
        content: newMessage.content!,
        msgType: newMessage.messageType,
        contentType: newMessage.messageContentType,
        chatType: ChatType.channel,
        chatModel: chatModel,
        parentMessgeId: widget.announcement.id,
        isReply: true,
        encryptionKey: chatModel.encryptionKey,
        initializationVector: chatModel.initializationVector);
    if (clearReplyAfterSend != false && mounted) _unreferenceMessages();
  }

  Future<void> _sendPhotoAlbum({
    required List<String> filePaths,
    required List<int> durationsSeconds,
    required WidgetRef ref,
    String? caption,
  }) async {
    if (_discussionRoomId > 0) {
      if (!_canComment || _discussionRootMessageId <= 0) {
        showToastMessage('You can’t comment in this discussion.');
        return;
      }
      try {
        final client = ZenoraApiClient.instance;
        final channelRoomId = int.tryParse(widget.chatId) ??
            int.tryParse(widget.chatModel?.id ?? '') ?? 0;
        final channelMessageId = int.tryParse(widget.announcement.id ?? '') ?? 0;
        if (_isDiscussionGuest) {
          // Chunk uploads require discussion-group membership in the existing
          // PHP contract. Avoid starting uploads that the server will reject.
          showToastMessage('Join the discussion group to send an album.');
          return;
        } else {
          await client.sendPhotoAlbum(
            roomId: _discussionRoomId,
            filePaths: filePaths,
            caption: caption ?? _messageController.text.trim(),
            replyToId: _discussionRootMessageId,
            durationsSeconds: durationsSeconds,
          );
        }
        _messageController.clear();
        if (mounted) _unreferenceMessages();
        await _pollNewThreadMessages();
      } catch (error) {
        if (mounted) showToastMessage('Couldn’t send album. Please try again.');
      }
      return;
    }
    final sent = await ref.read(chattingControllerProvider).sendPhotoAlbum(
      chatId: chatModel.id ?? widget.chatId,
      filePaths: filePaths,
      caption: caption ?? _messageController.text,
      replyToMessageId: widget.announcement.id,
      durationsSeconds: durationsSeconds,
    );
    if (!sent) {
      showToastMessage("Failed to send photo album");
      return;
    }
    _messageController.clear();
    if (mounted) _unreferenceMessages();
  }

  Future<void> _editMessage() async {
    final selectedMessage = editMessage;
    final messageId = selectedMessage?.id;
    final roomId = chatModel.id;
    final updatedText = _messageController.text;
    if (selectedMessage == null ||
        messageId == null ||
        messageId.trim().isEmpty ||
        roomId == null ||
        roomId.trim().isEmpty ||
        updatedText.trim().isEmpty) {
      return;
    }

    try {
      await ref.read(chattingControllerProvider).editMsg(
            messageId,
            roomId,
            updatedText,
            chatType: _discussionRoomId > 0 ? ChatType.group : ChatType.channel,
            encryptionKey: chatModel.encryptionKey,
            initializationVector: chatModel.initializationVector,
          );
      if (!mounted) return;
      _messageController.clear();
      _unreferenceMessages();
    } catch (error, stackTrace) {
      debugPrint('[Zenora thread composer] edit failed: $error\n$stackTrace');
      if (mounted) {
        showToastMessage('Could not edit comment. Please try again.');
      }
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
    if (!mounted) return;
    setState(() {
      replyMessage = null;
      editMessage = null;
    });
  }

  void _searchForText(searchText) async {
    Map<int, List<MapEntry<int, int>>> messageMatches = {};
    int numberOfMatches = 0;
    int currentMatchIndex = 0;
    List<int> messageIndices = [];
    for (int i = 0; i < chatContent.length; i++) {
      var msg = chatContent[i];
      if (msg is! MessageModel ||
          msg.messageContentType != MessageContentType.text) {
        continue;
      }
      String messageText = msg.content?.toJson()['text'] ?? "";
      List<MapEntry<int, int>> matches = kmp(messageText, searchText);
      if (matches.isNotEmpty && matches[0].value != 0) {
        numberOfMatches += 1;
        messageMatches[i] = matches;
        currentMatchIndex = i;
        messageIndices.add(i);
      }
    }

    setState(() {
      _messageIndices = messageIndices;
      _currentMatchIndex = currentMatchIndex;
      _numberOfMatches = numberOfMatches;
      _messageMatches = messageMatches;
    });
  }

  void _enableSearching() {
    setState(() {
      isSearching = true;
    });
  }

  void _toggleSearchDisplay() {
    setState(() {
      isShowAsList = !isShowAsList;
    });
  }

  void _scrollToPrevMatch() {
    if (_currentMatch == _numberOfMatches) {
      return;
    }
    _scrollController.jumpTo((_currentMatchIndex - 1) * 20.0);

    setState(() {
      _currentMatchIndex = _currentMatchIndex - 1;
      _currentMatch = _currentMatch + 1;
    });
  }

  void _scrollToNextMatch() {
    if (_currentMatch == 0) {
      return;
    }
    _scrollController.jumpTo((_currentMatchIndex + 1) * 20.0);

    setState(() {
      _currentMatchIndex = _currentMatchIndex + 1;
      _currentMatch = _currentMatch - 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    debugPrint('&*&**&**& rebuild thread screen');
    print('####################');
    print(widget.thread);
    final chats = ref.watch(chatsViewModelProvider);
    final index = chats.indexWhere((chat) => chat.id == widget.chatId);
    final ChatModel? chat = (index == -1) ? null : chats[index];
    chatModel = _discussionChatModel ?? widget.chatModel ?? chat!;
    final type = _discussionRoomId > 0 ? ChatType.group : ChatType.channel;
    final String title = _discussionRoomId > 0 ? 'Comments' : chatModel.title;
    final membersNumber = chatModel.userIds.length;
    final imageBytes = chatModel.photoBytes;
    final photo = chatModel.photo;
    final messages = _displayThreadMessages;
    final chatID = _discussionRoomId > 0 ? _discussionRoomId.toString() : chatModel.id;
    final String subtitle = chatModel.type == ChatType.private
        ? "last seen a long time ago"
        : chatModel.type == ChatType.group
            ? "$membersNumber Member${membersNumber > 1 ? "s" : ""}"
            : "$membersNumber subscribers${membersNumber > 1 ? "s" : ""}";

    _isMuted = chatModel.isMuted;
    if (chatModel.draft != null && chatModel.draft!.isNotEmpty) {
      _messageController.text = chatModel.draft ?? '';
    }
    chatContent = _generateChatContentWithDateLabels(messages);
    pinnedMessages = [widget.announcement];

    return PopScope<void>(
      canPop: !_messageSelection.isActive && !isShowAsList && !isSearching,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_messageSelection.isActive) {
          _clearMessageSelection();
        } else if (isShowAsList) {
          setState(() => isShowAsList = false);
        } else if (isSearching) {
          setState(() {
            isSearching = false;
            _messageMatches.clear();
          });
        }
      },
      child: GestureDetector(
        onTap: () {
          SystemChannels.textInput.invokeMethod('TextInput.hide');
        },
        child: Scaffold(
          appBar: !_messageSelection.isActive
              ? AppBar(
                  leading: IconButton(
                    icon: Icon(Icons.arrow_back),
                    onPressed: () {
                      if (isShowAsList) {
                        setState(() {
                          isShowAsList = false;
                        });
                      } else if (isSearching) {
                        setState(() {
                          isSearching = false;
                          _messageMatches.clear();
                        });
                      } else {
                        context.pop();
                      }
                    },
                  ),
                  title: !isSearching
                      ? GestureDetector(
                          onTap: () {
                            context.push(Routes.chatInfoScreen,
                                extra: chatModel);
                          },
                          child: Text(
                              _discussionLoading
                                  ? 'Comments'
                                  : 'Comments ($_commentCount)'),
                        )
                      : TextField(
                          key: ChatKeys.chatSearchInput,
                          autofocus: true,
                          decoration: InputDecoration(
                            hintText: 'Search',
                            hintStyle: TextStyle(
                                color: ZenoraThemeColors.of(context).secondaryText,
                                fontWeight: FontWeight.w400),
                            border: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            enabledBorder: InputBorder.none,
                          ),
                          onSubmitted: _searchForText,
                          onChanged: (value) => {
                            if (isShowAsList)
                              {
                                setState(() {
                                  isShowAsList = false;
                                })
                              }
                          },
                        ),
                  actions: [
                    if (!isSearching)
                      IconButton(
                        icon: Icon(Icons.more_vert),
                        onPressed: _showMoreSettings,
                      ),
                  ],
                )
              : AppBar(
                  backgroundColor: ZenoraThemeColors.of(context).surface,
                  leading: GestureDetector(
                    onTap: () {
                      setState(() {
                        _messageSelection.clear();
                      });
                    },
                    child: Icon(Icons.close),
                  ),
                  title: Row(
                    children: [
                      // Number
                      Text(
                        selectedMessages.length.toString(),
                        style:
                            TextStyle(color: ZenoraThemeColors.of(context).primaryText, fontSize: 18),
                      ),
                      const Spacer(),
                      // Copy icon
                      IconButton(
                        icon: Icon(Icons.copy, color: ZenoraThemeColors.of(context).primaryText),
                        onPressed: () {},
                      ),
                      // Share icon
                      IconButton(
                        icon: Icon(FontAwesomeIcons.share,
                            color: ZenoraThemeColors.of(context).primaryText),
                        onPressed: () {
                          context.push(CreateChatScreen.route);
                        },
                      ),
                      // Delete icon
                      IconButton(
                        icon: Icon(Icons.delete, color: ZenoraThemeColors.of(context).primaryText),
                        onPressed: () {
                          // TODO call delete function
                        },
                      ),
                    ],
                  ),
                ),
          body: Column(
            children: [
              const CallOverlay(),
              Expanded(
                child: Stack(
                  children: [
                    // Use the same theme wallpaper as the main chat and pinned history.
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: ZenoraThemeColors.of(context).chatWallpaperGradient,
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: SvgPicture.asset(
                        'assets/svg/default_pattern.svg',
                        fit: BoxFit.cover,
                        colorFilter: ColorFilter.mode(
                          ZenoraThemeColors.of(context).chatPatternTint,
                          BlendMode.srcIn,
                        ),
                      ),
                    ),
                    Column(
                      children: [
                        Expanded(
                          child: isShowAsList
                              ? Container(
                                  color: ZenoraThemeColors.of(context).appBackground,
                                  child: Column(
                                    children: _messageIndices.map((index) {
                                      MessageModel msg = chatContent[index];
                                      return SettingsOptionWidget(
                                        imagePath: getRandomImagePath(),
                                        text: msg.senderId,
                                        subtext:
                                            msg.content?.getContent() ?? "",
                                        onTap: () => {
                                          // TODO (Mo): Create scroll to msg
                                        },
                                      );
                                    }).toList(),
                                  ),
                                )
                              : chatContent.isEmpty
                                  ? NewChatScreenSticker(
                                      chosenAnimation: _chosenAnimation)
                                  : ChatMessagesList(
                                      messages: messages,
                                      scrollController: _scrollController,
                                      chatContent: chatContent,
                                      selectedMessageKeys: _messageSelection.keys,
                                      selectionRoomId: chatID ?? widget.chatId,
                                      type: type,
                                      messageMatches: _messageMatches,
                                      replyMessage: replyMessage,
                                      chatId: chatID,
                                      pinnedMessages: pinnedMessages,
                                      updateChatMessages:
                                          _generateChatContentWithDateLabels,
                                      onLongPress: _onLongPress,
                                      onReply: _onReply,
                                      onEdit: _onEdit,
                                      onPin: (MessageModel message) {},
                                      showExtention: false,
                                      chat: _discussionChatModel ?? chat,
                                      threadRootMessageId: _discussionRootMessageId > 0
                                          ? _discussionRootMessageId.toString()
                                          : null,
                                      alwaysShow: true,
                                    ),
                        ),
                        if (_discussionLoading)
                          LinearProgressIndicator(minHeight: 2),
                        if (!_discussionLoading && _discussionRoomId > 0 && _threadMessages.isEmpty)
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                            child: Text(
                              'No comments yet. Be the first to comment.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText, fontSize: 12),
                            ),
                          ),
                        if (replyMessage != null)
                          ReplyEditFieldHeader(
                            message: replyMessage!,
                            isReplyOrEdit: true,
                            onDiscard: () {
                              setState(() {
                                replyMessage = null;
                                editMessage = null;
                              });
                            },
                          ),
                        if (editMessage != null)
                          ReplyEditFieldHeader(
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
                        if (_messageSelection.isActive)
                          Container(
                            color: ZenoraThemeColors.of(context).surface,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 8),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  GestureDetector(
                                    onTap: () {
                                      setState(() {
                                        replyMessage = selectedMessages[0];
                                        _messageSelection.clear();
                                      });
                                    },
                                    child: Row(
                                      children: [
                                        selectedMessages.length == 1
                                            ? Icon(
                                                Icons.reply,
                                              )
                                            : const SizedBox(),
                                        const SizedBox(
                                          width: 5,
                                        ),
                                        selectedMessages.length == 1
                                            ? Text(
                                                'Reply',
                                                style: TextStyle(
                                                    color: ZenoraThemeColors.of(context).primaryText),
                                              )
                                            : const SizedBox(),
                                      ],
                                    ),
                                  ),
                                  GestureDetector(
                                    onTap: () {
                                      context.push(CreateChatScreen.route);
                                    },
                                    child: Row(
                                      children: [
                                        Icon(FontAwesomeIcons.share),
                                        SizedBox(
                                          width: 5,
                                        ),
                                        Text(
                                          'Forward',
                                          style: TextStyle(color: ZenoraThemeColors.of(context).primaryText),
                                        ),
                                      ],
                                    ),
                                  )
                                ],
                              ),
                            ),
                          )
                        else if (!isSearching)
                          BottomInputBarWidget(
                            isEditing: editMessage != null,
                            controller: _messageController,
                            audioRecorderService: _audioRecorderService,
                            recordingOverlayController: _recordingOverlayController,
                            chatID: chatID,
                            sendMessage: _sendMessage,
                            onSendSticker: _sendStickerMessage,
                            onSendGif: _sendSavedGifMessage,
                            sendAlbum: _sendPhotoAlbum,
                            unreferenceMessages: _unreferenceMessages,
                            editMessage: _editMessage,
                            notAllowedToSend: !_canComment,
                          )
                        else
                          Container(
                            color: ZenoraThemeColors.of(context).surfaceSecondary,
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
                                        backgroundColor: ZenoraThemeColors.of(context).surface,
                                        itemTextStyle: TextStyle(
                                          color: ZenoraThemeColors.of(context).primaryText,
                                          fontSize: 20,
                                          fontWeight: FontWeight.w600,
                                        ),
                                        confirm: Text(
                                          'Jump to date',
                                          style: TextStyle(
                                            color: ZenoraThemeColors.of(context).primaryAccent,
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
                                if (_numberOfMatches != 0)
                                  Text(
                                    _numberOfMatches == 0
                                        ? 'No results'
                                        : isShowAsList
                                            ? '$_numberOfMatches result${_numberOfMatches != 1 ? 's' : ''}'
                                            : '$_currentMatch of $_numberOfMatches',
                                    style: TextStyle(
                                        color: ZenoraThemeColors.of(context).primaryText,
                                        fontWeight: FontWeight.w500),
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
                                          color: ZenoraThemeColors.of(context).primaryAccent,
                                          fontSize: 16,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    if (isSearching && _numberOfMatches != 0) ...[
                      Positioned(
                        bottom: 150,
                        right: 10,
                        child: GestureDetector(
                          onTap: _scrollToPrevMatch,
                          child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: ZenoraThemeColors.of(context).divider,
                                borderRadius: BorderRadius.circular(50),
                              ),
                              child: Center(
                                child: Icon(Icons.keyboard_arrow_up_sharp),
                              )),
                        ),
                      ),
                      Positioned(
                        bottom: 90,
                        right: 10,
                        child: GestureDetector(
                          onTap: _scrollToNextMatch,
                          child: Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: ZenoraThemeColors.of(context).divider,
                                borderRadius: BorderRadius.circular(50),
                              ),
                              child: Center(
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
                  ],
                ),
              )
            ],
          )),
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
                  color: ZenoraThemeColors.of(context).secondaryText, size: 16)
            },
          ];
        }
        items.addAll([
          {'icon': Icons.search, 'text': 'Search', 'value': 'search'},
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
            backgroundColor: ZenoraThemeColors.of(context).surface,
            itemTextStyle: TextStyle(
              color: ZenoraThemeColors.of(context).primaryText,
              fontSize: 20,
              fontWeight: FontWeight.w600,
            ),
            confirm: Text(
              'Confirm',
              style: TextStyle(
                color: ZenoraThemeColors.of(context).primaryAccent,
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

  List<MessageModel> _currentSelectedMessages() {
    final roomId = chatModel.id ?? widget.chatId;
    if (roomId.isEmpty || !_messageSelection.isActive) {
      return <MessageModel>[];
    }
    final keys = _messageSelection.keys;
    return _discussionRoomId > 0 ? _threadMessages
        .where((message) => keys.contains(messageSelectionKey(roomId, message)))
        .toList(growable: false) : widget.thread
        .where((message) => keys.contains(messageSelectionKey(roomId, message)))
        .toList(growable: false);
  }

  void _clearMessageSelection() {
    if (!_messageSelection.isActive) return;
    setState(_messageSelection.clear);
  }

  void _onLongPress(MessageModel message) {
    if (_discussionRootMessageId > 0 && message.id == _discussionRootMessageId.toString()) return;
    final roomId = chatModel.id ?? widget.chatId;
    final key = messageSelectionKey(roomId, message);
    if (key.isEmpty) return;
    var limitReached = false;
    setState(() {
      final wasSelected = _messageSelection.contains(key);
      final changed = _messageSelection.toggle(key);
      limitReached = !changed && !wasSelected;
      if (!limitReached && _messageSelection.isActive) {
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

  void _onReply(MessageModel message) {
    if (_discussionRootMessageId > 0 && message.id == _discussionRootMessageId.toString()) return;
    setState(() {
      debugPrint('reply');
      replyMessage = message;
      editMessage = null;
    });
  }

  void _onEdit(MessageModel message) {
    if (_discussionRootMessageId > 0 && message.id == _discussionRootMessageId.toString()) return;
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
