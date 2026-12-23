import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_message_cache_policy.dart';

MessageModel message(String? id) => MessageModel(
      id: id,
      senderId: '4',
      messageType: MessageType.normal,
      messageContentType: MessageContentType.text,
      timestamp: DateTime.utc(2026, 12, 23),
      userStates: <String, MessageState>{},
    );

void main() {
  group('filterCachedMessagesAfterWatermark', () {
    test('drops old server rows and keeps rows after the cleared boundary', () {
      final result = filterCachedMessagesAfterWatermark(
        <MessageModel>[message('8'), message('9'), message('10')],
        9,
      );
      expect(result.map((item) => item.id), <String>['10']);
    });

    test('keeps unsent local messages without server IDs', () {
      final result = filterCachedMessagesAfterWatermark(
        <MessageModel>[message('8'), message(null), message('10')],
        9,
      );
      expect(result.map((item) => item.id), <String?>[null, '10']);
    });

    test('does not filter when the server has no clear watermark', () {
      final source = <MessageModel>[message('8'), message('9')];
      expect(filterCachedMessagesAfterWatermark(source, 0), source);
    });
  });
}
