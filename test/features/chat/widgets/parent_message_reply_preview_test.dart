import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/parent_message.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sender_name_widget.dart';

void main() {
  Future<void> pumpReplyPreview(
    WidgetTester tester,
    Map<String, dynamic> preview, {
    bool isOutgoing = false,
    Color accentColor = const Color(0xFF2B7DE9),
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
  testWidgets('uses the sender profile accent as the incoming reply surface', (tester) async {
    const accent = Color(0xFF2B7DE9);
    await pumpReplyPreview(
      tester,
      <String, dynamic>{
        'status': 'available',
        'message_id': 413,
        'sender_id': 29,
        'sender_display_name': 'Jordan',
        'text': 'Incoming reply preview',
      },
      accentColor: accent,
    );

    final card = tester.widget<Container>(
      find.byKey(const ValueKey<String>('parent-message-reply-preview')),
    );
    final decoration = card.decoration! as BoxDecoration;
    expect(decoration.color, accent.withOpacity(0.22));
    expect((decoration.border! as Border).left.color, accent);

    final sender = tester.widget<SenderNameWidget>(find.byType(SenderNameWidget));
    expect(sender.nameColor, Colors.white);
    final body = tester.widget<Text>(find.text('Incoming reply preview'));
    expect(body.style?.color, Colors.white);
  });

  testWidgets('keeps outgoing reply surface neutral and all reply content white', (tester) async {
    await pumpReplyPreview(
      tester,
      <String, dynamic>{
        'status': 'available',
        'message_id': 414,
        'sender_id': 30,
        'sender_display_name': 'Morgan',
        'text': 'Voice message',
        'media_kind': 'voice',
        'duration': 18,
      },
      isOutgoing: true,
      accentColor: const Color(0xFFC2558F),
    );

    final card = tester.widget<Container>(
      find.byKey(const ValueKey<String>('parent-message-reply-preview')),
    );
    final decoration = card.decoration! as BoxDecoration;
    expect(decoration.color, Colors.white.withOpacity(0.15));
    expect((decoration.border! as Border).left.color, Colors.white);

    final sender = tester.widget<SenderNameWidget>(find.byType(SenderNameWidget));
    expect(sender.nameColor, Colors.white);
    final mediaIcon = tester.widget<Icon>(find.byIcon(Icons.mic_rounded));
    expect(mediaIcon.color, Colors.white);
    final mediaLabel = tester.widget<Text>(find.text('Voice message'));
    expect(mediaLabel.style?.color, Colors.white);
    final duration = tester.widget<Text>(find.text('0:18'));
    expect(duration.style?.color, Colors.white70);
  });

}
