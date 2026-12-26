import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/parent_message.dart';

void main() {
  Future<void> pumpReplyPreview(
    WidgetTester tester,
    Map<String, dynamic> preview, {
    bool isOutgoing = false,
    bool useIdentityAccent = true,
    Color? accentColor,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(12),
              child: ParentMessage(
                parentMessage: null,
                replyPreview: preview,
                isOutgoing: isOutgoing,
                useIdentityAccent: useIdentityAccent,
                accentColor: accentColor,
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

  testWidgets(
      'outgoing reply headers use white foreground over a dark translucent surface', (tester) async {
    await pumpReplyPreview(
      tester,
      <String, dynamic>{
        'status': 'available',
        'message_id': 413,
        'sender_id': 29,
        'sender_display_name': 'Jordan',
        'text': 'Voice message',
        'media_kind': 'voice',
      },
      isOutgoing: true,
      useIdentityAccent: false,
      accentColor: Colors.deepOrange,
    );

    final replyContainer = tester.widget<Container>(
      find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).border != null,
      ),
    );
    final decoration = replyContainer.decoration as BoxDecoration;
    final border = decoration.border as Border;

    expect(border.left.color, Colors.white);
    expect(decoration.color, const Color(0x38000000));
    expect(
      tester.widget<Text>(find.text('Jordan')).style?.color,
      Colors.white,
    );
    expect(
      tester.widget<Icon>(find.byIcon(Icons.mic_rounded)).color,
      Colors.white,
    );
  });
}
