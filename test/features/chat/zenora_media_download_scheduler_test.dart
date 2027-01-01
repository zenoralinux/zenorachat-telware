import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/services/zenora_animated_media_playback_manager.dart';

void main() {
  group('ZenoraMediaDownloadScheduler', () {
    test('keeps concurrent sticker downloads within its configured bound',
        () async {
      final scheduler = ZenoraMediaDownloadScheduler.instance;
      final completers = <Completer<String?>>[];
      var active = 0;
      var peak = 0;
      final results = <Future<String?>>[];

      for (var index = 0; index < 4; index++) {
        final completer = Completer<String?>();
        completers.add(completer);
        results.add(scheduler.scheduleStickerDownload(
          cacheKey: 'scheduler-bound-test-' + index.toString(),
          shouldStart: () => true,
          download: () async {
            active++;
            if (active > peak) peak = active;
            final result = await completer.future;
            active--;
            return result;
          },
        ));
      }

      await Future<void>.delayed(Duration.zero);
      expect(peak, 2);
      completers[0].complete('first');
      completers[1].complete('second');
      await Future.wait(results.take(2));
      await Future<void>.delayed(Duration.zero);
      expect(peak, 2);
      completers[2].complete('third');
      completers[3].complete('fourth');
      expect(await Future.wait(results), <String?>[
        'first',
        'second',
        'third',
        'fourth',
      ]);
      expect(active, 0);
    });

    test('skips a queued download after every owner becomes invisible',
        () async {
      final scheduler = ZenoraMediaDownloadScheduler.instance;
      final blockerOne = Completer<String?>();
      final blockerTwo = Completer<String?>();
      var visible = false;
      var queuedDownloadStarted = false;

      final first = scheduler.scheduleStickerDownload(
        cacheKey: 'scheduler-visibility-blocker-one',
        shouldStart: () => true,
        download: () => blockerOne.future,
      );
      final second = scheduler.scheduleStickerDownload(
        cacheKey: 'scheduler-visibility-blocker-two',
        shouldStart: () => true,
        download: () => blockerTwo.future,
      );
      final queued = scheduler.scheduleStickerDownload(
        cacheKey: 'scheduler-visibility-skipped',
        shouldStart: () => visible,
        download: () async {
          queuedDownloadStarted = true;
          return 'unexpected';
        },
      );

      await Future<void>.delayed(Duration.zero);
      expect(scheduler.activeCount, 2);
      expect(scheduler.pendingCount, 1);
      visible = false;
      blockerOne.complete('one');
      expect(await first, 'one');
      expect(await queued, isNull);
      expect(queuedDownloadStarted, isFalse);
      blockerTwo.complete('two');
      expect(await second, 'two');
    });
  });
}
