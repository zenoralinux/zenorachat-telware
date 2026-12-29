import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/view/widget/announcement_message_extention.dart';
import 'package:telware_cross_platform/features/chat/view/widget/message_tile_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sender_name_widget.dart';

MessageModel _channelPost({int count = 0}) => MessageModel(
      id: '100',
      senderId: '7',
      messageType: MessageType.normal,
      messageContentType: MessageContentType.text,
      content: TextContent('Channel post'),
      timestamp: DateTime(2026, 12, 17, 10, 42),
      userStates: <String, MessageState>{},
      channelCommentsCount: count,
      channelCommentsGroupRoomId: 25,
      channelCommentsRootMessageId: 1001,
      channelCommentParticipants: const <Map<String, dynamic>>[
        <String, dynamic>{'user_id': 7, 'display_name': 'Alex', 'avatar_url': ''},
        <String, dynamic>{'user_id': 8, 'display_name': 'Taylor', 'avatar_url': ''},
        <String, dynamic>{'user_id': 9, 'display_name': 'Jordan', 'avatar_url': ''},
      ],
    );

ChatModel _channel() => ChatModel(
      title: 'Announcements',
      userIds: const <String>[],
      type: ChatType.channel,
      id: '40',
      messages: <MessageModel>[],
    );

ChatModel _group() => ChatModel(
      title: 'General',
      userIds: const <String>[],
      type: ChatType.group,
      id: '41',
      messages: <MessageModel>[],
    );

