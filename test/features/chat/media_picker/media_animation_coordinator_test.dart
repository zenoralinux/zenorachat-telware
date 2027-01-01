import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/media_picker/local_media_preview_tile.dart';

void main() {
  group('MediaAnimationCoordinator', () {
    test('keeps no more than two animations active and promotes a waiter', () async {
      final first = Object();
      final second = Object();
      final third = Object();

      expect(await MediaAnimationCoordinator.acquire(first), isTrue);
      expect(await MediaAnimationCoordinator.acquire(second), isTrue);
      expect(MediaAnimationCoordinator.activeCount, 2);

      final thirdGrant = MediaAnimationCoordinator.acquire(third);
      expect(MediaAnimationCoordinator.waitingCount, 1);

      MediaAnimationCoordinator.release(first);
      expect(await thirdGrant, isTrue);
      expect(MediaAnimationCoordinator.activeCount, 2);

      MediaAnimationCoordinator.release(second);
      MediaAnimationCoordinator.release(third);
      expect(MediaAnimationCoordinator.activeCount, 0);
      expect(MediaAnimationCoordinator.waitingCount, 0);
    });

    test('app backgrounding cancels queued decoders and grants none until resume', () async {
      final first = Object();
      final second = Object();
      final waiting = Object();

      MediaAnimationCoordinator.setAppActive(true);
      expect(await MediaAnimationCoordinator.acquire(first), isTrue);
      expect(await MediaAnimationCoordinator.acquire(second), isTrue);
      final pending = MediaAnimationCoordinator.acquire(waiting);
      expect(MediaAnimationCoordinator.waitingCount, 1);

      MediaAnimationCoordinator.setAppActive(false);
      expect(await pending, isFalse);
      expect(MediaAnimationCoordinator.waitingCount, 0);

      MediaAnimationCoordinator.release(first);
      MediaAnimationCoordinator.release(second);
      expect(MediaAnimationCoordinator.activeCount, 0);
      expect(await MediaAnimationCoordinator.acquire(Object()), isFalse);

      MediaAnimationCoordinator.setAppActive(true);
      expect(await MediaAnimationCoordinator.acquire(waiting), isTrue);
      MediaAnimationCoordinator.release(waiting);
      expect(MediaAnimationCoordinator.activeCount, 0);
    });

    test('cancel removes a waiting tile without consuming a decoder slot', () async {
      final first = Object();
      final second = Object();
      final waiting = Object();

      expect(await MediaAnimationCoordinator.acquire(first), isTrue);
      expect(await MediaAnimationCoordinator.acquire(second), isTrue);

      final pending = MediaAnimationCoordinator.acquire(waiting);
      MediaAnimationCoordinator.cancel(waiting);
      expect(await pending, isFalse);
      expect(MediaAnimationCoordinator.waitingCount, 0);

      MediaAnimationCoordinator.release(first);
      MediaAnimationCoordinator.release(second);
      expect(MediaAnimationCoordinator.activeCount, 0);
    });
  });

  test('does not grant decoder slots while the app is inactive', () async {
    final owner = Object();

    MediaAnimationCoordinator.setAppActive(false);
    expect(MediaAnimationCoordinator.appActive, isFalse);
    expect(await MediaAnimationCoordinator.acquire(owner), isFalse);
    expect(MediaAnimationCoordinator.activeCount, 0);

    MediaAnimationCoordinator.setAppActive(true);
    expect(await MediaAnimationCoordinator.acquire(owner), isTrue);
    MediaAnimationCoordinator.release(owner);
    expect(MediaAnimationCoordinator.activeCount, 0);
  });
}
