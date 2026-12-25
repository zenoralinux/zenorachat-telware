import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/routes/telegram_swipe_page.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_swipe_to_reply.dart';

Future<GoRouter> _pumpNavigator(
  WidgetTester tester, {
  required Widget detailsChild,
  TextDirection textDirection = TextDirection.ltr,
}) async {
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        pageBuilder: (context, state) => TelegramSwipePage<void>(
          key: state.pageKey,
          child: const Scaffold(
            body: Center(child: Text('HOME ROUTE')),
          ),
        ),
      ),
      GoRoute(
        path: '/details',
        pageBuilder: (context, state) => TelegramSwipePage<void>(
          key: state.pageKey,
          child: Scaffold(
            body: detailsChild,
          ),
        ),
      ),
    ],
  );

  await tester.pumpWidget(
    MaterialApp.router(
      routerConfig: router,
      builder: (context, child) => Directionality(
        textDirection: textDirection,
        child: child!,
      ),
    ),
  );
  await tester.pumpAndSettle();

  router.push('/details');
  await tester.pumpAndSettle();
  return router;
}

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _replyBubble(VoidCallback onReply) {
  return Center(
    child: SizedBox(
      width: 280,
      height: 140,
      child: ZenoraSwipeToReply(
        onReply: onReply,
        child: const ColoredBox(
          color: Color(0xFF334155),
          child: Center(child: Text('MESSAGE BUBBLE')),
        ),
      ),
    ),
  );
}

void main() {
  group('Back and Reply gesture arbitration', () {
    testWidgets('LTR swipe toward Reply replies without popping the route',
        (tester) async {
      _setPhoneViewport(tester);
      var replyCount = 0;
      final router = await _pumpNavigator(
        tester,
        detailsChild: _replyBubble(() => replyCount++),
      );
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(180, 400),
        const Offset(-110, 0),
        duration: const Duration(milliseconds: 260),
      );
      await tester.pumpAndSettle();

      expect(replyCount, 1);
      expect(find.text('MESSAGE BUBBLE'), findsOneWidget);
      expect(find.text('HOME ROUTE'), findsNothing);
    });

    testWidgets('LTR swipe toward Back over a message pops, not replies',
        (tester) async {
      _setPhoneViewport(tester);
      var replyCount = 0;
      final router = await _pumpNavigator(
        tester,
        detailsChild: _replyBubble(() => replyCount++),
      );
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(180, 400),
        const Offset(280, 0),
        duration: const Duration(milliseconds: 260),
      );
      await tester.pumpAndSettle();

      expect(replyCount, 0);
      expect(find.text('HOME ROUTE'), findsOneWidget);
      expect(find.text('MESSAGE BUBBLE'), findsNothing);
    });

    testWidgets('RTL swipe toward Reply replies without popping the route',
        (tester) async {
      _setPhoneViewport(tester);
      var replyCount = 0;
      final router = await _pumpNavigator(
        tester,
        textDirection: TextDirection.rtl,
        detailsChild: _replyBubble(() => replyCount++),
      );
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(220, 400),
        const Offset(110, 0),
        duration: const Duration(milliseconds: 260),
      );
      await tester.pumpAndSettle();

      expect(replyCount, 1);
      expect(find.text('MESSAGE BUBBLE'), findsOneWidget);
      expect(find.text('HOME ROUTE'), findsNothing);
    });

    testWidgets('RTL swipe toward Back over a message pops, not replies',
        (tester) async {
      _setPhoneViewport(tester);
      var replyCount = 0;
      final router = await _pumpNavigator(
        tester,
        textDirection: TextDirection.rtl,
        detailsChild: _replyBubble(() => replyCount++),
      );
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(220, 400),
        const Offset(-280, 0),
        duration: const Duration(milliseconds: 260),
      );
      await tester.pumpAndSettle();

      expect(replyCount, 0);
      expect(find.text('HOME ROUTE'), findsOneWidget);
      expect(find.text('MESSAGE BUBBLE'), findsNothing);
    });

    testWidgets('vertical drag over a reply bubble remains owned by ListView',
        (tester) async {
      _setPhoneViewport(tester);
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      var replyCount = 0;
      final router = await _pumpNavigator(
        tester,
        detailsChild: ListView.builder(
          controller: scrollController,
          itemCount: 14,
          itemBuilder: (context, index) => SizedBox(
            height: 100,
            child: index == 4
                ? ZenoraSwipeToReply(
                    onReply: () => replyCount++,
                    child: const ColoredBox(
                      color: Color(0xFF334155),
                      child: Center(child: Text('SCROLLABLE MESSAGE BUBBLE')),
                    ),
                  )
                : Center(child: Text('ROW $index')),
          ),
        ),
      );
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(180, 450),
        const Offset(0, -300),
        duration: const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();

      expect(scrollController.offset, greaterThan(0));
      expect(replyCount, 0);
      expect(find.text('SCROLLABLE MESSAGE BUBBLE'), findsOneWidget);
      expect(find.text('HOME ROUTE'), findsNothing);
    });
  });
}
