import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/routes/telegram_swipe_page.dart';
import 'package:telware_cross_platform/features/chat/view/widget/archive_swipe_widgets.dart';

Future<GoRouter> _pumpNavigator(
  WidgetTester tester, {
  TelegramSwipeBackMode mode = TelegramSwipeBackMode.fullScreen,
  Widget? detailsChild,
  TextDirection textDirection = TextDirection.ltr,
}) async {
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        pageBuilder: (context, state) => TelegramSwipePage<void>(
          key: state.pageKey,
          child: Scaffold(
            backgroundColor: Colors.blue,
            body: Center(
              child: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => context.push('/details'),
                  child: const Text('OPEN DETAILS'),
                ),
              ),
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/details',
        pageBuilder: (context, state) => TelegramSwipePage<void>(
          key: state.pageKey,
          swipeBackMode: mode,
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: detailsChild ?? const Center(child: Text('DETAILS')),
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
  await tester.tap(find.text('OPEN DETAILS'));
  await tester.pumpAndSettle();
  return router;
}

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  test('TelegramSwipePage defaults to full-screen back for regular pages', () {
    const page = TelegramSwipePage<void>(child: SizedBox.shrink());
    expect(page.swipeBackMode, TelegramSwipeBackMode.fullScreen);
  });

  group('Telegram-style interactive back route', () {
    testWidgets('a full-screen drag reveals the previous route while moving',
        (tester) async {
      _setPhoneViewport(tester);
      final router = await _pumpNavigator(tester);
      addTearDown(router.dispose);

      final gesture = await tester.startGesture(const Offset(190, 400));
      await gesture.moveBy(const Offset(100, 0));
      await tester.pump();

      expect(find.text('DETAILS'), findsOneWidget);
      expect(find.text('OPEN DETAILS'), findsOneWidget);

      await gesture.moveBy(const Offset(190, 0));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.text('OPEN DETAILS'), findsOneWidget);
      expect(find.text('DETAILS'), findsNothing);
    });

    testWidgets('an opposite-direction horizontal drag is not claimed',
        (tester) async {
      _setPhoneViewport(tester);
      final router = await _pumpNavigator(tester);
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(190, 400),
        const Offset(-240, 0),
      );
      await tester.pumpAndSettle();

      expect(find.text('DETAILS'), findsOneWidget);
      expect(find.text('OPEN DETAILS'), findsNothing);
    });

    testWidgets('cancel settle continues from the released finger position',
        (tester) async {
      _setPhoneViewport(tester);
      final router = await _pumpNavigator(tester);
      addTearDown(router.dispose);

      final gesture = await tester.startGesture(const Offset(190, 400));
      await gesture.moveBy(const Offset(90, 0));
      await tester.pump();

      final transitionsBeforeRelease =
          tester.widgetList<SlideTransition>(find.byType(SlideTransition)).toList();
      final positionBeforeRelease =
          transitionsBeforeRelease.last.position.value.dx;

      await gesture.up();
      await tester.pump(const Duration(milliseconds: 16));

      final transitionsAfterRelease =
          tester.widgetList<SlideTransition>(find.byType(SlideTransition)).toList();
      final positionAfterRelease =
          transitionsAfterRelease.last.position.value.dx;

      expect(
        (positionAfterRelease - positionBeforeRelease).abs(),
        lessThan(0.1),
        reason: 'the page must settle from the current finger position',
      );
      await tester.pumpAndSettle();
      expect(find.text('DETAILS'), findsOneWidget);
    });

    testWidgets('a short drag settles back to the current page',
        (tester) async {
      _setPhoneViewport(tester);
      final router = await _pumpNavigator(tester);
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(190, 400),
        const Offset(28, 0),
      );
      await tester.pumpAndSettle();

      expect(find.text('DETAILS'), findsOneWidget);
      expect(find.text('OPEN DETAILS'), findsNothing);
    });

    testWidgets('edge-only mode ignores drags that start away from the edge',
        (tester) async {
      _setPhoneViewport(tester);
      final router = await _pumpNavigator(
        tester,
        mode: TelegramSwipeBackMode.edgeOnly,
      );
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(190, 400),
        const Offset(300, 0),
      );
      await tester.pumpAndSettle();

      expect(find.text('DETAILS'), findsOneWidget);
    });

    testWidgets('edge-only mode allows a back drag from the leading edge',
        (tester) async {
      _setPhoneViewport(tester);
      final router = await _pumpNavigator(
        tester,
        mode: TelegramSwipeBackMode.edgeOnly,
      );
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(8, 400),
        const Offset(300, 0),
      );
      await tester.pumpAndSettle();

      expect(find.text('OPEN DETAILS'), findsOneWidget);
      expect(find.text('DETAILS'), findsNothing);
    });

    testWidgets(
        'Archived Chats back swipe pops from the middle of a row in LTR',
        (tester) async {
      _setPhoneViewport(tester);
      final router = await _pumpNavigator(
        tester,
        mode: TelegramSwipeBackMode.fullScreen,
        detailsChild: Center(
          child: SizedBox(
            width: 400,
            height: 80,
            child: ChatArchiveSwipeAction(
              isArchived: true,
              onAction: () async {},
              child: const ColoredBox(
                color: Colors.black12,
                child: Center(child: Text('ARCHIVED CHAT ROW')),
              ),
            ),
          ),
        ),
      );
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(190, 400),
        const Offset(260, 0),
      );
      await tester.pumpAndSettle();

      expect(find.text('OPEN DETAILS'), findsOneWidget);
      expect(find.text('ARCHIVED CHAT ROW'), findsNothing);
    });

    testWidgets(
        'Archived row Restore swipe remains owned by the row in LTR',
        (tester) async {
      _setPhoneViewport(tester);
      var restoreCount = 0;
      final router = await _pumpNavigator(
        tester,
        mode: TelegramSwipeBackMode.fullScreen,
        detailsChild: Center(
          child: SizedBox(
            width: 400,
            height: 80,
            child: ChatArchiveSwipeAction(
              isArchived: true,
              onAction: () async {
                restoreCount++;
              },
              child: const ColoredBox(
                color: Colors.black12,
                child: Center(child: Text('ARCHIVED CHAT ROW')),
              ),
            ),
          ),
        ),
      );
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(190, 400),
        const Offset(-110, 0),
      );
      await tester.pumpAndSettle();

      expect(restoreCount, 1);
      expect(find.text('ARCHIVED CHAT ROW'), findsOneWidget);
      expect(find.text('OPEN DETAILS'), findsNothing);
    });

    testWidgets(
        'Archived Chats back swipe pops from the middle of a row in RTL',
        (tester) async {
      _setPhoneViewport(tester);
      final router = await _pumpNavigator(
        tester,
        mode: TelegramSwipeBackMode.fullScreen,
        textDirection: TextDirection.rtl,
        detailsChild: Center(
          child: SizedBox(
            width: 400,
            height: 80,
            child: ChatArchiveSwipeAction(
              isArchived: true,
              onAction: () async {},
              child: const ColoredBox(
                color: Colors.black12,
                child: Center(child: Text('ARCHIVED CHAT ROW')),
              ),
            ),
          ),
        ),
      );
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(190, 400),
        const Offset(-260, 0),
      );
      await tester.pumpAndSettle();

      expect(find.text('OPEN DETAILS'), findsOneWidget);
      expect(find.text('ARCHIVED CHAT ROW'), findsNothing);
    });

    testWidgets(
        'Archived row Restore swipe remains owned by the row in RTL',
        (tester) async {
      _setPhoneViewport(tester);
      var restoreCount = 0;
      final router = await _pumpNavigator(
        tester,
        mode: TelegramSwipeBackMode.fullScreen,
        textDirection: TextDirection.rtl,
        detailsChild: Center(
          child: SizedBox(
            width: 400,
            height: 80,
            child: ChatArchiveSwipeAction(
              isArchived: true,
              onAction: () async {
                restoreCount++;
              },
              child: const ColoredBox(
                color: Colors.black12,
                child: Center(child: Text('ARCHIVED CHAT ROW')),
              ),
            ),
          ),
        ),
      );
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(190, 400),
        const Offset(110, 0),
      );
      await tester.pumpAndSettle();

      expect(restoreCount, 1);
      expect(find.text('ARCHIVED CHAT ROW'), findsOneWidget);
      expect(find.text('OPEN DETAILS'), findsNothing);
    });

    testWidgets(
        'the first Archived Chats back gesture exits selection before popping',
        (tester) async {
      _setPhoneViewport(tester);
      var selectionMode = true;
      final router = await _pumpNavigator(
        tester,
        mode: TelegramSwipeBackMode.fullScreen,
        detailsChild: StatefulBuilder(
          builder: (context, setState) => PopScope<void>(
            canPop: !selectionMode,
            onPopInvokedWithResult: (didPop, result) {
              if (!didPop && selectionMode) {
                setState(() => selectionMode = false);
              }
            },
            child: Center(
              child: Text(
                selectionMode ? 'ARCHIVE SELECTION' : 'ARCHIVED CHATS',
              ),
            ),
          ),
        ),
      );
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(190, 400),
        const Offset(260, 0),
      );
      await tester.pumpAndSettle();

      expect(find.text('ARCHIVED CHATS'), findsOneWidget);
      expect(find.text('OPEN DETAILS'), findsNothing);

      await tester.dragFrom(
        const Offset(190, 400),
        const Offset(260, 0),
      );
      await tester.pumpAndSettle();

      expect(find.text('OPEN DETAILS'), findsOneWidget);
      expect(find.text('ARCHIVED CHATS'), findsNothing);
    });

    testWidgets('the archived chat list still accepts vertical scrolling',
        (tester) async {
      _setPhoneViewport(tester);
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      final router = await _pumpNavigator(
        tester,
        mode: TelegramSwipeBackMode.fullScreen,
        detailsChild: ListView.builder(
          controller: scrollController,
          itemCount: 12,
          itemBuilder: (context, index) => SizedBox(
            height: 100,
            child: ChatArchiveSwipeAction(
              isArchived: true,
              onAction: () async {},
              child: ColoredBox(
                color: Colors.black12,
                child: Center(child: Text('ARCHIVED ROW $index')),
              ),
            ),
          ),
        ),
      );
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(200, 400),
        const Offset(0, -320),
      );
      await tester.pumpAndSettle();

      expect(scrollController.offset, greaterThan(0));
      expect(find.text('OPEN DETAILS'), findsNothing);
    });

    testWidgets('a new back drag still works after the page has scrolled',
        (tester) async {
      _setPhoneViewport(tester);
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);
      final router = await _pumpNavigator(
        tester,
        detailsChild: ListView.builder(
          controller: scrollController,
          itemCount: 14,
          itemBuilder: (context, index) => SizedBox(
            height: 100,
            child: Center(child: Text('SCROLL ROW $index')),
          ),
        ),
      );
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(200, 400),
        const Offset(0, -320),
      );
      await tester.pumpAndSettle();
      expect(scrollController.offset, greaterThan(0));

      await tester.dragFrom(
        const Offset(190, 400),
        const Offset(300, 0),
      );
      await tester.pumpAndSettle();

      expect(find.text('OPEN DETAILS'), findsOneWidget);
      expect(find.text('SCROLL ROW 0'), findsNothing);
    });

    testWidgets('disabled mode never pops the current route by dragging',
        (tester) async {
      _setPhoneViewport(tester);
      final router = await _pumpNavigator(
        tester,
        mode: TelegramSwipeBackMode.disabled,
      );
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(190, 400),
        const Offset(300, 0),
      );
      await tester.pumpAndSettle();

      expect(find.text('DETAILS'), findsOneWidget);
    });

    testWidgets('a local PopScope consumes back before the route is popped',
        (tester) async {
      _setPhoneViewport(tester);
      var handled = false;
      final router = await _pumpNavigator(
        tester,
        detailsChild: StatefulBuilder(
          builder: (context, setState) => PopScope<void>(
            canPop: false,
            onPopInvokedWithResult: (didPop, result) {
              if (!didPop) setState(() => handled = true);
            },
            child: Center(
              child: Text(handled ? 'LOCAL BACK HANDLED' : 'DETAILS'),
            ),
          ),
        ),
      );
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(190, 400),
        const Offset(300, 0),
      );
      await tester.pumpAndSettle();

      expect(handled, isTrue);
      expect(find.text('LOCAL BACK HANDLED'), findsOneWidget);
      expect(find.text('OPEN DETAILS'), findsNothing);
    });

    testWidgets('a nested horizontal PageView keeps ownership of its swipe',
        (tester) async {
      _setPhoneViewport(tester);
      final pageController = PageController();
      addTearDown(pageController.dispose);
      final router = await _pumpNavigator(
        tester,
        detailsChild: PageView(
          controller: pageController,
          children: const [
            Center(child: Text('INNER PAGE ONE')),
            Center(child: Text('INNER PAGE TWO')),
          ],
        ),
      );
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(300, 400),
        const Offset(-240, 0),
      );
      await tester.pumpAndSettle();

      expect(find.text('INNER PAGE TWO'), findsOneWidget);
      expect(find.text('OPEN DETAILS'), findsNothing);
      expect(find.text('DETAILS'), findsNothing);
    });
  });
}
