import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_header_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_list_typing_indicator.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_chat_glass_surface.dart';

void main() {
  group('Chat header activity status', () {
    const typingColor = Color(0xFF3390EC);

    testWidgets('chat title uses the compact glass capsule hierarchy',
        (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: ChatHeaderWidget(
                title: 'A conversation title',
                subtitle: 'last seen recently',
              ),
            ),
          ),
        ),
      );

      expect(find.byType(ZenoraChatGlassSurface), findsOneWidget);
      final title = tester.widget<Text>(find.text('A conversation title'));
      final subtitle = tester.widget<Text>(find.text('last seen recently'));
      expect(title.style?.fontSize, 16);
      expect(subtitle.style?.fontSize, 12);
      expect(tester.takeException(), isNull);
    });

    testWidgets('typing uses the primary color and animated dots',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: ThemeData(
              colorScheme: ColorScheme.light(primary: typingColor),
            ),
            home: const Scaffold(
              body: ChatHeaderWidget(
                title: 'Ali',
                subtitle: 'is typing',
                isTyping: true,
              ),
            ),
          ),
        ),
      );

      final typingText = tester.widget<Text>(find.text('is typing'));
      expect(typingText.style?.color, typingColor);
      expect(find.byType(ChatListTypingIndicator), findsOneWidget);
      final indicator = tester.widget<ChatListTypingIndicator>(
        find.byType(ChatListTypingIndicator),
      );
      expect(indicator.color, typingColor);

      await tester.pump(const Duration(milliseconds: 220));
      expect(tester.takeException(), isNull);
    });

    testWidgets('online uses the active green and never shows typing dots',
        (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: ChatHeaderWidget(
                title: 'Ali',
                subtitle: 'online',
                isOnline: true,
              ),
            ),
          ),
        ),
      );

      final onlineText = tester.widget<Text>(find.text('online'));
      expect(onlineText.style?.color, Palette.active);
      expect(find.byType(ChatListTypingIndicator), findsNothing);
    });

    testWidgets('last-seen status keeps its muted color', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: ChatHeaderWidget(
                title: 'Ali',
                subtitle: 'last seen recently',
              ),
            ),
          ),
        ),
      );

      final lastSeenText = tester.widget<Text>(
        find.text('last seen recently'),
      );
      expect(lastSeenText.style?.color, Palette.accentText);
    });
  });
}