void main() {
  group('Channel comments presentation', () {
    testWidgets('uses English labels and reserves the full three-avatar stack',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AnnouncementExtenstion(
              isSentByMe: false,
              message: _channelPost(),
              thread: const <MessageModel>[],
              chatModel: _channel(),
              chatId: '40',
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Leave a comment'), findsOneWidget);
      expect(find.textContaining('دیدگاه'), findsNothing);

      final stackSize = tester.getSize(
        find.byKey(const ValueKey('channel-comment-participants')),
      );
      expect(stackSize.width, 49);
      expect(find.byKey(const ValueKey('channel-comment-avatar-7')), findsOneWidget);
      expect(find.byKey(const ValueKey('channel-comment-avatar-8')), findsOneWidget);
      expect(find.byKey(const ValueKey('channel-comment-avatar-9')), findsOneWidget);
    });

    testWidgets('uses singular and plural English comment counts', (tester) async {
      Future<void> pumpCount(int count) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AnnouncementExtenstion(
                isSentByMe: false,
                message: _channelPost(count: count),
                thread: const <MessageModel>[],
                chatModel: _channel(),
                chatId: '40',
              ),
            ),
          ),
        );
        await tester.pump();
      }

      await pumpCount(1);
      expect(find.text('1 comment'), findsOneWidget);
      await pumpCount(12);
      expect(find.text('12 comments'), findsOneWidget);
    });
  });

  group('Short message bubble metadata layout', () {
    for (final width in <double>[320, 360, 393]) {
      testWidgets('keeps forward header, timestamp and tick visible at $width px',
          (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final message = MessageModel(
          id: '1',
          senderId: '7',
          messageType: MessageType.forward,
          messageContentType: MessageContentType.text,
          content: TextContent('Hi'),
          timestamp: DateTime(2026, 12, 17, 10, 42),
          userStates: <String, MessageState>{},
          isForward: true,
          forwardedFromName: 'Alex',
        );
        const tileKey = ValueKey<String>('short-forwarded-message');
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: Center(
                  child: MessageTileWidget(
                    key: tileKey,
                  messageModel: message,
                  chatId: '4',
                  isSentByMe: true,
                  onReply: (_) {},
                  onLongPress: (_) {},
                  onEdit: (_) {},
                  onPin: (_) {},
                  onPress: () {},
                    onDownloadTap: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
        await tester.pumpAndSettle();

        final bubbleFinder = find.byKey(
          const ValueKey<String>('message-bubble-4-1'),
        );
        final timeFinder = find.byKey(
          ValueKey<String>(
            'short-forwarded-message${MessageKeys.messageTimePostfix.value}',
          ),
        );
        final statusFinder = find.byKey(
          ValueKey<String>(
            'short-forwarded-message${MessageKeys.messageStatusPostfix.value}',
          ),
        );

        expect(find.text('Forwarded from'), findsOneWidget);
        expect(find.text('Alex'), findsOneWidget);
        expect(timeFinder, findsOneWidget);
        expect(statusFinder, findsOneWidget);
        expect(tester.takeException(), isNull);

        final bubbleRect = tester.getRect(bubbleFinder);
        final forwardHeaderRect = tester.getRect(
          find.byKey(const ValueKey<String>('forward-header-4-1')),
        );
        expect(forwardHeaderRect.left, closeTo(bubbleRect.left + 12, 1));
        expect(bubbleRect.width, greaterThan(60));
        expect(bubbleRect.width, lessThanOrEqualTo(width * 0.75 + 0.5));
        expect(bubbleRect.contains(tester.getRect(timeFinder).center), isTrue);
        expect(bubbleRect.contains(tester.getRect(statusFinder).center), isTrue);
        expect(
          bubbleRect.contains(tester.getRect(find.text('Forwarded from')).center),
          isTrue,
        );
      });
    }
    testWidgets('places channel comments below the message metadata footer',
        (tester) async {
      const tileKey = ValueKey<String>('root-channel-post');
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                child: MessageTileWidget(
                  key: tileKey,
                messageModel: _channelPost(count: 3),
                chatId: '40',
                isSentByMe: false,
                chat: _channel(),
                onReply: (_) {},
                onLongPress: (_) {},
                onEdit: (_) {},
                onPin: (_) {},
                onPress: () {},
                  onDownloadTap: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
      await tester.pumpAndSettle();

      final metadataRect = tester.getRect(
        find.byKey(
          ValueKey<String>(
            'root-channel-post${MessageKeys.messageTimePostfix.value}',
          ),
        ),
      );
      final commentLabel = find.text('3 comments');
      expect(commentLabel, findsOneWidget);
      final commentLabelRect = tester.getRect(commentLabel);
      expect(commentLabelRect.top, greaterThan(metadataRect.bottom));
      expect(tester.takeException(), isNull);
    });
  });

  group('Linked channel mirror privacy', () {
    testWidgets(
      'does not expose the original group member name or role on a mirrored channel post',
      (tester) async {
        final mirroredPost = MessageModel(
          id: '301',
          senderId: '7',
          messageType: MessageType.normal,
          messageContentType: MessageContentType.text,
          content: TextContent('A post published by the linked channel'),
          timestamp: DateTime(2026, 12, 18, 9, 15),
          userStates: <String, MessageState>{},
          isChannelGroupMirror: true,
          searchSenderDisplayName: 'Announcements',
          searchSenderType: 'channel',
          searchSenderRoomId: '40',
        );

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: Center(
                  child: MessageTileWidget(
                    key: const ValueKey<String>('linked-channel-mirror'),
                    messageModel: mirroredPost,
                    chatId: '41',
                    isSentByMe: false,
                    showInfo: true,
                    chat: _group(),
                    onReply: (_) {},
                    onLongPress: (_) {},
                    onEdit: (_) {},
                    onPin: (_) {},
                    onPress: () {},
                    onDownloadTap: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final senderFinder = find.byType(SenderNameWidget);
        expect(senderFinder, findsOneWidget);
        final senderWidget = tester.widget<SenderNameWidget>(senderFinder);
        expect(senderWidget.isGroup, isFalse);
        expect(senderWidget.isChannelGroupMirror, isTrue);
        expect(senderWidget.canShowAdminTitle, isFalse);

        // The channel remains the public sender identity; the member's
        // personal identity and any group administrator title stay hidden.
        expect(find.text('Announcements'), findsOneWidget);
        expect(find.text('Alex'), findsNothing);
        expect(find.text('مدیر گروه'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Received message title and body alignment', () {
    final bodyCases = <MapEntry<String, TextDirection>>[
      const MapEntry<String, TextDirection>('پیام فارسی', TextDirection.rtl),
      const MapEntry<String, TextDirection>('English message', TextDirection.ltr),
    ];

    for (final roomType in <ChatType>[ChatType.group, ChatType.channel]) {
      for (final appDirection in <TextDirection>[
        TextDirection.ltr,
        TextDirection.rtl,
      ]) {
        for (final bodyCase in bodyCases) {
          testWidgets(
            'keeps ${roomType.name} sender title left and ${bodyCase.value.name} body aligned by content in ${appDirection.name}',
            (tester) async {
              final roomId = roomType == ChatType.channel ? '40' : '41';
              final senderName =
                  roomType == ChatType.channel ? 'Announcements' : 'Alex';
              final message = MessageModel(
                id: '201',
                senderId: roomType == ChatType.channel ? '0' : '7',
                messageType: MessageType.normal,
                messageContentType: MessageContentType.text,
                content: TextContent(bodyCase.key),
                timestamp: DateTime(2026, 12, 17, 10, 42),
                userStates: <String, MessageState>{},
                searchSenderType:
                    roomType == ChatType.channel ? 'channel' : 'user',
                searchSenderDisplayName: senderName,
              );
              final chat =
                  roomType == ChatType.channel ? _channel() : _group();
              final tileKey = ValueKey<String>(
                'received-${roomType.name}-${appDirection.name}-${bodyCase.value.name}',
              );

              await tester.pumpWidget(
                ProviderScope(
                  child: MaterialApp(
                    home: Directionality(
                      textDirection: appDirection,
                      child: Scaffold(
                        body: Center(
                          child: MessageTileWidget(
                            key: tileKey,
                            messageModel: message,
                            chatId: roomId,
                            isSentByMe: false,
                            showInfo: true,
                            chat: chat,
                            onReply: (_) {},
                            onLongPress: (_) {},
                            onEdit: (_) {},
                            onPin: (_) {},
                            onPress: () {},
                            onDownloadTap: (_) {},
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await tester.pumpAndSettle();

              final bubbleFinder = find.byKey(
                ValueKey<String>('message-bubble-$roomId-201'),
              );
              final senderFinder = find.text(senderName);
              final bodyKey = ValueKey<String>(
                '${tileKey.value}${MessageKeys.messageContentPostfix.value}',
              );
              final bodyFinder = find.descendant(
                of: find.byKey(bodyKey),
                matching: find.byType(RichText),
              );

              expect(bubbleFinder, findsOneWidget);
              expect(senderFinder, findsOneWidget);
              expect(bodyFinder, findsOneWidget);

              final bubbleRect = tester.getRect(bubbleFinder);
              final senderRect = tester.getRect(senderFinder);
              final senderWidget = tester.widget<Text>(senderFinder);
              expect(senderWidget.textAlign, TextAlign.left);
              expect(senderRect.left, closeTo(bubbleRect.left + 12, 1));
              expect(senderRect.right, closeTo(bubbleRect.right - 12, 1));

              final bodyWidget = tester.widget<RichText>(bodyFinder);
              expect(bodyWidget.textDirection, bodyCase.value);
              expect(bodyWidget.textAlign, TextAlign.start);
              final bodyRect = tester.getRect(bodyFinder);
              expect(bodyRect.left, closeTo(bubbleRect.left + 12, 1));
              expect(bodyRect.right, closeTo(bubbleRect.right - 12, 1));

              final paragraph = tester.renderObject<RenderParagraph>(bodyFinder);
              final boxes = paragraph.getBoxesForSelection(
                TextSelection(
                  baseOffset: 0,
                  extentOffset: bodyCase.key.length,
                ),
              );
              expect(boxes, isNotEmpty);
              final glyphLeft = boxes
                  .map((box) => paragraph
                      .localToGlobal(Offset(box.left, box.top)).dx)
                  .reduce((left, right) => left < right ? left : right);
              final glyphRight = boxes
                  .map((box) => paragraph
                      .localToGlobal(Offset(box.right, box.bottom)).dx)
                  .reduce((left, right) => left > right ? left : right);

              if (bodyCase.value == TextDirection.rtl) {
                expect(
                  bubbleRect.right - 12 - glyphRight,
                  lessThan(4),
                );
              } else {
                expect(
                  glyphLeft - (bubbleRect.left + 12),
                  lessThan(4),
                );
              }
              expect(tester.takeException(), isNull);
            },
          );
        }
      }
    }
  });

}
