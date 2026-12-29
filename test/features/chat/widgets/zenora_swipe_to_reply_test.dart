import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_swipe_to_reply.dart';

void main() {
  group('Zenora Telegram-style swipe to reply', () {
    testWidgets('a leftward LTR bubble swipe invokes reply and settles back',
        (tester) async {
      var replies = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 260,
                child: ZenoraSwipeToReply(
                  onReply: () => replies++,
                  child: const ColoredBox(
                    color: Colors.blue,
                    child: SizedBox(
                      width: 180,
                      height: 56,
                      child: Center(child: Text('Bubble')),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Bubble')),
      );
      await gesture.moveBy(const Offset(-74, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(replies, 1);
      final bubble = tester.widget<AnimatedContainer>(
        find.byKey(const ValueKey<String>('zenora-swipe-to-reply-bubble')),
      );
      expect(bubble.transform!.getTranslation().x, closeTo(0, 0.001));
    });

    testWidgets('swiping from whitespace opposite the bubble replies', (tester) async {
      var replies = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                height: 86,
                child: ZenoraSwipeToReply(
                  onReply: () => replies++,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      width: 170,
                      height: 56,
                      color: Colors.blue,
                      alignment: Alignment.center,
                      child: const Text('Bubble'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      final row = tester.getRect(find.byType(ZenoraSwipeToReply));
      final whitespace = Offset(row.right - 20, row.center.dy);
      final gesture = await tester.startGesture(whitespace);
      await gesture.moveBy(const Offset(-78, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(replies, 1);
    });

    testWidgets('a short gesture returns without replying', (tester) async {
      var replies = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ZenoraSwipeToReply(
                onReply: () => replies++,
                child: const SizedBox(
                  width: 180,
                  height: 56,
                  child: Text('Bubble'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.drag(find.text('Bubble'), const Offset(-24, 0));
      await tester.pumpAndSettle();
      expect(replies, 0);
    });

    testWidgets('RTL uses the mirrored rightward reply gesture', (tester) async {
      var replies = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: Center(
                child: ZenoraSwipeToReply(
                  onReply: () => replies++,
                  child: const SizedBox(
                    width: 180,
                    height: 56,
                    child: Text('Bubble'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.drag(find.text('Bubble'), const Offset(74, 0));
      await tester.pumpAndSettle();
      expect(replies, 1);
    });

    testWidgets('disabled swipe does not trigger a reply', (tester) async {
      var replies = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ZenoraSwipeToReply(
                enabled: false,
                onReply: () => replies++,
                child: const SizedBox(
                  width: 180,
                  height: 56,
                  child: Text('Bubble'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.drag(find.text('Bubble'), const Offset(-90, 0));
      await tester.pumpAndSettle();
      expect(replies, 0);
    });
  });
}
