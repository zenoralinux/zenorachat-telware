import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/routes/telegram_swipe_page.dart';

void main() {
  for (final roomType in <String>['Group', 'Channel']) {
    testWidgets(
      'Edit $roomType opens from Chat Info and returns a saved result',
      (tester) async {
        bool? savedResult;
        final router = GoRouter(
          initialLocation: '/chat-info',
          routes: [
            GoRoute(
              path: '/chat-info',
              builder: (context, state) => Scaffold(
                body: Builder(
                  builder: (context) => FilledButton(
                    onPressed: () async {
                      savedResult = await context.pushNamed<bool>(
                        Routes.editGroupRouteName,
                        extra: roomType,
                      );
                    },
                    child: const Text('Edit group or channel'),
                  ),
                ),
              ),
            ),
            GoRoute(
              name: Routes.editGroupRouteName,
              path: Routes.editGroupScreen,
              pageBuilder: (context, state) => TelegramSwipePage<bool>(
                key: state.pageKey,
                child: Scaffold(
                  body: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text('Edit ${state.extra as String}'),
                      FilledButton(
                        onPressed: () => context.pop(true),
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
        addTearDown(router.dispose);

        expect(Routes.editGroupScreen, startsWith('/'));
        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.tap(find.text('Edit group or channel'));
        await tester.pumpAndSettle();

        expect(find.text('Edit $roomType'), findsOneWidget);
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        expect(savedResult, isTrue);
        expect(find.text('Edit group or channel'), findsOneWidget);
      },
    );
  }
}
