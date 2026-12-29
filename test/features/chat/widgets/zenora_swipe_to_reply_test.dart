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

    testWidgets(
        'a leftward swipe from empty row space replies while only the bubble moves',
        (tester) async {
      var replies = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                key: const ValueKey<String>('reply-row'),
                width: 300,
                height: 64,
                child: ZenoraSwipeToReplyRegion(
                  onReply: () => replies++,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: ZenoraSwipeToReplyBubble(
                      child: const ColoredBox(
                        color: Colors.blue,
                        child: SizedBox(
                          width: 150,
                          height: 56,
                          child: Center(child: Text('Incoming bubble')),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      final rowRect = tester.getRect(find.byKey(const ValueKey<String>('reply-row')));
      final gesture = await tester.startGesture(
        Offset(rowRect.right - 14, rowRect.center.dy),
      );
      await gesture.moveBy(const Offset(-32, 0));
      await tester.pump();
      final bubble = tester.widget<AnimatedContainer>(
        find.byKey(const ValueKey<String>('zenora-swipe-to-reply-bubble')),
      );
      expect(bubble.transform!.getTranslation().x, lessThan(0));
      await gesture.moveBy(const Offset(-45, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(replies, 1);
      expect(find.text('Incoming bubble'), findsOneWidget);
      final settledBubble = tester.widget<AnimatedContainer>(
        find.byKey(const ValueKey<String>('zenora-swipe-to-reply-bubble')),
      );
      expect(settledBubble.transform!.getTranslation().x, closeTo(0, 0.001));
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
