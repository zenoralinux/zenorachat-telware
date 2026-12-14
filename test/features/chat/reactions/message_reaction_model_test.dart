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
          <String, dynamic>{'user_id': 14, 'url': '/avatar/14.jpg'},
          <String, dynamic>{'user_id': 12, 'url': '/avatar/12-duplicate.jpg'},
          <String, dynamic>{'user_id': 0, 'url': '/invalid.jpg'},
        ],
      });

      expect(reaction.emoji, '👍');
      expect(reaction.count, 4);
      expect(reaction.reacted, isTrue);
      expect(reaction.avatars, hasLength(3));
      expect(
        reaction.avatars.map((avatar) => avatar.userId),
        <int>[12, 13, 14],
      );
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

    test('equal-count reactions use deterministic order and keep my reaction first', () {
      const reactions = <MessageReaction>[
        MessageReaction(emoji: '🔥', count: 3),
        MessageReaction(emoji: '😂', count: 3),
        MessageReaction(emoji: '👍', count: 3, reacted: true),
        MessageReaction(emoji: '❤️', count: 5),
      ];

      final ordered = MessageReaction.sortedForDisplay(reactions);

      expect(
        ordered.map((reaction) => reaction.emoji),
        <String>['❤️', '👍', '🔥', '😂'],
      );
      expect(ordered[1].reacted, isTrue);
    });

    test('optimistic toggle reorders deterministically without losing my selection', () {
      const current = <MessageReaction>[
        MessageReaction(emoji: '🔥', count: 2),
        MessageReaction(emoji: '😂', count: 2),
      ];

      final changed = MessageReaction.optimisticToggle(current, '🔥');

      expect(changed.first.emoji, '🔥');
      expect(changed.first.reacted, isTrue);
      expect(
        changed.map((reaction) => reaction.count),
        <int>[3, 2],
      );
    });

    test('partial message replacements preserve the last reaction snapshot', () {
      final current = MessageModel(
        senderId: '4',
        messageType: MessageType.normal,
        messageContentType: MessageContentType.text,
        timestamp: DateTime.utc(2026, 12, 14),
        userStates: <String, MessageState>{},
        reactions: const <MessageReaction>[
          MessageReaction(emoji: '👍', count: 7, reacted: true),
        ],
        reactionSnapshotAvailable: true,
      );

      final partialRemoteRow = current.copyWith(
        isPinned: true,
        reactions: const <MessageReaction>[],
        reactionSnapshotAvailable: false,
      );
      final merged = partialRemoteRow.preserveReactionSnapshotFrom(current);

      expect(merged.reactions, hasLength(1));
      expect(merged.reactions.single.emoji, '👍');
      expect(merged.reactionSnapshotAvailable, isTrue);
    });

    test('an explicit empty reaction snapshot clears previously cached reactions', () {
      final current = MessageModel(
        senderId: '4',
        messageType: MessageType.normal,
        messageContentType: MessageContentType.text,
        timestamp: DateTime.utc(2026, 12, 14),
        userStates: <String, MessageState>{},
        reactions: const <MessageReaction>[
          MessageReaction(emoji: '🔥', count: 2),
        ],
        reactionSnapshotAvailable: true,
      );

      final explicitEmpty = current.copyWith(
        reactions: const <MessageReaction>[],
        reactionSnapshotAvailable: true,
      ).preserveReactionSnapshotFrom(current);

      expect(explicitEmpty.reactions, isEmpty);
      expect(explicitEmpty.reactionSnapshotAvailable, isTrue);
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
