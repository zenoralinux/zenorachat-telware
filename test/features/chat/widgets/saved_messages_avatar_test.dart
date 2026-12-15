import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/saved_messages_avatar.dart';

void main() {
  testWidgets('Saved Messages avatar uses the bookmark identity', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: SavedMessagesAvatar(size: 56)),
    ));

    expect(find.byIcon(Icons.bookmark_rounded), findsOneWidget);
    final avatar = tester.widget<SizedBox>(find.byType(SizedBox).first);
    expect(avatar.width, 56);
    expect(avatar.height, 56);
  });
}
