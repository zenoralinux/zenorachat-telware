import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_media_playback_queue_service.dart';

void main() {
  test('advances Voice and Video Notes in chronological order across types', () async {
    final service = ZenoraMediaPlaybackQueueService.instance;
    const roomId = 'queue-test-room';
    final played = <String>[];

    service.registerHandler(
      ZenoraMediaQueueKind.voice,
      (item) async => played.add(item.messageKey),
    );
    service.registerHandler(
      ZenoraMediaQueueKind.videoNote,
      (item) async => played.add(item.messageKey),
    );

    service.updateRoomQueue(
      roomId,
      const <ZenoraMediaQueueItem>[
        ZenoraMediaQueueItem(
          kind: ZenoraMediaQueueKind.voice,
          messageKey: '$roomId:1',
          roomId: roomId,
          messageId: '1',
        ),
        ZenoraMediaQueueItem(
          kind: ZenoraMediaQueueKind.videoNote,
          messageKey: '$roomId:2',
          roomId: roomId,
          messageId: '2',
        ),
        ZenoraMediaQueueItem(
          kind: ZenoraMediaQueueKind.voice,
          messageKey: '$roomId:3',
          roomId: roomId,
          messageId: '3',
        ),
      ],
    );
    service.setActiveByMessageKey(
      '$roomId:1',
      ZenoraMediaQueueKind.voice,
    );

    expect(await service.playNextAfterCompletion(), isTrue);
    expect(played, <String>['$roomId:2']);
    expect(await service.playNextAfterCompletion(), isTrue);
    expect(played, <String>['$roomId:2', '$roomId:3']);
    expect(await service.playNextAfterCompletion(), isFalse);

    service.clearActive();
  });

  test('keeps queue navigation scoped to the current chat', () async {
    final service = ZenoraMediaPlaybackQueueService.instance;
    const roomA = 'queue-test-room-a';
    const roomB = 'queue-test-room-b';
    final played = <String>[];

    service.registerHandler(
      ZenoraMediaQueueKind.voice,
      (item) async => played.add(item.messageKey),
    );
    service.updateRoomQueue(
      roomA,
      const <ZenoraMediaQueueItem>[
        ZenoraMediaQueueItem(
          kind: ZenoraMediaQueueKind.voice,
          messageKey: '$roomA:1',
          roomId: roomA,
          messageId: '1',
        ),
      ],
    );
    service.updateRoomQueue(
      roomB,
      const <ZenoraMediaQueueItem>[
        ZenoraMediaQueueItem(
          kind: ZenoraMediaQueueKind.voice,
          messageKey: '$roomB:1',
          roomId: roomB,
          messageId: '1',
        ),
        ZenoraMediaQueueItem(
          kind: ZenoraMediaQueueKind.voice,
          messageKey: '$roomB:2',
          roomId: roomB,
          messageId: '2',
        ),
      ],
    );
    service.setActiveByMessageKey(
      '$roomA:1',
      ZenoraMediaQueueKind.voice,
    );

    expect(await service.playNextAfterCompletion(), isFalse);
    expect(played, isEmpty);
    service.clearActive();
  });
}
