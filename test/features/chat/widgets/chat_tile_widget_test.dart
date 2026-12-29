import 'package:faker/faker.dart' as faker_package;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/view/widget/highlight_text_widget.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_tile_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_list_typing_indicator.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_list_media_preview.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

String extractTextFromRichText(RichText richText) {
  final textSpan = richText.text as TextSpan;
  return _extractTextSpan(textSpan);
}

String _extractTextSpan(TextSpan textSpan) {
  final buffer = StringBuffer();
  textSpan.visitChildren((span) {
    if (span is TextSpan) {
      buffer.write(span.text);
      // Recursively visit children if they exist
      if (span.children != null) {
        for (var child in span.children!) {
          buffer.write(_extractTextSpan(child as TextSpan));
        }
      }
    }
    return true; // Continue visiting
  });
  return buffer.toString();
}

void main() {
  faker_package.Faker faker = faker_package.Faker();
  group('Chat Tile Widget Tests', () {
    testWidgets("renders chat tile", (WidgetTester tester) async {
      MessageModel message = MessageModel(
        id: '1',
        senderId: '1',
        messageContentType: MessageContentType.text,
        content: TextContent('Hello'),
        timestamp: DateTime.now(),
        messageType: MessageType.normal,
        userStates: {},
      );
      const index = '0';
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: ChatTileWidget(
                key: ValueKey("${ChatKeys.chatTilePrefix.value}$index"),
                chatModel: ChatModel(
                  id: faker.guid.guid(),
                  title: 'Chat 1',
                  messages: [message],
                  userIds: [faker.guid.guid()],
                  type: ChatType.private,
                ),
                displayMessage: message,
                sentByUser: false,
                senderID: message.senderId,
                onChatSelected: (_) {},
              ),
            ),
          ),
        ),
      );

      // Allow FutureBuilder to complete
      await tester.pumpAndSettle();

      expect(find.byKey(ValueKey(ChatKeys.chatTilePrefix.value + index)),
          findsOneWidget,
          reason: 'Expected chat tile to render.');
      expect(
          find.byKey(ValueKey(ChatKeys.chatTilePrefix.value +
              index +
              ChatKeys.chatNamePostfix.value)),
          findsOneWidget,
          reason: 'Expected chat title to render.');
      expect(
          find.byKey(ValueKey(ChatKeys.chatTilePrefix.value +
              index +
              ChatKeys.chatTileDisplayTextPostfix.value)),
          findsOneWidget,
          reason: 'Expected chat message to render.');
      expect(
          find.byKey(ValueKey(ChatKeys.chatTilePrefix.value +
              index +
              ChatKeys.chatAvatarPostfix.value)),
          findsOneWidget,
          reason: 'Expected chat avatar to render.');
      expect(
          find.byKey(ValueKey(ChatKeys.chatTilePrefix.value +
              index +
              ChatKeys.chatTileDisplayTimePostfix.value)),
          findsOneWidget,
          reason: 'Expected chat time to render.');
    });

    testWidgets("renders chat tile with different chat types",
        (WidgetTester tester) async {
      MessageModel message = MessageModel(
        id: '1',
        senderId: '1',
        messageContentType: MessageContentType.text,
        content: TextContent('Hello'),
        userStates: {},
        timestamp: DateTime.now(),
        messageType: MessageType.normal,
      );
      final chats = [
        ChatModel(
          id: faker.guid.guid(),
          title: 'Chat 1',
          messages: [message],
          userIds: [faker.guid.guid()],
          type: ChatType.private,
        ),
        ChatModel(
          id: faker.guid.guid(),
          title: 'Chat 2',
          messages: [message],
          userIds: [faker.guid.guid()],
          type: ChatType.group,
        ),
        ChatModel(
          id: faker.guid.guid(),
          title: 'Chat 3',
          messages: [message],
          userIds: [faker.guid.guid()],
          type: ChatType.channel,
        ),
      ];
      var index = 0;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
                body: Column(
              children: chats.map((chat) {
                return ChatTileWidget(
                  key: ValueKey("${ChatKeys.chatTilePrefix.value}${index++}"),
                  chatModel: chat,
                  displayMessage: message,
                  sentByUser: false,
                  senderID: message.senderId,
                  senderNameOverride: 'John Doe',
                  onChatSelected: (_) {},
                );
              }).toList(),
            )),
          ),
        ),
      );

      // The chat and matching message must be visible on the very first frame,
      // before asynchronous sender-profile hydration finishes.
      for (int i = 0; i < 3; i++) {
        expect(find.byKey(ValueKey('${ChatKeys.chatTilePrefix.value}$i')),
            findsOneWidget);
        expect(
            find.byKey(ValueKey(
                '${ChatKeys.chatTilePrefix.value}$i${ChatKeys.chatTileDisplayTextPostfix.value}')),
            findsOneWidget);
      }
      final firstFrameHighlights = tester
          .widgetList<HighlightTextWidget>(find.byType(HighlightTextWidget));
      expect(
        firstFrameHighlights.where((widget) => widget.text == 'Hello'),
        hasLength(3),
        reason: 'Message preview text must be present in every first-frame result.',
      );

      // Sender hydration may finish later; the first-frame assertions above
      // guarantee the whole result row was never replaced by a skeleton.
      await tester.pumpAndSettle();

      final String content = message.content?.toJson()['text'];

      for (int i = 0; i < 3; i++) {
        expect(find.byKey(ValueKey('${ChatKeys.chatTilePrefix.value}$i')),
            findsOneWidget,
            reason: 'Expected chat tile to render.');
        expect(
            find.byKey(ValueKey(
                '${ChatKeys.chatTilePrefix.value}$i${ChatKeys.chatTileDisplayTextPostfix.value}')),
            findsOneWidget,
            reason: 'Expected chat message to render.');
      }
      Finder displayedTextFind = find.byKey(ValueKey(
          '${ChatKeys.chatTilePrefix.value}1${ChatKeys.chatTileDisplayTextPostfix.value}'));
      RichText displayedTextWidget = tester.firstWidget(displayedTextFind);
      expect(extractTextFromRichText(displayedTextWidget), 'John Doe: ',
          reason:
              'Expected sender label to render in group chat ${chats[1].type}.');
      expect(
        tester
            .widgetList<HighlightTextWidget>(find.byType(HighlightTextWidget))
            .any((widget) => widget.text == content),
        isTrue,
        reason: 'Expected the message preview content in the group tile.',
      );
      displayedTextFind = find.byKey(ValueKey(
          '${ChatKeys.chatTilePrefix.value}0${ChatKeys.chatTileDisplayTextPostfix.value}'));
      displayedTextWidget = tester.firstWidget(displayedTextFind);
      expect(extractTextFromRichText(displayedTextWidget), '',
          reason: 'Private chat previews do not show a sender prefix.');
      expect(
        tester
            .widgetList<HighlightTextWidget>(find.byType(HighlightTextWidget))
            .any((widget) => widget.text == content),
        isTrue,
        reason: 'Expected the private-chat message content.',
      );
      displayedTextFind = find.byKey(ValueKey(
          '${ChatKeys.chatTilePrefix.value}2${ChatKeys.chatTileDisplayTextPostfix.value}'));
      displayedTextWidget = tester.firstWidget(displayedTextFind);
      expect(extractTextFromRichText(displayedTextWidget), '',
          reason: 'Channel previews do not show a sender prefix.');
      expect(
        tester
            .widgetList<HighlightTextWidget>(find.byType(HighlightTextWidget))
            .any((widget) => widget.text == content),
        isTrue,
        reason: 'Expected the channel message content.',
      );
    });

    testWidgets("renders chat draft", (WidgetTester tester) async {
      MessageModel message = MessageModel(
        id: '1',
        senderId: '1',
        messageContentType: MessageContentType.text,
        content: TextContent('Hello'),
        timestamp: DateTime.now(),
        messageType: MessageType.normal,
        userStates: {},
      );
      ChatModel chat = ChatModel(
        id: faker.guid.guid(),
        title: 'Chat 1',
        messages: [message],
        userIds: [faker.guid.guid()],
        type: ChatType.private,
        draft: 'This is a draft message',
      );
      const index = '0';
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: ChatTileWidget(
                key: ValueKey("${ChatKeys.chatTilePrefix.value}$index"),
                chatModel: chat,
                displayMessage: message,
                sentByUser: false,
                senderID: message.senderId,
                onChatSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(
          find.byKey(ValueKey(ChatKeys.chatTilePrefix.value +
              index +
              ChatKeys.chatTileDisplayTextPostfix.value)),
          findsOneWidget,
          reason: 'Expected chat display text to render.');
      Finder displayedTextFind = find.byKey(ValueKey(
          '${ChatKeys.chatTilePrefix.value}$index${ChatKeys.chatTileDisplayTextPostfix.value}'));
      RichText displayedTextWidget = tester.firstWidget(displayedTextFind);
      expect(extractTextFromRichText(displayedTextWidget), 'Draft: ',
          reason: 'Expected the draft prefix to render.');
      expect(
        tester
            .widgetList<HighlightTextWidget>(find.byType(HighlightTextWidget))
            .any((widget) => widget.text == chat.draft),
        isTrue,
        reason: 'Expected the complete draft text in the highlighted preview.',
      );
    });

    testWidgets("renders message status only if it was sent by the user",
        (WidgetTester tester) async {
      MessageModel message = MessageModel(
        id: '1',
        senderId: '1',
        messageContentType: MessageContentType.text,
        content: TextContent('Hello'),
        timestamp: DateTime.now(),
        messageType: MessageType.normal,
        userStates: {},
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  ChatTileWidget(
                    key: ValueKey("${ChatKeys.chatTilePrefix.value}0"),
                    chatModel: ChatModel(
                      id: faker.guid.guid(),
                      title: 'Chat 1',
                      messages: [message],
                      userIds: [faker.guid.guid()],
                      type: ChatType.private,
                    ),
                    displayMessage: message,
                    sentByUser: true,
                    senderID: message.senderId,
                    onChatSelected: (_) {},
                  ),
                  ChatTileWidget(
                    key: ValueKey("${ChatKeys.chatTilePrefix.value}1"),
                    chatModel: ChatModel(
                      id: faker.guid.guid(),
                      title: 'Chat 1',
                      messages: [message],
                      userIds: [faker.guid.guid()],
                      type: ChatType.private,
                    ),
                    displayMessage: message,
                    sentByUser: false,
                    senderID: message.senderId,
                    onChatSelected: (_) {},
                  )
                ],
              ),
            ),
          ),
        ),
      );
      expect(
          find.byKey(ValueKey(
              '${ChatKeys.chatTilePrefix.value}0${ChatKeys.chatTileMessageStatusPostfix.value}')),
          findsOneWidget,
          reason: 'Expected message status to render if sent by user.');
      expect(
          find.byKey(ValueKey(
              '${ChatKeys.chatTilePrefix.value}1${ChatKeys.chatTileMessageStatusPostfix.value}')),
          findsNothing,
          reason: 'Expected message status not to render if not sent by user.');
    });

    testWidgets('renders Telegram-style voice, music, video-note and forward labels',
        (WidgetTester tester) async {
      final messages = <MessageModel>[
        MessageModel(
          id: 'voice',
          senderId: '7',
          messageType: MessageType.normal,
          messageContentType: MessageContentType.audio,
          content: AudioContent(isMusic: false, fileName: 'voice_123.ogg'),
          timestamp: DateTime.now(),
          userStates: {},
        ),
        MessageModel(
          id: 'music',
          senderId: '7',
          messageType: MessageType.normal,
          messageContentType: MessageContentType.audio,
          content: AudioContent(
            isMusic: true,
            title: 'Night Drive',
            artist: 'Zenora Artist',
            fileName: 'track.mp3',
            artworkUrl: 'https://zenora.test/music-cover.webp',
          ),
          timestamp: DateTime.now(),
          userStates: {},
        ),
        MessageModel(
          id: 'video-note',
          senderId: '7',
          messageType: MessageType.normal,
          messageContentType: MessageContentType.video,
          content: VideoContent(isVideoNote: true, fileName: 'round-video.mp4'),
          timestamp: DateTime.now(),
          userStates: {},
        ),
        MessageModel(
          id: 'forward',
          senderId: '7',
          messageType: MessageType.forward,
          messageContentType: MessageContentType.text,
          content: TextContent('Forwarded text'),
          timestamp: DateTime.now(),
          userStates: {},
          isForward: true,
          forwardedFromName: 'Original author',
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: ListView(
                children: messages.asMap().entries.map((entry) {
                  final index = entry.key;
                  final message = entry.value;
                  return ChatTileWidget(
                    key: ValueKey('${ChatKeys.chatTilePrefix.value}$index'),
                    chatModel: ChatModel(
                      id: 'room-$index',
                      title: 'Chat $index',
                      messages: <MessageModel>[message],
                      userIds: const <String>['7'],
                      type: ChatType.private,
                    ),
                    displayMessage: message,
                    sentByUser: false,
                    senderID: message.senderId,
                    senderNameOverride: 'Sender',
                    onChatSelected: (_) {},
                  );
                }).toList(),
              ),
            ),
          ),
        ),
      );

      final labels = tester
          .widgetList<HighlightTextWidget>(find.byType(HighlightTextWidget))
          .map((widget) => widget.text)
          .toList();
      expect(labels, contains('Voice message'));
      expect(labels, contains('🎧 Night Drive — Zenora Artist'));
      final musicPreview = tester.widget<ChatListMediaPreview>(
        find.byType(ChatListMediaPreview),
      );
      expect(
        musicPreview.imageUrls,
        contains('https://zenora.test/music-cover.webp'),
        reason: 'Music artwork, not the audio file URL, is used as the list thumbnail.',
      );
      expect(labels, contains('Video message'));

      final forwardedRichText = tester.widget<RichText>(find.byKey(ValueKey(
        '${ChatKeys.chatTilePrefix.value}3${ChatKeys.chatTileDisplayTextPostfix.value}',
      )));
      expect(
        (forwardedRichText.text as TextSpan).toPlainText(),
        contains('Forwarded from Original author'),
      );
    });

    testWidgets('reaction icon color matches the message preview text color',
        (WidgetTester tester) async {
      final message = MessageModel(
        id: '91',
        senderId: '18',
        messageType: MessageType.normal,
        messageContentType: MessageContentType.video,
        content: VideoContent(fileName: 'clip.mp4'),
        timestamp: DateTime.now(),
        userStates: <String, MessageState>{},
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: ChatTileWidget(
                key: const ValueKey('chat-tile-reaction-color'),
                chatModel: ChatModel(
                  id: 'room-91',
                  title: 'Video chat',
                  messages: <MessageModel>[message],
                  userIds: const <String>['7'],
                  type: ChatType.private,
                  unreadReactionCount: 1,
                ),
                displayMessage: message,
                sentByUser: false,
                senderID: message.senderId,
                onChatSelected: (_) {},
              ),
            ),
          ),
        ),
      );

      final previewText = tester.widget<HighlightTextWidget>(
        find.descendant(
          of: find.byKey(ValueKey(
            'chat-tile-reaction-color${ChatKeys.chatTileDisplayTextPostfix.value}',
          )),
          matching: find.byType(HighlightTextWidget),
        ),
      );
      final reactionIcon = tester.widget<Icon>(
        find.byKey(const ValueKey(
          'chat-tile-reaction-color-chat-tile-reaction-icon',
        )),
      );

      expect(previewText.normalStyle?.color, Palette.accent);
      expect(
        reactionIcon.color,
        previewText.normalStyle?.color,
        reason: 'Reaction heart and the message preview text use one color.',
      );
    });

    testWidgets('renders live typing with combined mention/reply and reaction counts',
        (WidgetTester tester) async {
      final message = MessageModel(
        id: '90',
        senderId: '18',
        messageType: MessageType.normal,
        messageContentType: MessageContentType.text,
        content: TextContent('Previous message'),
        timestamp: DateTime.now(),
        userStates: <String, MessageState>{},
      );
      const keyValue = 'chat-tile-typing-alerts';
      const themeColor = Color(0xFF3390EC);

      Widget buildTypingTile(String typingText) => ProviderScope(
            child: MaterialApp(
              theme: ThemeData(
                colorScheme: ColorScheme.light(primary: themeColor),
              ),
              home: Scaffold(
                body: ChatTileWidget(
                  key: const ValueKey(keyValue),
                  chatModel: ChatModel(
                    id: 'room-90',
                    title: 'Group',
                    messages: <MessageModel>[message],
                    userIds: const <String>['7'],
                    type: ChatType.group,
                    typingText: typingText,
                    unreadMessagesCount: 0,
                    isMentioned: true,
                    unreadMentionsCount: 2,
                    unreadRepliesCount: 3,
                    unreadReactionCount: 4,
                  ),
                  displayMessage: message,
                  sentByUser: false,
                  senderID: message.senderId,
                  senderNameOverride: 'Ali',
                  onChatSelected: (_) {},
                ),
              ),
            ),
          );

      await tester.pumpWidget(buildTypingTile('Ali is typing...'));

      expect(
        tester
            .widgetList<HighlightTextWidget>(find.byType(HighlightTextWidget))
            .any((widget) => widget.text == 'Ali is typing'),
        isTrue,
        reason: 'The typist name is visible without a static ellipsis.',
      );
      expect(find.byType(ChatListTypingIndicator), findsOneWidget);
      expect(
        tester.widget<Text>(
          find.byKey(const ValueKey('$keyValue-chat-tile-mention-reply-count')),
        ).data,
        '5',
        reason: 'Mention and Reply share the same @ counter.',
      );
      expect(
        tester.widget<Text>(
          find.byKey(const ValueKey('$keyValue-chat-tile-reaction-count')),
        ).data,
        '4',
      );
      expect(
        find.byKey(const ValueKey('$keyValue-chat-tile-reaction-notification')),
        findsOneWidget,
      );
      final typingIndicator =
          tester.widget<ChatListTypingIndicator>(find.byType(ChatListTypingIndicator));
      expect(typingIndicator.color, themeColor);

      await tester.pumpWidget(buildTypingTile('Ali and Sara are typing...'));
      expect(
        tester
            .widgetList<HighlightTextWidget>(find.byType(HighlightTextWidget))
            .any((widget) => widget.text == 'Ali and Sara are typing'),
        isTrue,
        reason: 'Two active typists retain both names and use the plural label.',
      );

      await tester.pumpWidget(
        buildTypingTile('Ali, Sara and 2 others are typing...'),
      );
      expect(
        tester
            .widgetList<HighlightTextWidget>(find.byType(HighlightTextWidget))
            .any((widget) => widget.text == 'Ali, Sara and 2 others are typing'),
        isTrue,
        reason: 'More than two typists preserve the web list summary.',
      );

      await tester.pumpWidget(buildTypingTile('is typing...'));
      expect(
        tester
            .widgetList<HighlightTextWidget>(find.byType(HighlightTextWidget))
            .any((widget) => widget.text == 'is typing'),
        isTrue,
        reason: 'A private chat typing signal without a name is rendered once.',
      );

      await tester.pump(const Duration(milliseconds: 220));
      expect(tester.takeException(), isNull);
    });
  });
}
