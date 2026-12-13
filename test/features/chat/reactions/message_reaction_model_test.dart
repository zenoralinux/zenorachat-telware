import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';

void main() {
  group('Zenora message reactions', () {
    test('parses the Web aggregate and avatar contract', () {
      final reaction = MessageReaction.fromMap(<String, dynamic>{
        'emoji': '👍',
        'count': '4',
        'reacted': 1,
        'avatars': <Map<String, dynamic>>[
          <String, dynamic>{'user_id': '12', 'url': '/avatar/12.jpg'},
          <String, dynamic>{'user_id': 13, 'url': '/avatar/13.jpg'},
          <String, dynamic>{'user_id': 0, 'url': '/invalid.jpg'},
        ],
      });

      expect(reaction.emoji, '👍');
      expect(reaction.count, 4);
      expect(reaction.reacted, isTrue);
      expect(reaction.avatars, hasLength(2));
      expect(reaction.avatars.first.userId, 12);
    });

    test('accepts legacy avatar_path keys from compatible API payloads', () {
      final reaction = MessageReaction.fromMap(<String, dynamic>{
        'emoji': '🔥',
        'count': 2,
        'avatars': <Map<String, dynamic>>[
          <String, dynamic>{
            'user_id': 21,
            'avatar_path': '/telegram/uploads/avatar-21.jpg',
          },
        ],
      });

      expect(reaction.avatars, hasLength(1));
      expect(reaction.avatars.single.url, '/telegram/uploads/avatar-21.jpg');
    });

    test('ignores malformed avatar and reaction counts safely', () {
      final reaction = MessageReaction.fromMap(<String, dynamic>{
        'emoji': '❤️',
        'count': 'not-a-number',
        'reacted': 'false',
        'avatars': 'invalid',
      });

      expect(reaction.count, 0);
      expect(reaction.reacted, isFalse);
      expect(reaction.avatars, isEmpty);
    });

    test('optimistic toggle follows one-reaction-per-user server semantics', () {
      const current = <MessageReaction>[
        MessageReaction(emoji: '👍', count: 3, reacted: true),
        MessageReaction(emoji: '🔥', count: 2),
      ];

      final changed = MessageReaction.optimisticToggle(current, '🔥');
      expect(changed.singleWhere((item) => item.emoji == '👍').count, 2);
      expect(changed.singleWhere((item) => item.emoji == '👍').reacted, isFalse);
      expect(changed.singleWhere((item) => item.emoji == '🔥').count, 3);
      expect(changed.singleWhere((item) => item.emoji == '🔥').reacted, isTrue);

      final removed = MessageReaction.optimisticToggle(changed, '🔥');
      expect(removed, hasLength(2));
      expect(
        removed.singleWhere((item) => item.emoji == '👍').count,
        2,
      );
      expect(
        removed.singleWhere((item) => item.emoji == '🔥').count,
        2,
      );
      expect(removed.every((item) => !item.reacted), isTrue);
    });

    test('copyWith preserves transient reactions on unrelated message edits', () {
      final message = MessageModel(
        senderId: '4',
        messageType: MessageType.normal,
        messageContentType: MessageContentType.text,
        timestamp: DateTime.utc(2026, 12, 13),
        userStates: <String, MessageState>{},
        reactions: const <MessageReaction>[
          MessageReaction(emoji: '🎉', count: 5, reacted: true),
        ],
        reactionIdentitiesHidden: true,
      );

      final edited = message.copyWith(isEdited: true);
      expect(edited.reactions, message.reactions);
      expect(edited.reactionIdentitiesHidden, isTrue);
    });
  });
}
