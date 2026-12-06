import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_playback_service.dart';

ZenoraMusicTrack makeTrack({
  required String id,
  required String roomId,
}) {
  return ZenoraMusicTrack(
    id: 'music-$id',
    roomId: roomId,
    messageId: id,
    title: 'Track $id',
    artist: 'Artist',
    fileName: 'track-$id.mp3',
    downloadUrl: 'https://example.invalid/track-$id.mp3',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('Zenora room music queue store', () {
    test('keeps queue snapshots isolated per conversation', () {
      final store = ZenoraMusicRoomQueueStore();
      final roomOneTrack = makeTrack(id: '1', roomId: '10');
      final roomTwoTrack = makeTrack(id: '2', roomId: '20');

      store.replace('10', [roomOneTrack]);
      store.replace('20', [roomTwoTrack]);

      expect(store.tracksFor('10').map((item) => item.id), ['music-1']);
      expect(store.tracksFor('20').map((item) => item.id), ['music-2']);
    });

    test('notifies only the queue listener for the updated conversation', () {
      final store = ZenoraMusicRoomQueueStore();
      final roomOne = store.listenableForRoom('10');
      final roomTwo = store.listenableForRoom('20');
      var roomOneUpdates = 0;
      var roomTwoUpdates = 0;

      roomOne.addListener(() => roomOneUpdates++);
      roomTwo.addListener(() => roomTwoUpdates++);

      store.replace('10', [makeTrack(id: '1', roomId: '10')]);

      expect(roomOneUpdates, 1);
      expect(roomTwoUpdates, 0);
      expect(roomOne.value.single.roomId, '10');
      expect(roomTwo.value, isEmpty);
    });

    test('publishes an immutable snapshot when input changes later', () {
      final store = ZenoraMusicRoomQueueStore();
      final input = [
        makeTrack(id: '1', roomId: '10'),
        makeTrack(id: '2', roomId: '10'),
      ];

      store.replace('10', input);
      input.clear();

      expect(store.tracksFor('10').map((item) => item.messageId), ['1', '2']);
      expect(() => store.tracksFor('10').clear(), throwsUnsupportedError);
    });
  });

  group('Zenora message-to-queue registration', () {
    test('registers visible message tracks before playback and sorts by message id', () {
      final service = ZenoraMusicPlaybackService.instance;
      const roomId = '9021701';
      service.registerMessageTrack(makeTrack(id: '12', roomId: roomId));
      service.registerMessageTrack(makeTrack(id: '10', roomId: roomId));
      service.registerMessageTrack(makeTrack(id: '11', roomId: roomId));

      expect(
        service.queueForRoom(roomId).map((item) => item.messageId),
        ['10', '11', '12'],
      );
      expect(
        service.queueListenableForRoom(roomId).value.length,
        3,
      );
    });

    test('updates an already registered message instead of duplicating it', () {
      final service = ZenoraMusicPlaybackService.instance;
      const roomId = '9021702';
      service.registerMessageTrack(makeTrack(id: '21', roomId: roomId));
      service.registerMessageTrack(
        ZenoraMusicTrack(
          id: 'music-21',
          roomId: roomId,
          messageId: '21',
          title: 'Updated title',
          artist: 'Updated artist',
          fileName: 'track-21.mp3',
          downloadUrl: 'https://example.invalid/updated.mp3',
        ),
      );

      final queue = service.queueForRoom(roomId);
      expect(queue.length, 1);
      expect(queue.single.title, 'Updated title');
    });
  });

  group('Zenora mini-player visibility', () {
    test('stays hidden without an active track', () {
      expect(zenoraMusicMiniPlayerShouldShow('10', null), isFalse);
    });

    test('stays hidden when the active track belongs to another room', () {
      expect(
        zenoraMusicMiniPlayerShouldShow(
          '10',
          makeTrack(id: '2', roomId: '20'),
        ),
        isFalse,
      );
    });

    test('shows for the active track in the same room', () {
      expect(
        zenoraMusicMiniPlayerShouldShow(
          '10',
          makeTrack(id: '1', roomId: '10'),
        ),
        isTrue,
      );
    });
  });
}
