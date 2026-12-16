import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_list_typing_indicator.dart';

void main() {
  testWidgets('renders three compact animated dots', (tester) async {
    const typingColor = Color(0xFF3390EC);
    await tester.pumpWidget(
      MaterialApp(
        home: const Scaffold(
          body: Center(
            child: ChatListTypingIndicator(color: typingColor),
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('chat-list-typing-indicator')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('chat-list-typing-dot-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-list-typing-dot-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-list-typing-dot-2')), findsOneWidget);

    final dot = tester.widget<Container>(
      find.descendant(
        of: find.byKey(const ValueKey('chat-list-typing-dot-0')),
        matching: find.byType(Container),
      ),
    );
    expect((dot.decoration! as BoxDecoration).color, typingColor);

    // Advance a frame to exercise the repeating animation without waiting for
    // pumpAndSettle, which is intentionally unsuitable for infinite animations.
    await tester.pump(const Duration(milliseconds: 240));
    expect(tester.takeException(), isNull);
  });
}
