import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_message_grouping.dart';

MessageModel _message({
  required String senderId,
  required DateTime timestamp,
  MessageContentType contentType = MessageContentType.text,
  bool announcement = false,
  String? parentMessage,
}) {
  return MessageModel(
    senderId: senderId,
    messageType:
        announcement ? MessageType.announcement : MessageType.normal,
    messageContentType: contentType,
    timestamp: timestamp,
    userStates: <String, MessageState>{},
    isAnnouncement: announcement,
    parentMessage: parentMessage,
  );
}

void main() {
  final start = DateTime(2026, 12, 25, 10);

  group('ZenoraMessageGroupResolver', () {
    test('resolves first, middle and last rows in a sender run', () {
      final items = <dynamic>[
        _message(senderId: '12', timestamp: start),
        _message(
          senderId: '12',
          timestamp: start.add(const Duration(seconds: 20)),
        ),
        _message(
          senderId: '12',
          timestamp: start.add(const Duration(seconds: 40)),
        ),
      ];

      expect(
        ZenoraMessageGroupResolver.resolve(
          items: items,
          index: 0,
          roomType: ChatType.group,
        ),
        ZenoraMessageGroupPosition.first,
      );
      expect(
        ZenoraMessageGroupResolver.resolve(
          items: items,
          index: 1,
          roomType: ChatType.group,
        ),
        ZenoraMessageGroupPosition.middle,
      );
      expect(
        ZenoraMessageGroupResolver.resolve(
          items: items,
          index: 2,
          roomType: ChatType.group,
        ),
        ZenoraMessageGroupPosition.last,
      );
    });

    test('does not group different senders or messages beyond five minutes',
        () {
      final differentSenders = <dynamic>[
        _message(senderId: '12', timestamp: start),
        _message(senderId: '34', timestamp: start.add(const Duration(seconds: 10))),
      ];
      final distantMessages = <dynamic>[
        _message(senderId: '12', timestamp: start),
        _message(
          senderId: '12',
          timestamp: start.add(const Duration(minutes: 6)),
        ),
      ];

      for (final items in <List<dynamic>>[differentSenders, distantMessages]) {
        expect(
          ZenoraMessageGroupResolver.resolve(
            items: items,
            index: 0,
            roomType: ChatType.group,
          ),
          ZenoraMessageGroupPosition.single,
        );
        expect(
          ZenoraMessageGroupResolver.resolve(
            items: items,
            index: 1,
            roomType: ChatType.group,
          ),
          ZenoraMessageGroupPosition.single,
        );
      }
    });

    test('date separators and non-message rows break a group', () {
      final items = <dynamic>[
        _message(senderId: '12', timestamp: start),
        const Object(),
        _message(
          senderId: '12',
          timestamp: start.add(const Duration(seconds: 10)),
        ),
      ];

      expect(
        ZenoraMessageGroupResolver.resolve(
          items: items,
          index: 0,
          roomType: ChatType.group,
        ),
        ZenoraMessageGroupPosition.single,
      );
      expect(
        ZenoraMessageGroupResolver.resolve(
          items: items,
          index: 2,
          roomType: ChatType.group,
        ),
        ZenoraMessageGroupPosition.single,
      );
    });

    test('does not group channels, service messages, replies or stickers', () {
      final pair = <dynamic>[
        _message(senderId: '12', timestamp: start),
        _message(
          senderId: '12',
          timestamp: start.add(const Duration(seconds: 10)),
        ),
      ];
      expect(
        ZenoraMessageGroupResolver.resolve(
          items: pair,
          index: 0,
          roomType: ChatType.channel,
        ),
        ZenoraMessageGroupPosition.single,
      );

      final excluded = <dynamic>[
        _message(
          senderId: '12',
          timestamp: start,
          announcement: true,
        ),
        _message(
          senderId: '12',
          timestamp: start.add(const Duration(seconds: 10)),
          parentMessage: 'root',
        ),
        _message(
          senderId: '12',
          timestamp: start.add(const Duration(seconds: 20)),
          contentType: MessageContentType.sticker,
        ),
      ];
      for (var index = 0; index < excluded.length; index++) {
        expect(
          ZenoraMessageGroupResolver.resolve(
            items: excluded,
            index: index,
            roomType: ChatType.group,
          ),
          ZenoraMessageGroupPosition.single,
        );
      }
    });
  });

  group('ZenoraMessageBubbleBorder', () {
    test('adds a small tail only to the end of a text-like group', () {
      final single = const ZenoraMessageBubbleBorder(
        isOutgoing: true,
        position: ZenoraMessageGroupPosition.single,
        hasTail: true,
      ).getOuterPath(const Rect.fromLTWH(0, 0, 100, 48));
      final middle = const ZenoraMessageBubbleBorder(
        isOutgoing: true,
        position: ZenoraMessageGroupPosition.middle,
        hasTail: true,
      ).getOuterPath(const Rect.fromLTWH(0, 0, 100, 48));

      expect(single.getBounds().right, greaterThan(100));
      expect(middle.getBounds().right, 100);
    });

    test('mirrors the tail for incoming bubbles', () {
      final path = const ZenoraMessageBubbleBorder(
        isOutgoing: false,
        position: ZenoraMessageGroupPosition.last,
        hasTail: true,
      ).getOuterPath(const Rect.fromLTWH(0, 0, 100, 48));

      expect(path.getBounds().left, lessThan(0));
      expect(path.getBounds().right, 100);
    });
  });
}
