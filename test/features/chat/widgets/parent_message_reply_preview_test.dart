import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/parent_message.dart';

void main() {
  Future<void> pumpReplyPreview(
    WidgetTester tester,
    Map<String, dynamic> preview, {
    Color accentColor = Colors.white,
    bool isOutgoing = false,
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
                accentColor: accentColor,
                isOutgoing: isOutgoing,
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

  testWidgets('keeps the profile accent on received reply headers', (tester) async {
    const accent = Color(0xFF2B7DE9);
    await pumpReplyPreview(
      tester,
      <String, dynamic>{
        'status': 'available',
        'message_id': 413,
        'sender_id': 29,
        'sender_display_name': 'Taylor',
        'text': 'Original photo',
        'media_kind': 'photo',
      },
      accentColor: accent,
    );

    final replyContainer = tester.widget<Container>(
      find.descendant(
        of: find.byType(InkWell),
        matching: find.byType(Container),
      ).first,
    );
    final decoration = replyContainer.decoration! as BoxDecoration;
    expect((decoration.border! as Border).left.color, accent);
    expect(decoration.color, Colors.white.withOpacity(0.15));
    expect(tester.widget<Text>(find.text('Taylor')).style!.color, accent);
    expect(tester.widget<Icon>(find.byIcon(Icons.photo_rounded)).color, accent);
  });

  testWidgets('uses neutral white accents only for outgoing reply headers', (tester) async {
    const senderAccent = Color(0xFFC2558F);
    await pumpReplyPreview(
      tester,
      <String, dynamic>{
        'status': 'available',
        'message_id': 414,
        'sender_id': 30,
        'sender_display_name': 'Jordan',
        'text': 'Original photo',
        'media_kind': 'photo',
      },
      accentColor: senderAccent,
      isOutgoing: true,
    );

    final replyContainer = tester.widget<Container>(
      find.descendant(
        of: find.byType(InkWell),
        matching: find.byType(Container),
      ).first,
    );
    final decoration = replyContainer.decoration! as BoxDecoration;
    expect((decoration.border! as Border).left.color, Colors.white);
    expect(decoration.color, Colors.white.withOpacity(0.15));
    expect(tester.widget<Text>(find.text('Jordan')).style!.color, Colors.white);
    expect(tester.widget<Icon>(find.byIcon(Icons.photo_rounded)).color, Colors.white);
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
