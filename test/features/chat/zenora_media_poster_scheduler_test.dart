import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/services/zenora_media_poster_scheduler.dart';

void main() {
  group('ZenoraMediaPosterScheduler', () {
    test('serializes native poster extraction', () async {
      final scheduler = ZenoraMediaPosterScheduler(maxConcurrent: 1);
      final gates = List<Completer<String?>>.generate(3, (_) => Completer<String?>());
      var active = 0;
      var peak = 0;
      final futures = <Future<String?>>[];
      for (var index = 0; index < gates.length; index++) {
        futures.add(scheduler.schedulePoster(
          cacheKey: 'poster-' + index.toString(),
          shouldStart: () => true,
          generate: () async {
            active++;
            if (active > peak) peak = active;
            final value = await gates[index].future;
            active--;
            return value;
          },
        ));
      }
      await Future<void>.delayed(Duration.zero);
      expect(peak, 1);
      expect(scheduler.activeCount, 1);
      expect(scheduler.pendingCount, 2);
      gates[0].complete('one');
      expect(await futures[0], 'one');
      await Future<void>.delayed(Duration.zero);
      expect(peak, 1);
      gates[1].complete('two');
      expect(await futures[1], 'two');
      await Future<void>.delayed(Duration.zero);
      gates[2].complete('three');
      expect(await Future.wait(futures), <String?>['one', 'two', 'three']);
      expect(active, 0);
    });

    test('deduplicates the same cached poster request', () async {
      final scheduler = ZenoraMediaPosterScheduler(maxConcurrent: 1);
      final gate = Completer<String?>();
      var generated = 0;
      final first = scheduler.schedulePoster(
        cacheKey: 'same-poster',
        shouldStart: () => true,
        generate: () async {
          generated++;
          return gate.future;
        },
      );
      final second = scheduler.schedulePoster(
        cacheKey: 'same-poster',
        shouldStart: () => true,
        generate: () async {
          generated++;
          return 'wrong';
        },
      );
      await Future<void>.delayed(Duration.zero);
      expect(generated, 1);
      gate.complete('/cache/poster.png');
      expect(await first, '/cache/poster.png');
      expect(await second, '/cache/poster.png');
    });

    test('skips queued work after all owners are offscreen', () async {
      final scheduler = ZenoraMediaPosterScheduler(maxConcurrent: 1);
      final gate = Completer<String?>();
      var visible = false;
      var skippedStarted = false;
      final blocker = scheduler.schedulePoster(
        cacheKey: 'poster-blocker',
        shouldStart: () => true,
        generate: () => gate.future,
      );
      final skipped = scheduler.schedulePoster(
        cacheKey: 'poster-skipped',
        shouldStart: () => visible,
        generate: () async {
          skippedStarted = true;
          return 'should-not-run';
        },
      );
      await Future<void>.delayed(Duration.zero);
      expect(scheduler.activeCount, 1);
      expect(scheduler.pendingCount, 1);
      visible = false;
      gate.complete('finished');
      expect(await blocker, 'finished');
      expect(await skipped, isNull);
      expect(skippedStarted, isFalse);
    });
  });
}
