import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/models/zenora_reaction_policy.dart';
import 'package:telware_cross_platform/features/chat/utils/message_selection_state.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_messages_list.dart';
import 'package:telware_cross_platform/features/chat/view/widget/floating_menu_overlay.dart';

MessageModel _message(String id, String text, {String senderId = 'other-user'}) => MessageModel(
      id: id,
      localId: 'local-$id',
      senderId: senderId,
      messageType: MessageType.normal,
      messageContentType: MessageContentType.text,
      content: TextContent(text),
      timestamp: DateTime.utc(2026, 12, 17, 10, int.parse(id)),
      userStates: <String, MessageState>{},
    );

class _SelectionHost extends StatefulWidget {
  const _SelectionHost();

  @override
  State<_SelectionHost> createState() => _SelectionHostState();
}

class _SelectionHostState extends State<_SelectionHost> {
  final ScrollController _scrollController = ScrollController();
  final List<MessageModel> _messages = <MessageModel>[
    _message('1', 'First message'),
    _message('2', 'Second message'),
    _message('3', 'Third message', senderId: ''),
  ];
  final Set<String> _selected = <String>{};
  late final ChatModel _chat = ChatModel(
    id: '10',
    title: 'Test chat',
    userIds: <String>['other-user'],
    type: ChatType.private,
    messages: _messages,
  );

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _toggle(MessageModel message) {
    final key = messageSelectionKey('10', message);
    setState(() {
      if (!_selected.add(key)) _selected.remove(key);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Text('selected:${_selected.length}'),
              Expanded(
                child: ChatMessagesList(
                  scrollController: _scrollController,
                  chatContent: _messages,
                  selectedMessageKeys: Set<String>.unmodifiable(_selected),
                  selectionRoomId: '10',
                  type: ChatType.private,
                  messageMatches: const <int, List<MapEntry<int, int>>>{},
                  replyMessage: null,
                  chatId: '10',
                  pinnedMessages: <MessageModel>[],
                  messages: _messages,
                  updateChatMessages: (_) {},
                  onPin: (_) {},
                  onLongPress: _toggle,
                  onReply: (_) {},
                  onEdit: (_) {},
                  chat: _chat,
                  reactionPolicy: const ZenoraReactionPolicy(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _longPressAndSelect(WidgetTester tester, Finder row) async {
  await tester.longPress(row);
  await tester.pumpAndSettle();
  expect(find.byType(FloatingMenuOverlay), findsOneWidget);
  await tester.tap(find.text('Select message'));
  await tester.pumpAndSettle();
  expect(find.byType(FloatingMenuOverlay), findsNothing);
}

ValueKey<String> _rowKey(MessageModel message) => ValueKey<String>(
      'message-selection-row:${messageSelectionKey('10', message)}',
    );

void main() {
  group('ChatMessagesList message selection gestures', () {
    testWidgets('long press opens menu; Select message enters selection mode',
        (tester) async {
      await tester.pumpWidget(const _SelectionHost());
      await tester.pumpAndSettle();

      await _longPressAndSelect(
        tester,
        find.byKey(_rowKey(_message('1', 'First message'))),
      );
      expect(find.text('selected:1'), findsOneWidget);

      await tester.tap(find.byKey(_rowKey(_message('2', 'Second message'))));
      await tester.pumpAndSettle();
      expect(find.text('selected:2'), findsOneWidget);

      await tester.tap(find.byKey(_rowKey(_message('1', 'First message'))));
      await tester.pumpAndSettle();
      expect(find.text('selected:1'), findsOneWidget);

      await tester.tap(find.byKey(_rowKey(_message('2', 'Second message'))));
      await tester.pumpAndSettle();
      expect(find.text('selected:0'), findsOneWidget);
    });

    testWidgets('empty space opposite a sent message selects it in selection mode',
        (tester) async {
      await tester.pumpWidget(const _SelectionHost());
      await tester.pumpAndSettle();

      await _longPressAndSelect(
        tester,
        find.byKey(_rowKey(_message('1', 'First message'))),
      );
      expect(find.text('selected:1'), findsOneWidget);

      final row = find.byKey(_rowKey(_message('3', 'Third message')));
      final rect = tester.getRect(row);
      // This fixture renders the sent message on the right, leaving the
      // leading edge of its full-width row available for selection.
      await tester.tapAt(Offset(rect.left + 5, rect.center.dy));
      await tester.pumpAndSettle();

      expect(find.text('selected:2'), findsOneWidget);
    });

    testWidgets('selected row tint spans the full width with square edges',
        (tester) async {
      tester.view.physicalSize = const Size(420, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const _SelectionHost());
      await tester.pumpAndSettle();
      final first = find.byKey(_rowKey(_message('1', 'First message')));
      await _longPressAndSelect(tester, first);

      final rowRect = tester.getRect(first);
      final animated = tester.widgetList<AnimatedContainer>(
        find.descendant(of: first, matching: find.byType(AnimatedContainer)),
      ).first;
      final decoration = animated.decoration! as BoxDecoration;

      expect(rowRect.left, closeTo(0, 0.5));
      expect(rowRect.right, closeTo(420, 0.5));
      expect(decoration.borderRadius, isNull);
    });

    testWidgets('selection mode consumes bubble taps instead of opening message actions',
        (tester) async {
      await tester.pumpWidget(const _SelectionHost());
      await tester.pumpAndSettle();

      final first = find.byKey(_rowKey(_message('1', 'First message')));
      await tester.longPress(first);
      await tester.pumpAndSettle();
      expect(find.text('selected:1'), findsOneWidget);

      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(find.text('selected:0'), findsOneWidget);
      expect(find.byType(FloatingMenuOverlay), findsNothing);
    });
  });
}
