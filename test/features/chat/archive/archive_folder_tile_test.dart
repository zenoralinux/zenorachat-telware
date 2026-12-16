// Flutter 3.29-compatible archive row regression coverage.
// Flutter 3.29-compatible archive row regression coverage.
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

  testWidgets(
      'archive unread badge matches the compact muted chat-list badge styling',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: ArchiveFolderTile(
              chatCount: 4,
              unreadCount: 125,
              previewText: 'Design, Family, Project',
              onTap: () {},
              onHide: () {},
            ),
          ),
        ),
      ),
    );

    final badgeFinder = find.text('125');
    expect(badgeFinder, findsOneWidget);

    final badgeContainerFinder = find
        .ancestor(of: badgeFinder, matching: find.byType(Container))
        .first;
    final badgeContainer = tester.widget<Container>(badgeContainerFinder);
    final decoration = badgeContainer.decoration! as BoxDecoration;
    expect(decoration.color, const Color(0xFF8E8E93));
    expect(decoration.borderRadius, BorderRadius.circular(12));
    expect(
      badgeContainer.padding,
      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    );

    final badgeText = tester.widget<Text>(badgeFinder);
    expect(badgeText.style?.fontSize, 10);
    expect(badgeText.style?.color, Colors.white);

    final rowRect = tester.getRect(find.byType(ArchiveFolderTile));
    final badgeRect = tester.getRect(badgeFinder);
    expect(badgeRect.left, greaterThanOrEqualTo(rowRect.left));
    expect(badgeRect.right, lessThanOrEqualTo(rowRect.right));
  });

  testWidgets('swiping archive folder out of the list hides it',
      (tester) async {
    var hideCount = 0;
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
