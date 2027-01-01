import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/services/zenora_animated_media_playback_manager.dart';

void main() {
  group('ZenoraAnimatedMediaPlaybackManager', () {
    test('grants video leases to every visible renderer without a fixed cap',
        () async {
      final manager = ZenoraAnimatedMediaPlaybackManager();
      final owners = List<Object>.generate(15, (_) => Object());

      for (final owner in owners) {
        expect(await manager.acquireVideoDecoder(owner, priority: 20), isTrue);
      }

      expect(manager.activeVideoDecoderCount, 15);
      expect(manager.waitingVideoDecoderCount, 0);
      for (final owner in owners) {
        expect(manager.ownsVideoDecoder(owner), isTrue);
        manager.releaseVideoDecoder(owner);
      }
      expect(manager.activeVideoDecoderCount, 0);
    });

    test('grants image animation leases to every visible sticker', () async {
      final manager = ZenoraAnimatedMediaPlaybackManager();
      final owners = List<Object>.generate(15, (_) => Object());

      for (final owner in owners) {
        expect(await manager.acquireImageAnimation(owner, priority: 100), isTrue);
      }

      expect(manager.activeImageAnimationCount, 15);
      expect(manager.waitingImageAnimationCount, 0);
      for (final owner in owners) {
        manager.releaseImageAnimation(owner);
      }
      expect(manager.activeImageAnimationCount, 0);
    });

    test('duplicate acquisitions stay idempotent for one renderer', () async {
      final manager = ZenoraAnimatedMediaPlaybackManager();
      final owner = Object();

      expect(await manager.acquireImageAnimation(owner), isTrue);
      expect(await manager.acquireImageAnimation(owner), isTrue);
      expect(manager.activeImageAnimationCount, 1);

      manager.cancelImageAnimation(owner);
      expect(manager.ownsImageAnimation(owner), isTrue);
      manager.releaseImageAnimation(owner);
      expect(manager.activeImageAnimationCount, 0);
    });

    test('video and image renderer leases are tracked independently',
        () async {
      final manager = ZenoraAnimatedMediaPlaybackManager();
      final video = Object();
      final image = Object();

      expect(await manager.acquireVideoDecoder(video), isTrue);
      expect(await manager.acquireImageAnimation(image), isTrue);
      expect(manager.activeVideoDecoderCount, 1);
      expect(manager.activeImageAnimationCount, 1);

      manager.releaseVideoDecoder(video);
      manager.releaseImageAnimation(image);
      expect(manager.activeVideoDecoderCount, 0);
      expect(manager.activeImageAnimationCount, 0);
    });
  });
}
