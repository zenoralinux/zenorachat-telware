import 'dart:io';
import 'package:audio_waveforms/audio_waveforms.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:intl/intl.dart';
import 'package:collection/collection.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/view/widget/lottie_viewer.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/providers/chat_provider.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/chat/view/widget/date_label_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/message_tile_widget.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_option_widget.dart';

class PinnedMessagesScreen extends ConsumerStatefulWidget {
  static const String route = '/pinned_messages_screen';
  final String chatId;
  final ChatModel? chatModel;
  final List<MessageModel>? forwardedMessages;

  const PinnedMessagesScreen(
      {super.key, this.chatId = "", this.chatModel, this.forwardedMessages});

  @override
  ConsumerState<PinnedMessagesScreen> createState() => _PinnedMessagesScreen();
}

class _PinnedMessagesScreen extends ConsumerState<PinnedMessagesScreen>
    with WidgetsBindingObserver {
  List<dynamic> chatContent = [];
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late String _chosenAnimation = 'assets/json/passcode_lock.json';
  MessageModel? replyMessage;
  List<MessageModel> selectedMessages = [];
  List<MessageModel> pinnedMessages = [];
  int indexInPinnedMessage = 0;

  late ChatModel? chatModel;
  bool isSearching = false;
  bool isShowAsList = false;

  // ignore: prefer_final_fields

  // ignore: unused_field
  final int _currentMatchIndex = 0;
  final Map<int, List<MapEntry<int, int>>> _messageMatches = {};
  final Map<String, GlobalKey> _pinnedMessageKeys = <String, GlobalKey>{};
  final List<int> _messageIndices = [];
  List<Map<String, dynamic>> _serverPins = <Map<String, dynamic>>[];
  bool _isMutatingPin = false;

  //---------------------------------Recording--------------------------------
  // TODO: This works only on mobile if you tried to run it on web it will throw an error


  final PlayerController _playerController = PlayerController();
  String? musicFile;
  bool isRecording = false;
  bool isRecordingCompleted = false;
  bool isRecordingLocked = false;
  bool isRecordingPaused = false;
  bool isLoading = true;
  bool isTextEmpty = true;
  final lockPath = "assets/json/passcode_lock.json";
  String? path;
  late Directory appDirectory;

  late ChatType type;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      chatModel = widget.chatModel ?? ref.read(chatProvider(widget.chatId));
      final activeChat = chatModel;
      if (activeChat == null) return;
      _messageController.text = activeChat.draft ?? "";
      type = activeChat.type;
      _chosenAnimation = lockPath;
      await _loadPinnedMessages();
      _scrollToBottom();
      if (widget.forwardedMessages != null) {
        _sendForwardedMessages();
      }
    });
    _scrollToBottom();
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose(); // Dispose of the ScrollController
    _playerController.dispose();
    WidgetsBinding.instance.removeObserver(this); // Remove the observer
    super.dispose();
  }

  void _updateChatMessages(List<MessageModel> messages) async {
    _generateChatContentWithDateLabels(messages).then((content) {
      setState(() {
        chatContent = content;
      });
    });
  }


  static Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  static int _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse((value ?? '').toString()) ?? 0;
  }

  Future<void> _loadMissingPinnedMessages(Set<int> targetIds) async {
    final activeChatId = chatModel?.id ?? widget.chatId;
    if (activeChatId.isEmpty || targetIds.isEmpty) return;

    final controller = ref.read(chattingControllerProvider);
    final initialChat = ref.read(chatProvider(activeChatId)) ?? widget.chatModel;
    if (initialChat == null) return;
    var current = initialChat;

    if (current.messages.isEmpty) {
      await controller.loadOldMsgs(
        chatId: activeChatId,
        count: 200,
        pageMsgId: '',
      );
      current = ref.read(chatProvider(activeChatId)) ?? current;
    }

    var previousOldest = -1;
    var previousCount = -1;
    for (var attempt = 0; attempt < 30; attempt++) {
      final loadedIds = current.messages
          .map((message) => int.tryParse(message.id ?? '') ?? 0)
          .where((id) => id > 0)
          .toSet();
      if (targetIds.every(loadedIds.contains)) break;

      final knownIds = loadedIds.toList()..sort();
      if (knownIds.isEmpty) break;
      final oldestId = knownIds.first;
      if (oldestId == previousOldest &&
          current.messages.length <= previousCount) {
        break;
      }
      previousOldest = oldestId;
      previousCount = current.messages.length;
      if (current.nextPage == ChatModel.noMoreHistoryCursor) break;

      await controller.loadOldMsgs(
        chatId: activeChatId,
        count: 200,
        pageMsgId: oldestId.toString(),
      );
      final refreshed = ref.read(chatProvider(activeChatId));
      if (refreshed == null || refreshed.messages.length <= previousCount) {
        break;
      }
      current = refreshed;
    }
  }

  MessageModel _messageFromPinnedRow(
    Map<String, dynamic> row,
    ZenoraApiClient client,
  ) {
    final messageId = _asInt(row['message_id']);
    final senderId = _asInt(row['user_id']).toString();
    final rawKind = (row['media_kind'] ?? 'text').toString().toLowerCase();
    final fileUrl = client.resolvePublicUrl(row['file_url']);
    final thumbUrl = client.resolvePublicUrl(
      row['message_thumbnail_url'] ?? row['thumbnail_url'],
    );
    final downloadUrl = client.mediaDownloadUrlFromPublicUrl(row['file_url']);
    final fileName = (row['original_name'] ?? '').toString();
    final body = (row['body'] ?? '').toString();
    final mime = (row['mime'] ?? '').toString();
    final duration =
        double.tryParse((row['duration'] ?? '').toString())?.floor() ?? 0;
    final sizeBytes = _asInt(row['size_bytes']);
    late MessageContentType contentType;
    late MessageContent content;

    switch (rawKind) {
      case 'photo':
      case 'image':
      case 'album':
        contentType = MessageContentType.image;
        final rawItems = row['media_items'] is List
            ? (row['media_items'] as List)
            : <dynamic>[];
        final items = rawItems.map((value) {
          final item = _asMap(value);
          return <String, dynamic>{
            'uploadId': _asInt(item['upload_id']),
            'fileName': (item['original_name'] ?? 'Media').toString(),
            'mime': (item['mime'] ?? 'application/octet-stream').toString(),
            'mediaKind': (item['media_kind'] ?? 'photo').toString(),
            'duration': _asInt(item['media_duration']),
            'sizeBytes': _asInt(item['size_bytes']),
            'width': _asInt(item['media_width'] ?? item['image_width']),
            'height': _asInt(item['media_height'] ?? item['image_height']),
            'storedName': (item['stored_name'] ?? '').toString(),
            'fileUrl': client.resolvePublicUrl(item['file_url']),
            'thumbnailUrl': client.resolvePublicUrl(
              item['message_thumbnail_url'] ?? item['thumbnail_url'],
            ),
            'downloadUrl': client.mediaDownloadUrlFromPublicUrl(item['file_url']),
            'filePath': '',
          };
        }).toList();
        content = ImageContent(
          mediaUrl: fileUrl.isNotEmpty ? fileUrl : (thumbUrl.isEmpty ? null : thumbUrl),
          thumbnailUrl: thumbUrl.isEmpty ? null : thumbUrl,
          downloadUrl: downloadUrl.isEmpty ? null : downloadUrl,
          uploadId: _asInt(row['upload_id']),
          mime: mime.isEmpty ? null : mime,
          sizeBytes: sizeBytes,
          fileName: fileName.isEmpty ? 'Photo' : fileName,
          caption: body,
          mediaItems: items.isEmpty ? null : items,
        );
        break;
      case 'video':
      case 'video_note':
        contentType = MessageContentType.video;
        content = VideoContent(
          mediaUrl: fileUrl.isEmpty ? null : fileUrl,
          thumbnailUrl: thumbUrl.isEmpty ? null : thumbUrl,
          downloadUrl: downloadUrl.isEmpty ? null : downloadUrl,
          duration: duration > 0 ? duration : null,
          isVideoNote: rawKind == 'video_note',
          caption: body.isEmpty ? null : body,
          fileName: fileName.isEmpty ? 'video.mp4' : fileName,
          uploadId: _asInt(row['upload_id']),
          mime: mime.isEmpty ? 'video/mp4' : mime,
          sizeBytes: sizeBytes,
        );
        break;
      case 'voice':
      case 'music':
      case 'audio':
        contentType = MessageContentType.audio;
        content = AudioContent(
          mediaUrl: fileUrl.isEmpty ? null : fileUrl,
          downloadUrl: downloadUrl.isEmpty ? null : downloadUrl,
          duration: duration > 0 ? duration : null,
          isMusic: rawKind == 'music',
          title: (row['audio_title'] ?? '').toString(),
          artist: (row['audio_artist'] ?? '').toString(),
          artworkUrl: client.resolvePublicUrl(row['artwork_url']).isEmpty
              ? null
              : client.resolvePublicUrl(row['artwork_url']),
          fileName: fileName.isEmpty
              ? (rawKind == 'music' ? 'music.audio' : 'voice.audio')
              : fileName,
          mime: mime.isEmpty ? null : mime,
          sizeBytes: sizeBytes,
          uploadId: _asInt(row['upload_id']),
        );
        break;
      case 'gif':
        contentType = MessageContentType.GIF;
        content = GIFContent(
          mediaUrl: fileUrl.isEmpty ? null : fileUrl,
          fileName: fileName.isEmpty ? 'GIF' : fileName,
        );
        break;
      case 'sticker':
        contentType = MessageContentType.sticker;
        content = StickerContent(
          mediaUrl: fileUrl.isEmpty ? null : fileUrl,
          fileName: fileName.isEmpty ? body : fileName,
        );
        break;
      case 'document':
      case 'file':
        contentType = MessageContentType.file;
        content = DocumentContent(
          mediaUrl: fileUrl.isEmpty ? null : fileUrl,
          fileName: fileName.isEmpty ? 'Document' : fileName,
        );
        break;
      default:
        contentType = MessageContentType.text;
        content = TextContent(body);
    }

    return MessageModel(
      id: messageId.toString(),
      senderId: senderId,
      messageType: MessageType.normal,
      messageContentType: contentType,
      content: content,
      timestamp: DateTime.tryParse((row['created_at'] ?? '').toString()) ??
          DateTime.now(),
      userStates: <String, MessageState>{},
      isPinned: true,
    );
  }

  Future<void> _loadPinnedMessages() async {
    final activeChat = chatModel ??
        widget.chatModel ??
        ref.read(chatProvider(widget.chatId));
    final roomId = int.tryParse(activeChat?.id ?? widget.chatId) ?? 0;
    if (roomId <= 0) return;

    if (mounted) setState(() => isLoading = true);
    final client = ZenoraApiClient.instance;
    try {
      final payload = await client.fetchPinnedMessages(roomId: roomId);
      final rawPins = (payload['pinned_messages'] as List)
          .map(_asMap)
          .where((row) =>
              _asInt(row['pin_id']) > 0 && _asInt(row['message_id']) > 0)
          .toList();
      final targetIds = rawPins
          .map((row) => _asInt(row['message_id']))
          .where((id) => id > 0)
          .toSet();

      await _loadMissingPinnedMessages(targetIds);
      final refreshedChat =
          ref.read(chatProvider(activeChat?.id ?? widget.chatId)) ?? activeChat;
      final byId = <String, MessageModel>{
        for (final message in (refreshedChat?.messages ?? <MessageModel>[]))
          if ((message.id ?? '').isNotEmpty) message.id!: message,
      };

      final uniqueMessages = <String, MessageModel>{};
      for (final row in rawPins) {
        final id = _asInt(row['message_id']).toString();
        final message =
            byId[id]?.copyWith(isPinned: true) ?? _messageFromPinnedRow(row, client);
        uniqueMessages.putIfAbsent(id, () => message);
      }
      final messages = uniqueMessages.values.toList()
        ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
      final content = await _generateChatContentWithDateLabels(messages);
      final indices = <int>[];
      for (var index = 0; index < content.length; index++) {
        if (content[index] is MessageModel) indices.add(index);
      }

      if (!mounted) return;
      setState(() {
        _serverPins = rawPins;
        pinnedMessages = messages;
        chatContent = content;
        _messageIndices
          ..clear()
          ..addAll(indices);
        isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      final fallback = refreshedMessagesFromLocal();
      final content = await _generateChatContentWithDateLabels(fallback);
      setState(() {
        pinnedMessages = fallback;
        chatContent = content;
        _messageIndices
          ..clear()
          ..addAll(List<int>.generate(content.length, (index) => index)
              .where((index) => content[index] is MessageModel));
        isLoading = false;
      });
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('Failed to sync pinned messages: $error')),
      );
    }
  }

  List<MessageModel> refreshedMessagesFromLocal() {
    final current = widget.chatModel ??
        (widget.chatId.isNotEmpty ? ref.read(chatProvider(widget.chatId)) : null);
    return (current?.messages ?? <MessageModel>[])
        .where((message) => message.isPinned)
        .toList();
  }

  Future<void> _togglePin(MessageModel message) async {
    final messageId = int.tryParse(message.id ?? '') ?? 0;
    final roomId = int.tryParse(chatModel?.id ?? widget.chatId) ?? 0;
    if (messageId <= 0 || roomId <= 0 || _isMutatingPin) return;

    setState(() => _isMutatingPin = true);
    try {
      final client = ZenoraApiClient.instance;
      final contextPayload =
          await client.fetchMessagePinContext(messageId: messageId);
      final pins = (contextPayload['pins'] as List? ?? <dynamic>[])
          .map(_asMap)
          .toList();
      if (pins.isNotEmpty) {
        await client.unpinMessage(
          pinId: _asInt(pins.first['pin_id']),
          roomId: roomId,
        );
      } else {
        if (contextPayload['can_pin'] != true) {
          throw const ZenoraApiException('PIN_FORBIDDEN', 403);
        }
        final scopes = (contextPayload['allowed_scopes'] as List? ?? <dynamic>[])
            .map((scope) => scope.toString())
            .where((scope) => scope.isNotEmpty)
            .toList();
        if (scopes.isEmpty) {
          throw const ZenoraApiException('PIN_SCOPE_REQUIRED', 422);
        }
        await client.pinMessage(
          messageId: messageId,
          scope: scopes.first,
          notifyMembers: true,
        );
      }
      await _loadPinnedMessages();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text('Pin update failed: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _isMutatingPin = false);
    }
  }

  Future<void> _unpinAllMessages() async {
    final roomId = int.tryParse(chatModel?.id ?? widget.chatId) ?? 0;
    if (roomId <= 0 || _serverPins.isEmpty || _isMutatingPin) return;

    setState(() => _isMutatingPin = true);
    var removed = 0;
    var failed = 0;
    for (final pin in _serverPins) {
      final pinId = _asInt(pin['pin_id']);
      if (pinId <= 0) continue;
      try {
        final result = await ZenoraApiClient.instance.unpinMessage(
          pinId: pinId,
          roomId: roomId,
        );
        if (result['removed'] == true) removed++;
      } catch (_) {
        failed++;
      }
    }
    await _loadPinnedMessages();
    if (mounted && failed > 0) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            'Removed $removed pins; $failed could not be removed due to permissions or network errors.',
          ),
        ),
      );
    }
    if (mounted) setState(() => _isMutatingPin = false);
  }

  void _jumpToPinnedMessage(MessageModel message) {
    final messageId = message.id ?? '';
    if (messageId.isEmpty) return;
    final targetKey = _pinnedMessageKeys[messageId];
    if (targetKey == null) return;

    setState(() {
      isShowAsList = false;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final targetContext = targetKey.currentContext;
      if (targetContext == null || !mounted) return;
      Scrollable.ensureVisible(
        targetContext,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeInOut,
        alignment: 0.18,
      );
    });
  }

  Future<List<dynamic>> _generateChatContentWithDateLabels(
      List<MessageModel> messages) async {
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
      _scrollToBottom();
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

  // Scroll the chat view to the bottom
  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  // Send the Forwarded Messages
  void _sendForwardedMessages() {
    for (MessageModel message in widget.forwardedMessages!) {
      ref.read(chattingControllerProvider).sendMsg(
            content: TextContent(message.content as String),
            msgType: MessageType.normal,
            contentType: MessageContentType.text,
            chatType: ChatType.private,
            chatModel: widget.chatModel,
            encryptionKey: widget.chatModel?.encryptionKey,
            initializationVector: widget.chatModel?.initializationVector
          );
      _messageController.clear();
      List<MessageModel> messages =
          ref.watch(chatProvider(widget.chatId))?.messages ?? [];
      _updateChatMessages(messages);
    }
  }

  @override
  Widget build(BuildContext context) {
    final chatModel =
        widget.chatModel ?? ref.watch(chatProvider(widget.chatId))!;
    final type = chatModel.type;
    var messagesIndex = 0;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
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
              Navigator.pop(context);
            }
          },
        ),
        title: Text('${_serverPins.length} Pinned Messages'),
      ),
      body: Stack(
        children: [
          // Chat content area (with background SVG)
          Positioned.fill(
            child: SvgPicture.asset(
              'assets/svg/default_pattern.svg',
              fit: BoxFit.cover,
              colorFilter: const ColorFilter.mode(
                Palette.trinary,
                BlendMode.srcIn,
              ),
            ),
          ),
          Column(
            children: [
              Expanded(
                child: isShowAsList
                    ? Container(
                        color: Palette.background,
                        child: Column(
                          children: _messageIndices.map((index) {
                            MessageModel msg = chatContent[index];
                            return SettingsOptionWidget(
                              imagePath: getRandomImagePath(),
                              text: msg.senderId,
                              subtext: msg.content?.getContent() ?? "",
                              onTap: () => _jumpToPinnedMessage(msg),
                            );
                          }).toList(),
                        ),
                      )
                    : isLoading
                        ? const Center(child: CircularProgressIndicator())
                        : chatContent.isEmpty
                        ? Center(
                            child: Container(
                              width: 210,
                              margin:
                                  const EdgeInsets.symmetric(horizontal: 24.0),
                              padding: const EdgeInsets.all(22.0),
                              decoration: BoxDecoration(
                                color: const Color.fromRGBO(4, 86, 57, 0.30),
                                borderRadius: BorderRadius.circular(16.0),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Colors.black26,
                                    blurRadius: 4.0,
                                    offset: Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  const Text(
                                    'No messages here yet...',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                      color: Palette.primaryText,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 10),
                                  const Text(
                                    'Send a message or tap the greeting below.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 14,
                                      color: Palette.primaryText,
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                  LottieViewer(
                                    path: _chosenAnimation,
                                    width: 100,
                                    height: 100,
                                    isLooping: true,
                                  ),
                                ],
                              ),
                            ),
                          )
                        : SingleChildScrollView(
                            controller:
                                _scrollController, // Use the ScrollController
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 10),
                              child: Column(
                                children: chatContent.mapIndexed((index, item) {
                                  if (item is DateLabelWidget) {
                                    return item;
                                  } else if (item is MessageModel) {
                                    return Row(
                                      mainAxisAlignment: item.senderId ==
                                              ref.read(userProvider)!.id
                                          ? selectedMessages.isNotEmpty
                                              ? MainAxisAlignment.spaceBetween
                                              : MainAxisAlignment.end
                                          : MainAxisAlignment.start,
                                      children: [
                                        if (selectedMessages
                                            .isNotEmpty) // Show check icon only if selected
                                          Container(
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                  color: Colors.white,
                                                  width: 1), // White border
                                            ),
                                            child: CircleAvatar(
                                              radius: 12,
                                              backgroundColor: selectedMessages
                                                          .contains(item) ==
                                                      true
                                                  ? Colors.green
                                                  : Colors.transparent,
                                              child: selectedMessages
                                                          .contains(item) ==
                                                      true
                                                  ? const Icon(Icons.check,
                                                      color: Colors.white,
                                                      size: 16)
                                                  : const SizedBox(),
                                            ),
                                          ),
                                        if (selectedMessages.contains(item))
                                          const SizedBox(width: 10),
                                        MessageTileWidget(
                                          key: _pinnedMessageKeys.putIfAbsent(
                                            item.id ?? 'pinned-message-${messagesIndex++}',
                                            GlobalKey.new,
                                          ),
                                          chatId: chatModel.id ?? '',
                                          messageModel: item,
                                          isSentByMe: item.senderId ==
                                              ref.read(userProvider)!.id,
                                          showInfo: type == ChatType.group,
                                          highlights: _messageMatches[index] ??
                                              const [MapEntry(0, 0)],
                                          onReply: (message) {
                                            setState(() {
                                              replyMessage = message;
                                            });
                                          },
                                          onEdit: (_) {},
                                          onPin: (message) => _togglePin(message),
                                          onPress: selectedMessages.isEmpty
                                              ? null
                                              : () {},
                                          onLongPress: (message) {
                                            setState(() {
                                              replyMessage = null;
                                              selectedMessages.contains(message)
                                                  ? selectedMessages
                                                      .remove(message)
                                                  : selectedMessages
                                                      .add(message);
                                            });
                                          },
                                          onDownloadTap: (String? filePath) {},
                                        ),
                                      ],
                                    );
                                  } else {
                                    return const SizedBox.shrink();
                                  }
                                }).toList(),
                              ),
                            ),
                          ),
              ),
              GestureDetector(
                onTap: _unpinAllMessages,
                child: Container(
                    width: double.infinity,
                    color: Palette.secondary,
                    child: const Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 10),
                        child: Text(
                          'UNPIN ALL MESSAGES',
                          style: TextStyle(color: Palette.primary),
                        ),
                      ),
                    )),
              )
            ],
          ),
        ],
      ),
    );
  }
}