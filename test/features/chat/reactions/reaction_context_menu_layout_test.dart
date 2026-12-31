import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/floating_menu_overlay.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_reaction_emoji_preview.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_reaction_preview_overlay.dart';
import 'package:visibility_detector/visibility_detector.dart';

Finder previewFor(String emoji) => find.byWidgetPredicate(
  (widget) => widget is ZenoraReactionEmojiPreview && widget.emoji == emoji,
);
void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  tearDown(() {
    VisibilityDetectorController.instance.updateInterval =
        const Duration(milliseconds: 500);
  });

  Future<void> pumpMenu(
    WidgetTester tester, {
    required Rect anchorRect,
    required ValueChanged<String> onQuickReact,
    bool showCopy = true,
    bool showMoreReactions = true,
    List<String> quickReactions = const <String>['👍', '❤️', '🔥'],
    Size viewportSize = const Size(400, 800),
    VoidCallback? onDismiss,
  }) async {
    tester.view.physicalSize = viewportSize;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: viewportSize.width,
            height: viewportSize.height,
            child: FloatingMenuOverlay(
              anchorRect: anchorRect,
              isSentByMe: true,
              pinned: false,
              showCopy: showCopy,
              quickReactions: quickReactions,
              onQuickReact: onQuickReact,
              onMoreReactions: showMoreReactions ? () {} : null,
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

  testWidgets('reaction capsule width follows one through five quick emojis',
      (tester) async {
    const emojis = <String>['👍', '❤️', '🔥', '👏', '😂'];
    const expectedWidths = <double>[97, 140, 183, 226, 269];

    for (var count = 1; count <= 5; count++) {
      await pumpMenu(
        tester,
        anchorRect: const Rect.fromLTWH(120, 360, 140, 56),
        quickReactions: emojis.take(count).toList(),
        onQuickReact: (_) {},
      );

      final capsule = find.byKey(
        const ValueKey<String>('quick-reaction-capsule'),
      );
      expect(capsule, findsOneWidget);
      expect(tester.getSize(capsule).width, expectedWidths[count - 1]);
      expect(tester.getSize(capsule).height, 48);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('quick reaction capsule previews play once on menu open', (tester) async {
    await pumpMenu(
      tester,
      anchorRect: const Rect.fromLTWH(120, 360, 140, 56),
      onQuickReact: (_) {},
    );

    final capsule = find.byKey(
      const ValueKey<String>('quick-reaction-capsule'),
    );
    final previews = tester.widgetList<ZenoraReactionEmojiPreview>(
      find.descendant(
        of: capsule,
        matching: find.byType(ZenoraReactionEmojiPreview),
      ),
    );
    expect(previews, hasLength(3));
    expect(previews.every((preview) => !preview.repeat), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('capsule omits the more button width when it is unavailable',
      (tester) async {
    await pumpMenu(
      tester,
      anchorRect: const Rect.fromLTWH(120, 360, 140, 56),
      quickReactions: const <String>['👍'],
      showMoreReactions: false,
      onQuickReact: (_) {},
    );

    final capsule = find.byKey(
      const ValueKey<String>('quick-reaction-capsule'),
    );
    expect(tester.getSize(capsule).width, 57);
    expect(tester.takeException(), isNull);
  });

  testWidgets('quick capsule displays no more than five emoji buttons',
      (tester) async {
    await pumpMenu(
      tester,
      anchorRect: const Rect.fromLTWH(120, 360, 140, 56),
      quickReactions: const <String>[
        '👍', '❤️', '🔥', '👏', '😂', '😮', '😢', '🙏',
      ],
      onQuickReact: (_) {},
    );

    final capsule = find.byKey(
      const ValueKey<String>('quick-reaction-capsule'),
    );
    expect(tester.getSize(capsule).width, 269);
    for (final emoji in const <String>['👍', '❤️', '🔥', '👏', '😂']) {
      expect(find.descendant(of: capsule, matching: previewFor(emoji)),
          findsOneWidget);
    }
    expect(find.descendant(of: capsule, matching: previewFor('😮')),
        findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('capsule respects safe margins on narrow screens', (tester) async {
    await pumpMenu(
      tester,
      anchorRect: const Rect.fromLTWH(42, 360, 140, 56),
      viewportSize: const Size(240, 800),
      quickReactions: const <String>['👍', '❤️', '🔥', '👏', '😂'],
      onQuickReact: (_) {},
    );

    final capsuleRect = tester.getRect(
      find.byKey(const ValueKey<String>('quick-reaction-capsule')),
    );
    expect(capsuleRect.width, 216);
    expect(capsuleRect.left, greaterThanOrEqualTo(12));
    expect(capsuleRect.right, lessThanOrEqualTo(228));
    expect(tester.takeException(), isNull);
  });

  testWidgets('reaction capsule is always above the action menu', (tester) async {
    String? selectedEmoji;
    await pumpMenu(
      tester,
      anchorRect: const Rect.fromLTWH(120, 360, 140, 56),
      onQuickReact: (emoji) => selectedEmoji = emoji,
    );

    final quickEmoji = previewFor('❤️');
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

    final quickRect = tester.getRect(previewFor('👍'));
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

    final quickRect = tester.getRect(previewFor('👍'));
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

  testWidgets('menu is centered on the actual tap point and stays compact',
      (tester) async {
    const tapPoint = Offset(204, 352);
    await pumpMenu(
      tester,
      anchorRect: Rect.fromCenter(center: tapPoint, width: 1, height: 1),
      quickReactions: const <String>[],
      onQuickReact: (_) {},
    );

    final menu = find.byKey(
      const ValueKey<String>('message-action-menu'),
    );
    expect(menu, findsOneWidget);
    final rect = tester.getRect(menu);
    expect((rect.center.dx - tapPoint.dx).abs(), lessThanOrEqualTo(1));
    expect(rect.width, greaterThanOrEqualTo(194));
    expect(rect.width, lessThanOrEqualTo(252));
    expect(rect.right, lessThanOrEqualTo(392));
    expect(rect.left, greaterThanOrEqualTo(8));
    expect(tester.takeException(), isNull);
  });

  testWidgets('menu keeps its bounds when opened from the screen edge',
      (tester) async {
    const tapPoint = Offset(394, 780);
    await pumpMenu(
      tester,
      anchorRect: Rect.fromCenter(center: tapPoint, width: 1, height: 1),
      viewportSize: const Size(400, 800),
      quickReactions: const <String>[],
      onQuickReact: (_) {},
    );

    final rect = tester.getRect(
      find.byKey(const ValueKey<String>('message-action-menu')),
    );
    expect(rect.left, greaterThanOrEqualTo(8));
    expect(rect.right, lessThanOrEqualTo(392));
    expect(rect.top, greaterThanOrEqualTo(8));
    expect(rect.bottom, lessThanOrEqualTo(792));
    expect(tester.takeException(), isNull);
  });

  testWidgets('web parity actions appear only when their callbacks exist',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 800,
            child: FloatingMenuOverlay(
              anchorRect: const Rect.fromLTWH(160, 340, 1, 1),
              isSentByMe: false,
              pinned: false,
              showPin: false,
              showEdit: false,
              showDelete: false,
              onDismiss: () {},
              onReply: () {},
              onCopy: () {},
              onForward: () {},
              onPin: () {},
              onEdit: () {},
              onDelete: () {},
              onSaveToSavedMessages: () {},
              onSaveToGallery: () {},
              onSaveMusic: () {},
              onToggleFavoriteSticker: () {},
              onViewProfile: () {},
              onStartPrivateChat: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (final label in const <String>[
      'Save to Saved Messages',
      'Save to Gallery',
      'Save Music',
      'Toggle Favorite',
      'View Profile',
      'Start Private Chat',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('Pin'), findsNothing);
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Delete'), findsNothing);
    expect(tester.takeException(), isNull);
  });


  testWidgets('system-message menu can expose Delete without normal actions',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 800,
            child: FloatingMenuOverlay(
              anchorRect: const Rect.fromLTWH(170, 350, 1, 1),
              isSentByMe: false,
              pinned: false,
              showReply: false,
              showForward: false,
              showCopy: false,
              showPin: false,
              showEdit: false,
              onDismiss: () {},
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

    expect(find.text('Delete'), findsOneWidget);
    expect(find.text('Reply'), findsNothing);
    expect(find.text('Copy'), findsNothing);
    expect(find.text('Forward'), findsNothing);
    expect(find.text('Pin'), findsNothing);
    expect(find.text('Edit'), findsNothing);
    expect(tester.takeException(), isNull);
  });


  testWidgets(
      'Read by replaces the action list inside the same overlay and returns',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var readerRequests = 0;
    var readerAvatarRequests = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 800,
            child: FloatingMenuOverlay(
              anchorRect: const Rect.fromLTWH(120, 360, 140, 56),
              isSentByMe: true,
              pinned: false,
              showGroupReaders: true,
              readByCount: 1,
              onLoadReaders: () async {
                readerRequests++;
                return <String, dynamic>{
                  'ok': true,
                  'readers_available': true,
                  'reader_count': 1,
                  'readers': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'user_id': 25,
                      'username': 'ariana',
                      'display_name': 'Ariana',
                      'avatar_path': '',
                      'read_at_unix': 1798657380,
                      'reaction_emoji': '❤️',
                    },
                  ],
                };
              },
              onLoadReaderAvatar: ({
                required String userId,
                required String avatarSource,
                required bool isReactionThumbnail,
              }) async {
                readerAvatarRequests++;
                expect(userId, '25');
                expect(avatarSource, isEmpty);
                expect(isReactionThumbnail, isFalse);
                return null;
              },
              onDismiss: () {},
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

    final menu = find.byKey(
      const ValueKey<String>('message-action-menu'),
    );
    expect(menu, findsOneWidget);
    expect(find.text('Reply'), findsOneWidget);

    await tester.tap(find.text('Read by'));
    await tester.pumpAndSettle();

    expect(readerRequests, 1);
    expect(readerAvatarRequests, 1);
    expect(menu, findsOneWidget);
    expect(find.text('Ariana'), findsOneWidget);
    expect(find.text('❤️'), findsOneWidget);
    expect(find.text('Reply'), findsNothing);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(Divider), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('Back to actions'));
    await tester.pumpAndSettle();

    expect(menu, findsOneWidget);
    expect(find.text('Reply'), findsOneWidget);
    expect(find.text('Ariana'), findsNothing);
    expect(tester.takeException(), isNull);
  });


  testWidgets(
      'upper-half reaction preview stays on the source pill and opens card then emoji below it',
      (tester) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var reactionAvatarRequests = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                left: 380,
                top: 350,
                width: 92,
                height: 26,
                child: Builder(
                  builder: (capsuleContext) {
                    BuildContext? emojiContext;
                    return GestureDetector(
                      key: const ValueKey<String>('source-reaction-capsule'),
                      behavior: HitTestBehavior.opaque,
                      onLongPress: () => ZenoraReactionPreviewOverlay.show(
                        context: emojiContext ?? capsuleContext,
                        messageId: 123,
                        emoji: '👍',
                        pillContext: capsuleContext,
                        detailsLoader: () async => <String, dynamic>{
                          'ok': true,
                          'total': 1,
                          'filtered_total': 1,
                          'identities_hidden': false,
                          'users': <Map<String, dynamic>>[
                            <String, dynamic>{
                              'id': 25,
                              'username': 'asa',
                              'display_name': 'Asa',
                              'avatar_url': '',
                              'emoji': '👍',
                              'reacted_at': '2026-12-30 17:00:00',
                            },
                          ],
                        },
                        avatarLoader: ({
                          required String userId,
                          required String avatarSource,
                          required bool isReactionThumbnail,
                        }) async {
                          reactionAvatarRequests++;
                          expect(userId, '25');
                          expect(avatarSource, isEmpty);
                          expect(isReactionThumbnail, isTrue);
                          return null;
                        },
                      ),
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.deepPurple,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        alignment: Alignment.centerLeft,
                        child: LayoutBuilder(
                          builder: (context, _) {
                            emojiContext = context;
                            return const SizedBox(
                              key: ValueKey<String>('source-reaction-emoji'),
                              width: 20,
                              height: 20,
                            );
                          },
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final source = find.byKey(
      const ValueKey<String>('source-reaction-capsule'),
    );
    final sourceRect = tester.getRect(source);
    expect(sourceRect, const Rect.fromLTWH(380, 350, 92, 26));

    await tester.longPress(source);
    await tester.pumpAndSettle();

    expect(find.text('Asa'), findsOneWidget);
    expect(reactionAvatarRequests, 1);
    expect(find.byKey(const ValueKey<String>('reaction-preview-users')),
        findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(Divider), findsNothing);
    expect(tester.getRect(source), sourceRect);

    final emojiRect = tester.getRect(
      find.byKey(const ValueKey<String>('source-reaction-emoji')),
    );
    final previewPillRect = tester.getRect(
      find.byKey(
        const ValueKey<String>('reaction-preview-capsule-surface'),
      ),
    );
    expect(previewPillRect, sourceRect);

    final cardRect = tester.getRect(
      find.byKey(const ValueKey<String>('reaction-preview-card-surface')),
    );
    final heroRect = tester.getRect(
      find.byKey(const ValueKey<String>('reaction-preview-hero-emoji')),
    );
    expect(cardRect.center.dx, closeTo(sourceRect.center.dx, 1));
    expect(cardRect.top, greaterThanOrEqualTo(sourceRect.bottom));
    expect(heroRect.center.dx, closeTo(sourceRect.center.dx, 1));
    expect(heroRect.top, greaterThanOrEqualTo(cardRect.bottom));
    expect(cardRect.height, lessThan(100));
    expect(cardRect.height, greaterThanOrEqualTo(58));
    expect(tester.takeException(), isNull);

    await tester.tapAt(const Offset(8, 780));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('reaction-preview-users')),
        findsNothing);
    expect(tester.getRect(source), sourceRect);
    expect(tester.takeException(), isNull);
  });


  testWidgets(
      'reaction card grows with participants instead of keeping empty height',
      (tester) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: ZenoraReactionPreviewOverlay(
                  messageId: 123,
                  emoji: '👍',
                  anchorRect: const Rect.fromLTWH(380, 350, 20, 20),
                  capsuleAnchorRect: const Rect.fromLTWH(380, 350, 92, 26),
                  onDismiss: () {},
                  detailsLoader: () async => <String, dynamic>{
                    'ok': true,
                    'total': 3,
                    'filtered_total': 3,
                    'identities_hidden': false,
                    'users': <Map<String, dynamic>>[
                      <String, dynamic>{
                        'id': 25,
                        'username': 'asa',
                        'display_name': 'Asa',
                        'avatar_url': '',
                        'reacted_at': '2026-12-30 17:00:00',
                      },
                      <String, dynamic>{
                        'id': 26,
                        'username': 'bea',
                        'display_name': 'Bea',
                        'avatar_url': '',
                        'reacted_at': '2026-12-30 17:01:00',
                      },
                      <String, dynamic>{
                        'id': 27,
                        'username': 'cal',
                        'display_name': 'Cal',
                        'avatar_url': '',
                        'reacted_at': '2026-12-30 17:02:00',
                      },
                    ],
                  },
                  avatarLoader: ({
                    required String userId,
                    required String avatarSource,
                    required bool isReactionThumbnail,
                  }) async => null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Asa'), findsOneWidget);
    expect(find.text('Bea'), findsOneWidget);
    expect(find.text('Cal'), findsOneWidget);
    expect(find.byType(Divider), findsNothing);

    final pillRect = tester.getRect(
      find.byKey(
        const ValueKey<String>('reaction-preview-capsule-surface'),
      ),
    );
    final cardRect = tester.getRect(
      find.byKey(const ValueKey<String>('reaction-preview-card-surface')),
    );
    expect(cardRect.height, greaterThan(160));
    expect(cardRect.height, lessThan(180));
    final heroRect = tester.getRect(
      find.byKey(const ValueKey<String>('reaction-preview-hero-emoji')),
    );
    expect(cardRect.center.dx, closeTo(pillRect.center.dx, 1));
    expect(cardRect.top, greaterThanOrEqualTo(pillRect.bottom));
    expect(heroRect.top, greaterThanOrEqualTo(cardRect.bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'lower-half reaction preview opens large emoji, card, then exact source pill',
      (tester) async {
    tester.view.physicalSize = const Size(600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const pillRect = Rect.fromLTWH(380, 700, 92, 26);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: ZenoraReactionPreviewOverlay(
                  messageId: 123,
                  emoji: '👍',
                  anchorRect: const Rect.fromLTWH(388, 703, 20, 20),
                  capsuleAnchorRect: pillRect,
                  onDismiss: () {},
                  detailsLoader: () async => <String, dynamic>{
                    'ok': true,
                    'total': 1,
                    'filtered_total': 1,
                    'identities_hidden': false,
                    'users': <Map<String, dynamic>>[
                      <String, dynamic>{
                        'id': 25,
                        'username': 'asa',
                        'display_name': 'Asa',
                        'avatar_url': '',
                        'reacted_at': '2026-12-30 17:00:00',
                      },
                    ],
                  },
                  avatarLoader: ({
                    required String userId,
                    required String avatarSource,
                    required bool isReactionThumbnail,
                  }) async => null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final previewPillRect = tester.getRect(
      find.byKey(
        const ValueKey<String>('reaction-preview-capsule-surface'),
      ),
    );
    final cardRect = tester.getRect(
      find.byKey(const ValueKey<String>('reaction-preview-card-surface')),
    );
    final heroRect = tester.getRect(
      find.byKey(const ValueKey<String>('reaction-preview-hero-emoji')),
    );

    expect(previewPillRect, pillRect);
    expect(heroRect.center.dx, closeTo(pillRect.center.dx, 1));
    expect(heroRect.bottom, lessThanOrEqualTo(cardRect.top));
    expect(cardRect.bottom, lessThanOrEqualTo(pillRect.top));
    expect(tester.takeException(), isNull);
  });

}
