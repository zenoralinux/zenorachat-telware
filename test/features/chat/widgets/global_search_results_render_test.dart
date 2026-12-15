import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/view/screens/create_chat_screen.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_tile_widget.dart';
import 'package:telware_cross_platform/core/view/widget/highlight_text_widget.dart';
import 'package:telware_cross_platform/features/home/models/home_state.dart';
import 'package:telware_cross_platform/features/home/view_model/home_view_model.dart';

UserModel _testUser() => UserModel(
      username: 'milad',
      screenFirstName: 'Milad',
      screenLastName: '',
      email: '',
      status: 'online',
      bio: '',
      maxFileSize: 0,
      automaticDownloadEnable: false,
      lastSeenPrivacy: '',
      readReceiptsEnablePrivacy: false,
      storiesPrivacy: '',
      picturePrivacy: '',
      invitePermissionsPrivacy: '',
      phone: '',
      id: '1',
    );

MessageModel _searchMessage(
  String id,
  MessageContentType contentType,
  MessageContent content,
) {
  return MessageModel(
    id: id,
    senderId: '42',
    messageType: MessageType.normal,
    messageContentType: contentType,
    content: content,
    timestamp: DateTime(2026, 12, 15, 12),
    userStates: <String, MessageState>{},
    searchSenderDisplayName: 'Ali Sender',
    searchSenderUsername: 'ali_sender',
  );
}

ChatModel _messageResult(String id, MessageModel message) => ChatModel(
      id: id,
      title: 'Ali result $id',
      userIds: const <String>['1', '42'],
      type: ChatType.group,
      messages: <MessageModel>[message],
    );

ChatModel _roomResult(String id, String title, ChatType type) => ChatModel(
      id: id,
      title: title,
      userIds: const <String>[],
      type: type,
      messages: <MessageModel>[],
    );

void main() {
  testWidgets(
    'global search renders fixed-label message kinds and keeps tab scrollables independent',
    (tester) async {
      tester.view.physicalSize = const Size(800, 420);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = ProviderContainer(
        overrides: [
          userProvider.overrideWith((ref) => _testUser()),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: CreateChatScreen()),
        ),
      );
      await tester.pump();

      final searchField = tester.widget<TextField>(find.byType(TextField));
      searchField.controller!.text = 'ali';

      final resultMessages = <ChatModel>[
        _messageResult(
          'gif-room',
          _searchMessage(
            'gif-message',
            MessageContentType.GIF,
            GIFContent(fileName: 'ali animated image'),
          ),
        ),
        _messageResult(
          'sticker-room',
          _searchMessage(
            'sticker-message',
            MessageContentType.sticker,
            StickerContent(fileName: 'ali sticker'),
          ),
        ),
        _messageResult(
          'emoji-room',
          _searchMessage(
            'emoji-message',
            MessageContentType.emoji,
            EmojiContent(fileName: 'ali emoji'),
          ),
        ),
        _messageResult(
          'call-room',
          _searchMessage(
            'call-message',
            MessageContentType.call,
            TextContent('ali call'),
          ),
        ),
      ];

      container.read(homeViewModelProvider.notifier).state = HomeState(
        searchResults: resultMessages,
        groupsGlobalSearchResults: <ChatModel>[
          _roomResult('group-room', 'Ali group', ChatType.group),
        ],
        channelsGlobalSearchResults: <ChatModel>[
          _roomResult('channel-room', 'Ali channel', ChatType.channel),
        ],
        activeSearchQuery: 'ali',
        isSearchLoading: false,
      );

      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(ChatTileWidget), findsWidgets);
      final renderedSearchText = tester
          .widgetList<HighlightTextWidget>(
            find.byType(HighlightTextWidget),
          )
          .map((widget) => widget.text)
          .toList(growable: false);
      expect(renderedSearchText, contains('Ali group'));
      expect(renderedSearchText, contains('Ali channel'));

      // Both Chats and Channels have populated results and may be alive
      // together in TabBarView's neighbouring-page cache.
      await tester.tap(find.text('Channels').first);
      await tester.pump();
      // Inspect the transition frame: both populated pages are mounted while
      // the horizontal tab animation is in progress, before the tab-change
      // debounce can issue another API search.
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.takeException(), isNull);

      final scrollViews = tester
          .widgetList<SingleChildScrollView>(
            find.byType(SingleChildScrollView),
          )
          .toList(growable: false);
      expect(
        scrollViews.length,
        greaterThan(1),
        reason: 'Chats and Channels should both be mounted during the tab transition.',
      );
      final attachedControllers = scrollViews
          .map((scrollView) => scrollView.controller)
          .whereType<ScrollController>()
          .toList(growable: false);
      expect(attachedControllers, hasLength(scrollViews.length));
      expect(
        attachedControllers.toSet().length,
        attachedControllers.length,
        reason: 'Each populated search tab must own a separate controller.',
      );
    },
  );
}
