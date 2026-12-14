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
    VoidCallback? onDismiss,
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
              onDismiss: onDismiss ?? () {},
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

  tearDown(() {
    // Restore the test view so later widget tests do not inherit our geometry.
    TestWidgetsFlutterBinding.ensureInitialized().view.resetPhysicalSize();
    TestWidgetsFlutterBinding.ensureInitialized().view.resetDevicePixelRatio();
  });

  testWidgets('reaction capsule is always above the action menu', (tester) async {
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
    await tester.pumpAndSettle();
    expect(selectedEmoji, '❤️');
    expect(tester.takeException(), isNull);
  });

  testWidgets('near the bottom the complete pair moves above the message',
      (tester) async {
    const messageRect = Rect.fromLTWH(120, 670, 140, 56);
    await pumpMenu(
      tester,
      anchorRect: messageRect,
      onQuickReact: (_) {},
    );

    final quickRect = tester.getRect(find.text('👍'));
    final actionRect = tester.getRect(find.text('Reply'));
    final menuRect = tester.getRect(find.text('Delete'));

    expect(quickRect.bottom, lessThan(actionRect.top));
    expect(menuRect.bottom, lessThan(messageRect.top));
    expect(tester.takeException(), isNull);
  });

  testWidgets('near the top the complete pair moves below the message',
      (tester) async {
    const messageRect = Rect.fromLTWH(120, 18, 140, 56);
    await pumpMenu(
      tester,
      anchorRect: messageRect,
      onQuickReact: (_) {},
    );

    final quickRect = tester.getRect(find.text('👍'));
    final actionRect = tester.getRect(find.text('Reply'));
    expect(quickRect.top, greaterThanOrEqualTo(messageRect.bottom));
    expect(quickRect.bottom, lessThan(actionRect.top));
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

  testWidgets('tapping outside closes through the overlay reverse animation',
      (tester) async {
    var dismissed = false;
    await pumpMenu(
      tester,
      anchorRect: const Rect.fromLTWH(120, 360, 140, 56),
      onQuickReact: (_) {},
      onDismiss: () => dismissed = true,
    );

    await tester.tapAt(const Offset(4, 780));
    await tester.pumpAndSettle();
    expect(dismissed, isTrue);
    expect(tester.takeException(), isNull);
  });
}
