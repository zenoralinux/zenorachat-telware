import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/routes/zenora_swipe_back_page.dart';

Future<GoRouter> _pumpNavigation(
  WidgetTester tester, {
  bool swipeBackEnabled = true,
  WidgetBuilder? detailsBuilder,
}) async {
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => Scaffold(
          body: Center(
            child: ElevatedButton(
              key: const ValueKey('open-details'),
              onPressed: () => context.push('/details'),
              child: const Text('Open details'),
            ),
          ),
        ),
      ),
      GoRoute(
        path: '/details',
        pageBuilder: (context, state) => ZenoraSwipeBackPage<void>(
          key: state.pageKey,
          swipeBackEnabled: swipeBackEnabled,
          child: detailsBuilder?.call(context) ??
              const Scaffold(
                body: Center(child: Text('Details page')),
              ),
        ),
      ),
    ],
  );

  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('open-details')));
  await tester.pumpAndSettle();
  return router;
}

void main() {
  group('Zenora Telegram-style swipe-back route', () {
    testWidgets('a deliberate rightward swipe pops the current route',
        (tester) async {
      final router = await _pumpNavigation(tester);
      addTearDown(router.dispose);

      expect(find.text('Details page'), findsOneWidget);
      await tester.dragFrom(
        const Offset(12, 400),
        const Offset(250, 0),
        duration: const Duration(milliseconds: 260),
      );
      await tester.pumpAndSettle();

      expect(find.text('Open details'), findsOneWidget);
      expect(find.text('Details page'), findsNothing);
    });

    testWidgets('a leftward swipe is never treated as back', (tester) async {
      final router = await _pumpNavigation(tester);
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(280, 400),
        const Offset(-220, 0),
        duration: const Duration(milliseconds: 260),
      );
      await tester.pumpAndSettle();

      expect(find.text('Details page'), findsOneWidget);
    });

    testWidgets('a vertical drag is never treated as back', (tester) async {
      final router = await _pumpNavigation(tester);
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(180, 400),
        const Offset(0, 230),
        duration: const Duration(milliseconds: 260),
      );
      await tester.pumpAndSettle();

      expect(find.text('Details page'), findsOneWidget);
    });

    testWidgets('an excluded full-screen route does not capture back swipes',
        (tester) async {
      final router = await _pumpNavigation(
        tester,
        swipeBackEnabled: false,
      );
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(12, 400),
        const Offset(250, 0),
        duration: const Duration(milliseconds: 260),
      );
      await tester.pumpAndSettle();

      expect(find.text('Details page'), findsOneWidget);
    });

    testWidgets('a horizontally scrollable child owns a rightward drag when it can move toward its start',
        (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      final router = await _pumpNavigation(
        tester,
        detailsBuilder: (context) => Scaffold(
          body: ListView(
            key: const ValueKey('horizontal-content'),
            controller: controller,
            scrollDirection: Axis.horizontal,
            children: List<Widget>.generate(
              8,
              (index) => SizedBox(
                width: 140,
                child: Center(child: Text('horizontal-$index')),
              ),
            ),
          ),
        ),
      );
      addTearDown(router.dispose);

      controller.jumpTo(180);
      await tester.pumpAndSettle();
      final before = controller.offset;

      await tester.dragFrom(
        const Offset(180, 400),
        const Offset(190, 0),
        duration: const Duration(milliseconds: 300),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('horizontal-content')), findsOneWidget);
      expect(controller.offset, lessThan(before));
      expect(find.text('Open details'), findsNothing);
    });

    testWidgets('a PageView owns a leftward swipe to advance its own pages',
        (tester) async {
      final controller = PageController();
      addTearDown(controller.dispose);

      final router = await _pumpNavigation(
        tester,
        detailsBuilder: (context) => Scaffold(
          body: PageView(
            controller: controller,
            children: const [
              Center(child: Text('media-0')),
              Center(child: Text('media-1')),
              Center(child: Text('media-2')),
            ],
          ),
        ),
      );
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(280, 400),
        const Offset(-220, 0),
        duration: const Duration(milliseconds: 280),
      );
      await tester.pumpAndSettle();

      expect(find.text('media-1'), findsOneWidget);
      expect(find.text('Open details'), findsNothing);
    });

    testWidgets('a custom horizontal media control keeps ownership of its drag',
        (tester) async {
      var updates = 0;
      final router = await _pumpNavigation(
        tester,
        detailsBuilder: (context) => Scaffold(
          body: Center(
            child: GestureDetector(
              key: const ValueKey('voice-waveform'),
              onHorizontalDragStart: (_) {},
              onHorizontalDragUpdate: (_) => updates++,
              child: const SizedBox(
                width: 280,
                height: 56,
                child: ColoredBox(color: Colors.blueGrey),
              ),
            ),
          ),
        ),
      );
      addTearDown(router.dispose);

      await tester.dragFrom(
        const Offset(80, 400),
        const Offset(200, 0),
        duration: const Duration(milliseconds: 280),
      );
      await tester.pumpAndSettle();

      expect(updates, greaterThan(0));
      expect(find.text('Details page'), findsOneWidget);
    });

    testWidgets('a horizontal child at its start yields an outward back swipe',
        (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      final router = await _pumpNavigation(
        tester,
        detailsBuilder: (context) => Scaffold(
          body: ListView(
            controller: controller,
            scrollDirection: Axis.horizontal,
            children: List<Widget>.generate(
              8,
              (index) => SizedBox(
                width: 140,
                child: Center(child: Text('start-$index')),
              ),
            ),
          ),
        ),
      );
      addTearDown(router.dispose);

      expect(controller.offset, 0);
      await tester.dragFrom(
        const Offset(12, 400),
        const Offset(240, 0),
        duration: const Duration(milliseconds: 260),
      );
      await tester.pumpAndSettle();

      expect(find.text('Open details'), findsOneWidget);
      expect(find.text('start-0'), findsNothing);
    });

    testWidgets('the back gesture is suspended while the keyboard is visible',
        (tester) async {
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: ElevatedButton(
                onPressed: () => context.push('/details'),
                child: const Text('Open details'),
              ),
            ),
          ),
          GoRoute(
            path: '/details',
            pageBuilder: (context, state) => ZenoraSwipeBackPage<void>(
              key: state.pageKey,
              child: const Scaffold(body: Text('Keyboard page')),
            ),
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              viewInsets: const EdgeInsets.only(bottom: 280),
            ),
            child: child!,
          ),
        ),
      );
      addTearDown(router.dispose);
      await tester.tap(find.text('Open details'));
      await tester.pumpAndSettle();

      await tester.dragFrom(
        const Offset(12, 400),
        const Offset(250, 0),
        duration: const Duration(milliseconds: 260),
      );
      await tester.pumpAndSettle();

      expect(find.text('Keyboard page'), findsOneWidget);
    });
  });
}
