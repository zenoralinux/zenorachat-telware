import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_bulk_action_plan.dart';

ChatModel _chat({
  required String id,
  required ChatType type,
  bool saved = false,
  bool owner = false,
  bool pinned = false,
  bool muted = false,
}) =>
    ChatModel(
      id: id,
      title: 'Chat $id',
      userIds: <String>['1'],
      type: type,
      isSavedMessages: saved,
      isOwner: owner,
      isPinned: pinned,
      isMuted: muted,
      messages: <MessageModel>[],
    );

void main() {
  group('ChatBulkActionPlan', () {
    test('delete-for-both applies only to direct messages', () {
      final directMessage = _chat(id: '10', type: ChatType.private);
      final saved = _chat(id: '11', type: ChatType.private, saved: true);
      final group = _chat(id: '12', type: ChatType.group);
      final channel = _chat(id: '13', type: ChatType.channel);

      expect(
        ChatBulkActionPlan.deleteScopes(
          <ChatModel>[directMessage, saved, group, channel],
          deleteDirectMessagesForBoth: true,
        ),
        <String, String>{
          '10': 'both',
          '11': 'me',
          '12': 'me',
          '13': 'me',
        },
      );
    });

    test('owner rooms are excluded from leave/delete requests', () {
      final ownerGroup = _chat(
        id: '20',
        type: ChatType.group,
        owner: true,
      );
      final memberChannel = _chat(id: '21', type: ChatType.channel);

      expect(
        ChatBulkActionPlan.deletableChats(
          <ChatModel>[ownerGroup, memberChannel],
        ),
        <ChatModel>[memberChannel],
      );
      expect(
        ChatBulkActionPlan.deleteScopes(
          <ChatModel>[ownerGroup, memberChannel],
          deleteDirectMessagesForBoth: true,
        ),
        <String, String>{'21': 'me'},
      );
    });

    test('pin and mute actions are set operations for mixed selections', () {
      final pinned = _chat(id: '30', type: ChatType.group, pinned: true);
      final unpinned = _chat(id: '31', type: ChatType.channel);
      final muted = _chat(id: '32', type: ChatType.private, muted: true);
      final unmuted = _chat(id: '33', type: ChatType.group);

      expect(ChatBulkActionPlan.pinAction(<ChatModel>[pinned]), 'unpin');
      expect(
        ChatBulkActionPlan.pinAction(<ChatModel>[pinned, unpinned]),
        'pin',
      );
      expect(ChatBulkActionPlan.muteAction(<ChatModel>[muted]), 'unmute');
      expect(
        ChatBulkActionPlan.muteAction(<ChatModel>[muted, unmuted]),
        'mute',
      );
    });

    test('Saved Messages are not treated as direct messages', () {
      final saved = _chat(id: '40', type: ChatType.private, saved: true);
      expect(ChatBulkActionPlan.isSavedMessages(saved), isTrue);
      expect(ChatBulkActionPlan.isDirectMessage(saved), isFalse);
    });
  });
}
