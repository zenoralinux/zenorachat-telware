import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/parent_message.dart';

void main() {
  Future<void> pumpReplyPreview(
    WidgetTester tester,
    Map<String, dynamic> preview,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(12),
              child: ParentMessage(
                parentMessage: null,
                replyPreview: preview,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('renders a voice reply preview when the parent is not loaded',
      (tester) async {
    await pumpReplyPreview(tester, <String, dynamic>{
      'status': 'available',
      'message_id': 410,
      'sender_id': 27,
      'sender_display_name': 'Alex',
      'text': 'Voice message',
      'media_kind': 'voice',
      'duration': 18,
    });

    expect(find.text('Alex'), findsOneWidget);
    expect(find.text('Voice message'), findsOneWidget);
    expect(find.text('0:18'), findsOneWidget);
  });

  testWidgets('renders a Video Note reply preview when the parent is not loaded',
      (tester) async {
    await pumpReplyPreview(tester, <String, dynamic>{
      'status': 'available',
      'message_id': 411,
      'sender_id': 28,
      'sender_display_name': 'Sam',
      'text': 'Video message',
      'media_kind': 'video_note',
      'duration': 7,
    });

    expect(find.text('Sam'), findsOneWidget);
    expect(find.text('Video message'), findsOneWidget);
    expect(find.text('0:07'), findsOneWidget);
  });

  testWidgets('does not expose sender or media data for unavailable parents',
      (tester) async {
    await pumpReplyPreview(tester, <String, dynamic>{
      'status': 'unavailable',
      'message_id': 412,
      'sender_id': 0,
      'sender_display_name': '',
      'text': '',
      'media_kind': '',
    });

    expect(find.text('Original message is unavailable'), findsOneWidget);
    expect(find.text('Voice message'), findsNothing);
    expect(find.text('Video message'), findsNothing);
  });
}
