import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_header_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_list_typing_indicator.dart';

void main() {
  group('Chat header activity status', () {
    testWidgets('short titles use the standard centered capsule geometry',
        (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                child: ChatHeaderWidget(
                  title: 'Ali',
                  subtitle: 'online',
                  isOnline: true,
                ),
              ),
            ),
          ),
        ),
      );

      final pillSize = tester.getSize(find.byKey(zenoraChatHeaderPillKey));
      expect(pillSize.width, zenoraChatHeaderPillMinWidth);
      expect(pillSize.height, zenoraChatHeaderPillHeight);

      final avatar = tester.widget<CircleAvatar>(find.byType(CircleAvatar));
      expect(avatar.radius, zenoraChatHeaderAvatarSize / 2);
      final avatarGap = tester.widget<SizedBox>(
        find.byKey(zenoraChatHeaderAvatarGapKey),
      );
      expect(avatarGap.width, zenoraChatHeaderAvatarTextGap);
      expect(tester.takeException(), isNull);
    });

    testWidgets('long titles grow only to the available header width',
        (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 180,
                  child: ChatHeaderWidget(
                    title: 'Zenora Official Community Support',
                    subtitle: 'last seen a long time ago',
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      final pillSize = tester.getSize(find.byKey(zenoraChatHeaderPillKey));
      expect(pillSize.width, greaterThan(zenoraChatHeaderPillMinWidth));
      expect(pillSize.width, lessThanOrEqualTo(180));
      final title = tester.widget<Text>(
        find.text('Zenora Official Community Support'),
      );
      expect(title.maxLines, 1);
      expect(title.overflow, TextOverflow.ellipsis);
      expect(tester.takeException(), isNull);
    });


    const typingColor = Color(0xFF3390EC);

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
