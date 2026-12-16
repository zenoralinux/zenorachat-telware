import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/archive_swipe_widgets.dart';

void main() {
  testWidgets('archive folder row shows Telegram-style title and chat preview',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ArchiveFolderTile(
            chatCount: 3,
            unreadCount: 1,
            previewText: 'Design, Family, Project',
            onTap: () {},
            onHide: () {},
          ),
        ),
      ),
    );

    expect(find.text('Archived Chats'), findsOneWidget);
    expect(find.text('Design, Family, Project'), findsOneWidget);
    expect(find.text('3 chats'), findsNothing);
    expect(find.text('Hide'), findsNothing);
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('swiping archive folder out of the list hides it',
      (tester) async {
    var hideCount = 0;
    await tester.view.setPhysicalSize(const Size(400, 800));
    await tester.view.setDevicePixelRatio(1);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: ArchiveFolderTile(
                chatCount: 2,
                unreadCount: 0,
                previewText: 'Work, Friends',
                onTap: () {},
                onHide: () => hideCount++,
              ),
            ),
          ),
        ),
      ),
    );

    await tester.drag(
      find.byType(ArchiveFolderTile),
      const Offset(-220, 0),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));

    expect(hideCount, 1);
  });

  testWidgets('tapping archive folder opens its destination',
      (tester) async {
    var tapCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ArchiveFolderTile(
            chatCount: 1,
            unreadCount: 0,
            previewText: 'Work',
            onTap: () => tapCount++,
            onHide: () {},
          ),
        ),
      ),
    );

    await tester.tap(find.text('Archived Chats'));
    await tester.pump();

    expect(tapCount, 1);
  });
}
