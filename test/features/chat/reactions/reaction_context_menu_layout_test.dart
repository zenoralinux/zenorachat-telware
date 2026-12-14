import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/floating_menu_overlay.dart';

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  Future<void> pumpMenu(
    WidgetTester tester, {
    required Rect anchorRect,
    required ValueChanged<String> onQuickReact,
    bool showCopy = true,
  }) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 800,
            child: FloatingMenuOverlay(
              anchorRect: anchorRect,
              isSentByMe: true,
              pinned: false,
              showCopy: showCopy,
              quickReactions: const <String>['👍', '❤️', '🔥'],
              onQuickReact: onQuickReact,
              onMoreReactions: () {},
              onDismiss: () {},
              onReply: () {},
              onCopy: () {},
              onForward: () {},
              onPin: () {},
              onEdit: () {},
              onDelete: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('quick reactions and action menu stay visually separate below a message',
      (tester) async {
    String? selectedEmoji;
    await pumpMenu(
      tester,
      anchorRect: const Rect.fromLTWH(120, 360, 140, 56),
      onQuickReact: (emoji) => selectedEmoji = emoji,
    );

    final quickEmoji = find.text('❤️');
    final replyAction = find.text('Reply');
    expect(quickEmoji, findsOneWidget);
    expect(replyAction, findsOneWidget);

    final quickRect = tester.getRect(quickEmoji);
    final actionRect = tester.getRect(replyAction);
    expect(quickRect.bottom, lessThan(actionRect.top));

    await tester.tap(quickEmoji);
    expect(selectedEmoji, '❤️');
    expect(tester.takeException(), isNull);
  });

  testWidgets('action menu moves above the quick capsule near the bottom edge',
      (tester) async {
    await pumpMenu(
      tester,
      anchorRect: const Rect.fromLTWH(120, 670, 140, 56),
      onQuickReact: (_) {},
    );

    final quickRect = tester.getRect(find.text('👍'));
    final actionRect = tester.getRect(find.text('Reply'));
    expect(actionRect.bottom, lessThan(quickRect.top));
    expect(tester.takeException(), isNull);
  });

  testWidgets('copy action is omitted when message text is not copyable',
      (tester) async {
    await pumpMenu(
      tester,
      anchorRect: const Rect.fromLTWH(120, 360, 140, 56),
      onQuickReact: (_) {},
      showCopy: false,
    );

    expect(find.text('Copy'), findsNothing);
    expect(find.text('Reply'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
