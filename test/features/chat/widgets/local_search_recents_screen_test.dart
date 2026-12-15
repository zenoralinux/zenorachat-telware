import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/features/chat/models/search_recent_entry.dart';
import 'package:telware_cross_platform/features/chat/view/screens/create_chat_screen.dart';
import 'package:telware_cross_platform/features/chat/services/local_search_recents_store.dart';

Future<void> _pumpSearchScreen(WidgetTester tester) async {
  // Adjacent TabBarView pages can contain the app's looping empty-state
  // animation. Pump the route transition for a fixed duration instead of
  // waiting for every off-screen animation in the tree to settle.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
}

UserModel _currentUser() => UserModel(
      username: 'milad',
      screenFirstName: 'Milad',
      screenLastName: '',
      email: '',
      status: 'online',
      bio: '',
      maxFileSize: 0,
      automaticDownloadEnable: false,
      lastSeenPrivacy: '',
      readReceiptsEnablePrivacy: false,
      storiesPrivacy: '',
      picturePrivacy: '',
      invitePermissionsPrivacy: '',
      phone: '',
      id: '1',
    );

void main() {
  late Directory tempDirectory;
  late Box<String> box;
  late LocalSearchRecentsStore store;

  setUpAll(() async {
    tempDirectory = await Directory.systemTemp.createTemp(
      'zenora-search-screen-',
    );
    Hive.init(tempDirectory.path);
    box = await Hive.openBox<String>(LocalSearchRecentsStore.boxName);
  });

  setUp(() async {
    await box.clear();
    store = LocalSearchRecentsStore(box, scopeId: '1');
  });

  tearDownAll(() async {
    await box.close();
    await Hive.close();
    await tempDirectory.delete(recursive: true);
  });

  testWidgets('shows previously opened results before a query is entered', (
    tester,
  ) async {
    await store.record(
      SearchRecentEntry.room(
        id: '88',
        title: 'Ali Updates',
        roomType: 'channel',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          userProvider.overrideWith((ref) => _currentUser()),
        ],
        child: const MaterialApp(home: CreateChatScreen()),
      ),
    );
    await _pumpSearchScreen(tester);

    expect(find.text('Recent searches'), findsOneWidget);
    expect(find.text('Ali Updates'), findsOneWidget);
    expect(find.text('Channel'), findsOneWidget);
    expect(find.text('No results'), findsNothing);
  });

  testWidgets('long press asks for confirmation and removes only that result', (
    tester,
  ) async {
    await store.record(
      SearchRecentEntry.room(
        id: '88',
        title: 'Ali Updates',
        roomType: 'channel',
      ),
    );
    await store.record(
      SearchRecentEntry.user(
        id: '42',
        title: 'Ali Reza',
        username: 'ali_reza',
        firstName: 'Ali',
        lastName: 'Reza',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          userProvider.overrideWith((ref) => _currentUser()),
        ],
        child: const MaterialApp(home: CreateChatScreen()),
      ),
    );
    await _pumpSearchScreen(tester);

    await tester.longPress(find.byKey(const ValueKey('search-recent-room:88')));
    await _pumpSearchScreen(tester);

    expect(find.text('Remove from Recent Searches'), findsOneWidget);
    expect(find.text('Remove "Ali Updates" from your recent searches?'),
        findsOneWidget);
    expect(store.read(), hasLength(2));

    await tester.tap(find.text('Remove'));
    await _pumpSearchScreen(tester);

    expect(find.text('Ali Updates'), findsNothing);
    expect(find.text('Ali Reza'), findsOneWidget);
    expect(store.read().map((entry) => entry.storageKey), ['user:42']);
  });

  testWidgets('cancel keeps the selected recent result', (tester) async {
    await store.record(
      SearchRecentEntry.room(
        id: '88',
        title: 'Ali Updates',
        roomType: 'channel',
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          userProvider.overrideWith((ref) => _currentUser()),
        ],
        child: const MaterialApp(home: CreateChatScreen()),
      ),
    );
    await _pumpSearchScreen(tester);

    await tester.longPress(find.byKey(const ValueKey('search-recent-room:88')));
    await _pumpSearchScreen(tester);
    await tester.tap(find.text('Cancel'));
    await _pumpSearchScreen(tester);

    expect(find.text('Ali Updates'), findsOneWidget);
    expect(store.read(), hasLength(1));
  });
}
