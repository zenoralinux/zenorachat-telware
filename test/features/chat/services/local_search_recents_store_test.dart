import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:telware_cross_platform/features/chat/models/search_recent_entry.dart';
import 'package:telware_cross_platform/features/chat/services/local_search_recents_store.dart';

void main() {
  late Directory tempDirectory;
  late Box<String> box;
  late LocalSearchRecentsStore store;

  setUpAll(() async {
    tempDirectory = await Directory.systemTemp.createTemp(
      'zenora-search-recents-',
    );
    Hive.init(tempDirectory.path);
    box = await Hive.openBox<String>('search-recents-test');
  });

  setUp(() async {
    await box.clear();
    store = LocalSearchRecentsStore(box, scopeId: 'test-user');
  });

  tearDownAll(() async {
    await box.close();
    await Hive.close();
    await tempDirectory.delete(recursive: true);
  });

  SearchRecentEntry room(String id, String title) {
    return SearchRecentEntry.room(
      id: id,
      title: title,
      roomType: 'channel',
      photo: '/uploads/$id.jpg',
    );
  }

  group('LocalSearchRecentsStore', () {
    test('stores only explicit result selections and restores the full item', () async {
      final selected = SearchRecentEntry.user(
        id: '42',
        title: 'Ali Reza',
        username: 'ali_reza',
        firstName: 'Ali',
        lastName: 'Reza',
        photo: '/uploads/ali.jpg',
      );

      final saved = await store.record(selected);

      expect(saved, hasLength(1));
      expect(saved.single.kind, 'user');
      expect(saved.single.id, '42');
      expect(saved.single.username, 'ali_reza');
      expect(saved.single.photo, '/uploads/ali.jpg');
      expect(store.read().single.toMap(), selected.toMap());
    });

    test('moves a repeated selection to the top without creating duplicates', () async {
      await store.record(room('10', 'First channel'));
      await store.record(room('20', 'Second channel'));
      await store.record(room('10', 'First channel renamed'));

      final entries = store.read();
      expect(entries, hasLength(2));
      expect(entries.first.id, '10');
      expect(entries.first.title, 'First channel renamed');
      expect(entries.last.id, '20');
    });

    test('keeps each signed-in account history isolated on this device', () async {
      final secondAccountStore = LocalSearchRecentsStore(
        box,
        scopeId: 'another-user',
      );

      await store.record(room('10', 'First account channel'));

      expect(store.read(), hasLength(1));
      expect(secondAccountStore.read(), isEmpty);

      await secondAccountStore.record(room('20', 'Second account channel'));

      expect(store.read().map((entry) => entry.id), ['10']);
      expect(secondAccountStore.read().map((entry) => entry.id), ['20']);
    });

    test('keeps at most twenty most-recently opened results', () async {
      for (var index = 1; index <= 25; index++) {
        await store.record(room('$index', 'Channel $index'));
      }

      final entries = store.read();
      expect(entries, hasLength(LocalSearchRecentsStore.maxEntries));
      expect(entries.first.id, '25');
      expect(entries.last.id, '6');
    });

    test('removes only the selected entry', () async {
      await store.record(room('10', 'First channel'));
      await store.record(room('20', 'Second channel'));

      final remaining = await store.remove('room:10');

      expect(remaining, hasLength(1));
      expect(remaining.single.id, '20');
    });

    test('preserves the message target for a clicked message result', () async {
      final selected = SearchRecentEntry.room(
        id: '88',
        title: 'Zenora News',
        roomType: 'channel',
        userIds: const <String>['1'],
        messageId: '913',
      );

      await store.record(selected);

      expect(store.read().single.messageId, '913');
      expect(store.read().single.userIds, <String>['1']);
    });

    test('ignores a malformed local snapshot without throwing', () async {
      await box.put('clicked-results:test-user', '{not valid json');

      expect(store.read(), isEmpty);
      final entries = await store.record(room('30', 'Valid channel'));
      expect(entries.single.id, '30');
    });
  });
}
