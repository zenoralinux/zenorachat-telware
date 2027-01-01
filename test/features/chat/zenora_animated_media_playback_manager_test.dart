import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/services/zenora_animated_media_playback_manager.dart';

void main() {
  group('ZenoraAnimatedMediaPlaybackManager', () {
    test('bounds active video decoders and grants the next waiter', () async {
      final manager = ZenoraAnimatedMediaPlaybackManager(
        maxVideoDecoders: 1,
        maxImageAnimations: 1,
      );
      final first = Object();
      final second = Object();

      expect(await manager.acquireVideoDecoder(first, priority: 10), isTrue);
      final secondLease = manager.acquireVideoDecoder(second, priority: 10);
      expect(manager.activeVideoDecoderCount, 1);
      expect(manager.waitingVideoDecoderCount, 1);

      manager.releaseVideoDecoder(first);
      expect(await secondLease, isTrue);
      expect(manager.activeVideoDecoderCount, 1);
      manager.releaseVideoDecoder(second);
      expect(manager.activeVideoDecoderCount, 0);
    });

    test('higher priority requests preempt lower priority previews', () async {
      final manager = ZenoraAnimatedMediaPlaybackManager(
        maxVideoDecoders: 1,
        maxImageAnimations: 1,
      );
      final picker = Object();
      final chat = Object();
      var preempted = false;

      expect(
        await manager.acquireVideoDecoder(
          picker,
          priority: 20,
          onPreempt: () {
            preempted = true;
            manager.releaseVideoDecoder(picker);
          },
        ),
        isTrue,
      );

      final chatLease = manager.acquireVideoDecoder(chat, priority: 100);
      await Future<void>.delayed(Duration.zero);
      expect(preempted, isTrue);
      expect(await chatLease, isTrue);
      expect(manager.ownsVideoDecoder(chat), isTrue);
      manager.releaseVideoDecoder(chat);
    });

    test('cancelling a queued request does not consume a decoder', () async {
      final manager = ZenoraAnimatedMediaPlaybackManager(
        maxVideoDecoders: 1,
        maxImageAnimations: 1,
      );
      final first = Object();
      final cancelled = Object();

      await manager.acquireVideoDecoder(first, priority: 10);
      final pending = manager.acquireVideoDecoder(cancelled, priority: 5);
      manager.cancelVideoDecoder(cancelled);

      expect(await pending, isFalse);
      expect(manager.activeVideoDecoderCount, 1);
      expect(manager.waitingVideoDecoderCount, 0);
      manager.releaseVideoDecoder(first);
    });

    test('image animation capacity is independent from video capacity',
        () async {
      final manager = ZenoraAnimatedMediaPlaybackManager(
        maxVideoDecoders: 1,
        maxImageAnimations: 2,
      );
      final video = Object();
      final imageOne = Object();
      final imageTwo = Object();

      await manager.acquireVideoDecoder(video);
      await manager.acquireImageAnimation(imageOne);
      await manager.acquireImageAnimation(imageTwo);

      expect(manager.activeVideoDecoderCount, 1);
      expect(manager.activeImageAnimationCount, 2);
      manager.releaseVideoDecoder(video);
      manager.releaseImageAnimation(imageOne);
      manager.releaseImageAnimation(imageTwo);
    });
  });
}
