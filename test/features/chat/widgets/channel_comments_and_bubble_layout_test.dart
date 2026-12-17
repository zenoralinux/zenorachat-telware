import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/view/widget/announcement_message_extention.dart';
import 'package:telware_cross_platform/features/chat/view/widget/message_tile_widget.dart';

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
          MaterialApp(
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
        MaterialApp(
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
      );
      await tester.pumpAndSettle();

      final metadataRect = tester.getRect(
        find.byKey(
          ValueKey<String>(
            'root-channel-post${MessageKeys.messageTimePostfix.value}',
          ),
        ),
      );
      final commentsRect = tester.getRect(
        find.byKey(const ValueKey<String>('channel-comments-40-100')),
      );
      expect(find.text('3 comments'), findsOneWidget);
      expect(commentsRect.top, greaterThan(metadataRect.bottom));
      expect(tester.takeException(), isNull);
    });
  });
}
