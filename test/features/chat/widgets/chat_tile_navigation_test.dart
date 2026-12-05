import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_tile_widget.dart';

const _chatScreenMarker = 'ZENORA_CHAT_SCREEN_OPENED';

UserModel _testUser({required bool isAdmin}) {
  return UserModel(
    username: 'test-user',
    screenFirstName: 'Test',
    screenLastName: 'User',
    email: '',
    status: '',
    bio: '',
    maxFileSize: 0,
    automaticDownloadEnable: false,
    lastSeenPrivacy: '',
    readReceiptsEnablePrivacy: false,
    storiesPrivacy: '',
    picturePrivacy: '',
    invitePermissionsPrivacy: '',
    phone: '',
    id: 'test-user-id',
    isAdmin: isAdmin,
  );
}

Future<GoRouter> _pumpChatTile(
  WidgetTester tester, {
  required bool isAdmin,
  void Function(ChatModel)? onChatSelected,
  void Function(Object?)? onRouteExtra,
}) async {
  final user = _testUser(isAdmin: isAdmin);
  final message = MessageModel(
    id: 'message-1',
    senderId: user.id!,
    messageContentType: MessageContentType.text,
    content: TextContent('Hello'),
    timestamp: DateTime(2026, 12, 5),
    messageType: MessageType.normal,
    userStates: {},
  );
  final chat = ChatModel(
    id: 'zenora-room-42',
    title: 'Test chat',
    messages: [message],
    userIds: [user.id!],
    type: ChatType.private,
  );
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => Scaffold(
          body: ChatTileWidget(
            key: const ValueKey('navigation-test-chat-tile'),
            chatModel: chat,
            displayMessage: message,
            sentByUser: false,
            senderID: user.id!,
            onChatSelected: onChatSelected ?? (_) {},
          ),
        ),
      ),
      GoRoute(
        path: Routes.chatScreen,
        builder: (context, state) {
          onRouteExtra?.call(state.extra);
          return const Scaffold(
            body: Text(_chatScreenMarker),
          );
        },
      ),
    ],
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        userProvider.overrideWith((ref) => user),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void _setTabletViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(900, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  group('Chat tile navigation', () {
    testWidgets('admin tap opens the existing chat screen', (tester) async {
      _setPhoneViewport(tester);
      Object? routeExtra;
      final router = await _pumpChatTile(
        tester,
        isAdmin: true,
        onRouteExtra: (extra) => routeExtra = extra,
      );
      addTearDown(router.dispose);

      await tester.tap(find.byType(InkWell).first);
      await tester.pumpAndSettle();

      expect(find.text(_chatScreenMarker), findsOneWidget);
      expect(routeExtra, isA<ChatModel>());
      expect((routeExtra as ChatModel).id, 'zenora-room-42');
      expect(find.text('Filter chat'), findsNothing);
    });

    testWidgets('regular user tap opens the existing chat screen',
        (tester) async {
      _setPhoneViewport(tester);
      final router = await _pumpChatTile(tester, isAdmin: false);
      addTearDown(router.dispose);

      await tester.tap(find.byType(InkWell).first);
      await tester.pumpAndSettle();

      expect(find.text(_chatScreenMarker), findsOneWidget);
      expect(find.text('Filter chat'), findsNothing);
    });

    testWidgets('admin long-press keeps the filter confirmation available',
        (tester) async {
      _setPhoneViewport(tester);
      final router = await _pumpChatTile(tester, isAdmin: true);
      addTearDown(router.dispose);

      await tester.longPress(find.byType(InkWell).first);
      await tester.pumpAndSettle();

      expect(find.text('Filter chat'), findsOneWidget);
      expect(find.text(_chatScreenMarker), findsNothing);
    });

    testWidgets('regular user long-press does not open admin filter dialog',
        (tester) async {
      _setPhoneViewport(tester);
      final router = await _pumpChatTile(tester, isAdmin: false);
      addTearDown(router.dispose);

      await tester.longPress(find.byType(InkWell).first);
      await tester.pumpAndSettle();

      expect(find.text('Filter chat'), findsNothing);
      expect(find.text(_chatScreenMarker), findsNothing);
    });

    testWidgets('wide layout keeps the existing split-view selection',
        (tester) async {
      _setTabletViewport(tester);
      ChatModel? selectedChat;
      final router = await _pumpChatTile(
        tester,
        isAdmin: true,
        onChatSelected: (chat) => selectedChat = chat,
      );
      addTearDown(router.dispose);

      await tester.tap(find.byType(InkWell).first);
      await tester.pumpAndSettle();

      expect(selectedChat?.id, 'zenora-room-42');
      expect(find.text(_chatScreenMarker), findsNothing);
      expect(find.text('Filter chat'), findsNothing);
    });
  });
}
