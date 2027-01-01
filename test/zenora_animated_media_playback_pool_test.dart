import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/services/zenora_animated_media_playback_pool.dart';

void main() {
  group('ZenoraAnimatedMediaPlaybackPool', () {
    test('bounds active animated players and grants the next waiter on release', () async {
      final first = Object();
      final second = Object();
      final third = Object();

      expect(await ZenoraAnimatedMediaPlaybackPool.acquire(first), isTrue);
      expect(await ZenoraAnimatedMediaPlaybackPool.acquire(second), isTrue);
      expect(ZenoraAnimatedMediaPlaybackPool.activeCount, 2);

      var thirdGranted = false;
      final thirdReservation = ZenoraAnimatedMediaPlaybackPool.acquire(third)
        ..then((value) => thirdGranted = value);
      await Future<void>.delayed(Duration.zero);
      expect(thirdGranted, isFalse);
      expect(ZenoraAnimatedMediaPlaybackPool.waitingCount, 1);

      ZenoraAnimatedMediaPlaybackPool.release(first);
      expect(await thirdReservation, isTrue);
      expect(thirdGranted, isTrue);
      expect(ZenoraAnimatedMediaPlaybackPool.activeCount, 2);

      ZenoraAnimatedMediaPlaybackPool.release(second);
      ZenoraAnimatedMediaPlaybackPool.release(third);
      expect(ZenoraAnimatedMediaPlaybackPool.activeCount, 0);
    });

    test('cancels a queued reservation without consuming a decoder slot', () async {
      final first = Object();
      final second = Object();
      final waiting = Object();

      expect(await ZenoraAnimatedMediaPlaybackPool.acquire(first), isTrue);
      expect(await ZenoraAnimatedMediaPlaybackPool.acquire(second), isTrue);
      final reservation = ZenoraAnimatedMediaPlaybackPool.acquire(waiting);
      ZenoraAnimatedMediaPlaybackPool.cancel(waiting);

      expect(await reservation, isFalse);
      expect(ZenoraAnimatedMediaPlaybackPool.activeCount, 2);
      expect(ZenoraAnimatedMediaPlaybackPool.waitingCount, 0);

      ZenoraAnimatedMediaPlaybackPool.release(first);
      ZenoraAnimatedMediaPlaybackPool.release(second);
      expect(ZenoraAnimatedMediaPlaybackPool.activeCount, 0);
    });
  });
}
