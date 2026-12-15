import 'package:faker/faker.dart';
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
  Faker faker = Faker();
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
  });
}
