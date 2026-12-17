import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/utils/message_selection_state.dart';

MessageModel _message({String? id, String localId = ''}) => MessageModel(
      id: id,
      localId: localId,
      senderId: '7',
      messageType: MessageType.normal,
      messageContentType: MessageContentType.text,
      content: TextContent('message'),
      timestamp: DateTime.utc(2026, 12, 17),
      userStates: <String, MessageState>{},
    );

void main() {
  group('MessageSelectionState', () {
    test('supports multiple independent selections and individual deselection', () {
      final state = MessageSelectionState();
      expect(state.toggle('room:10|server:1'), isTrue);
      expect(state.toggle('room:10|server:2'), isTrue);
      expect(state.toggle('room:10|server:3'), isTrue);
      expect(state.length, 3);
      expect(state.toggle('room:10|server:2'), isTrue);
      expect(state.keys, <String>{'room:10|server:1', 'room:10|server:3'});
      expect(state.isActive, isTrue);
    });

    test('last deselection exits selection mode', () {
      final state = MessageSelectionState();
      state.toggle('room:10|server:1');
      expect(state.toggle('room:10|server:1'), isTrue);
      expect(state.isActive, isFalse);
      expect(state.length, 0);
    });

    test('room-scoped keys do not collide across conversations', () {
      final message = _message(id: '55');
      expect(messageSelectionKey('10', message), 'room:10|server:55');
      expect(messageSelectionKey('11', message), 'room:11|server:55');
    });

    test('pending message identity remains stable after server acknowledgement', () {
      final pending = _message(localId: 'local-abc');
      final acknowledged = _message(id: '501', localId: 'local-abc');
      expect(
        messageSelectionKey('10', pending),
        messageSelectionKey('10', acknowledged),
      );
    });

    test('enforces the selection limit but still permits deselection at the limit', () {
      final state = MessageSelectionState(maxSelection: 3);
      expect(state.toggle('one'), isTrue);
      expect(state.toggle('two'), isTrue);
      expect(state.toggle('three'), isTrue);
      expect(state.toggle('four'), isFalse);
      expect(state.toggle('two'), isTrue);
      expect(state.toggle('four'), isTrue);
      expect(state.length, 3);
    });

    test('rejects empty identities and clear resets the state', () {
      final state = MessageSelectionState();
      expect(state.toggle(''), isFalse);
      state.toggle('message');
      state.clear();
      expect(state.isActive, isFalse);
      expect(state.keys, isEmpty);
    });
  });
}
