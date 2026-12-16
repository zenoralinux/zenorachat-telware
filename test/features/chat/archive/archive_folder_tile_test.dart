// Flutter 3.29-compatible archive row regression coverage.
// Flutter 3.29-compatible archive row regression coverage.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/archive_swipe_widgets.dart';

Future<void> _performQuickSwipe(
  WidgetTester tester,
  Finder target,
  Offset delta,
) async {
  final gesture = await tester.startGesture(tester.getCenter(target));
  await gesture.moveBy(
    delta,
    timeStamp: const Duration(milliseconds: 20),
  );
  await gesture.up(timeStamp: const Duration(milliseconds: 21));
}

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

  testWidgets('archive unread badge is aligned with the preview line',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: ArchiveFolderTile(
              chatCount: 2,
              unreadCount: 7,
              previewText: 'Design, Family',
              onTap: () {},
              onHide: () {},
            ),
          ),
        ),
      ),
    );

    final previewRect = tester.getRect(find.text('Design, Family'));
    final badgeRect = tester.getRect(find.text('7'));
    expect((previewRect.center.dy - badgeRect.center.dy).abs(), lessThan(5));
  });

  testWidgets('Telegram pull-to-reveal strip matches the archive gesture design',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ArchivePullRevealBanner(
            height: ArchivePullRevealBanner.maxHeight,
          ),
        ),
      ),
    );

    expect(find.text('Release for archive'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(
        const ValueKey<String>('archive-pull-reveal-banner'),
      )).height,
      ArchivePullRevealBanner.maxHeight,
    );
    final blueSurface = tester.widget<DecoratedBox>(
      find.descendant(
        of: find.byKey(
          const ValueKey<String>('archive-pull-reveal-banner'),
        ),
        matching: find.byType(DecoratedBox),
      ).first,
    );
    expect(
      (blueSurface.decoration as BoxDecoration).color,
      const Color(0xFF788DD5),
    );
  });

  testWidgets('short fast swipe in Archived Chats does not restore a chat',
      (tester) async {
    var restoreCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: ChatArchiveSwipeAction(
              isArchived: true,
              onAction: () async {
                restoreCount++;
              },
              child: const SizedBox(
                key: ValueKey<String>('archived-chat-swipe-row'),
                height: 72,
                child: Center(child: Text('Archived chat')),
              ),
            ),
          ),
        ),
      ),
    );

    await _performQuickSwipe(
      tester,
      find.byKey(const ValueKey<String>('archived-chat-swipe-row')),
      const Offset(-52, 0),
    );
    await tester.pumpAndSettle();

    expect(restoreCount, 0);
  });

  testWidgets('deliberate swipe in Archived Chats restores a chat',
      (tester) async {
    var restoreCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: ChatArchiveSwipeAction(
              isArchived: true,
              onAction: () async {
                restoreCount++;
              },
              child: const SizedBox(
                key: ValueKey<String>('archived-chat-swipe-row'),
                height: 72,
                child: Center(child: Text('Archived chat')),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.drag(
      find.byKey(const ValueKey<String>('archived-chat-swipe-row')),
      const Offset(-88, 0),
    );
    await tester.pumpAndSettle();

    expect(restoreCount, 1);
  });

  testWidgets('short fast swipe does not hide the archive folder',
      (tester) async {
    var hideCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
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
    );

    await _performQuickSwipe(
      tester,
      find.byType(ArchiveFolderTile),
      const Offset(-72, 0),
    );
    await tester.pumpAndSettle();

    expect(hideCount, 0);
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
