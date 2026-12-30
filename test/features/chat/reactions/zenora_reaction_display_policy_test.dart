import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_reaction_display_policy.dart';

void main() {
  group('reaction counter visibility', () {
    test('only channels show message reaction totals', () {
      expect(ZenoraReactionDisplayPolicy.showsCounter(ChatType.channel), isTrue);
      expect(ZenoraReactionDisplayPolicy.showsCounter(ChatType.group), isFalse);
      expect(ZenoraReactionDisplayPolicy.showsCounter(ChatType.private), isFalse);
      expect(ZenoraReactionDisplayPolicy.showsCounter(null), isFalse);
    });
  });
}
