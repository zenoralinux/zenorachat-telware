import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('chat-list multi-select and bulk-action copy is English-only', () async {
    final source = await File(
      'lib/features/home/view/screens/inbox_screen.dart',
    ).readAsString();

    expect(
      RegExp(r'[\u0600-\u06FF]').hasMatch(source),
      isFalse,
      reason: 'InboxScreen still contains non-English/Persian script text.',
    );
  });
}
