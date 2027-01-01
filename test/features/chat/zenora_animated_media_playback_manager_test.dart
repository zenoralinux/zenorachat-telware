import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/services/zenora_animated_media_playback_manager.dart';

void main() {
  group('ZenoraAnimatedMediaPlaybackManager', () {
    test('default budgets bound video decoders and image animations', () async {
      final manager = ZenoraAnimatedMediaPlaybackManager();
      final videos = List<Object>.generate(3, (_) => Object());
      final images = List<Object>.generate(5, (_) => Object());

      expect(await manager.acquireVideoDecoder(videos[0], priority: 20), isTrue);
      expect(await manager.acquireVideoDecoder(videos[1], priority: 20), isTrue);
      final thirdVideo = manager.acquireVideoDecoder(videos[2], priority: 20);
      expect(manager.activeVideoDecoderCount, 2);
      expect(manager.waitingVideoDecoderCount, 1);

      for (var index = 0; index < 4; index++) {
        expect(await manager.acquireImageAnimation(images[index], priority: 20), isTrue);
      }
      final fifthImage = manager.acquireImageAnimation(images[4], priority: 20);
      expect(manager.activeImageAnimationCount, 4);
      expect(manager.waitingImageAnimationCount, 1);

      manager.releaseVideoDecoder(videos[0]);
      manager.releaseImageAnimation(images[0]);
      expect(await thirdVideo, isTrue);
      expect(await fifthImage, isTrue);
      expect(manager.activeVideoDecoderCount, 2);
      expect(manager.activeImageAnimationCount, 4);

      for (final owner in videos) {
        manager.releaseVideoDecoder(owner);
      }
      for (final owner in images) {
        manager.releaseImageAnimation(owner);
      }
      expect(manager.activeVideoDecoderCount, 0);
      expect(manager.activeImageAnimationCount, 0);
    });

    test('higher priority chat lease preempts a picker preview', () async {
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

    test('cancelled queued requests do not occupy decoder capacity', () async {
      final manager = ZenoraAnimatedMediaPlaybackManager(
        maxVideoDecoders: 1,
        maxImageAnimations: 1,
      );
      final first = Object();
      final cancelled = Object();

      await manager.acquireVideoDecoder(first, priority: 20);
      final pending = manager.acquireVideoDecoder(cancelled, priority: 20);
      manager.cancelVideoDecoder(cancelled);

      expect(await pending, isFalse);
      expect(manager.activeVideoDecoderCount, 1);
      expect(manager.waitingVideoDecoderCount, 0);
      manager.releaseVideoDecoder(first);
    });

    test('duplicate acquisitions remain idempotent', () async {
      final manager = ZenoraAnimatedMediaPlaybackManager(
        maxVideoDecoders: 1,
        maxImageAnimations: 1,
      );
      final owner = Object();

      expect(await manager.acquireImageAnimation(owner), isTrue);
      expect(await manager.acquireImageAnimation(owner), isTrue);
      expect(manager.activeImageAnimationCount, 1);

      manager.releaseImageAnimation(owner);
      expect(manager.activeImageAnimationCount, 0);
    });

    test('video and image capacities remain independent', () async {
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
