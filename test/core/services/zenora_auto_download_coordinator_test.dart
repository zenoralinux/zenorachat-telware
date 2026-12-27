import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/services/zenora_auto_download_coordinator.dart';

void main() {
  group('ZenoraAutoDownloadSettings', () {
    test('mobile low preset enforces the video and document size limits', () {
      final settings = ZenoraAutoDownloadSettings.defaults();
      expect(settings.allows('video', 10 * 1024 * 1024, 'mobile'), isTrue);
      expect(settings.allows('video', 10 * 1024 * 1024 + 1, 'mobile'), isFalse);
      expect(settings.allows('file', 1024 * 1024, 'mobile'), isTrue);
      expect(settings.allows('file', 1024 * 1024 + 1, 'mobile'), isFalse);
    });

    test('Wi-Fi low preset allows its larger limits', () {
      final settings = ZenoraAutoDownloadSettings.defaults();
      expect(settings.presets['wifi'], 0);
      expect(settings.allows('video', 15 * 1024 * 1024, 'wifi'), isTrue);
      expect(settings.allows('file', 3 * 1024 * 1024, 'wifi'), isTrue);
      expect(settings.allows('video', 15 * 1024 * 1024 + 1, 'wifi'), isFalse);
    });

    test('roaming defaults to photos and small voice only', () {
      final settings = ZenoraAutoDownloadSettings.defaults();
      expect(settings.allows('photo', 80 * 1024 * 1024, 'roaming'), isTrue);
      expect(settings.allows('voice', 4 * 1024 * 1024, 'roaming'), isTrue);
      expect(settings.allows('video', 1 * 1024 * 1024, 'roaming'), isFalse);
      expect(settings.allows('file', 512 * 1024, 'roaming'), isFalse);
    });

    test('media toggles are isolated by network profile', () {
      final defaults = ZenoraAutoDownloadSettings.defaults();
      final media = <String, Map<String, bool>>{
        for (final entry in defaults.mediaEnabled.entries)
          entry.key: Map<String, bool>.from(entry.value),
      };
      media['wifi']!['gif'] = false;
      final settings = defaults.copyWith(mediaEnabled: media);
      expect(settings.allows('gif', 1 * 1024 * 1024, 'wifi'), isFalse);
      expect(settings.allows('gif', 1 * 1024 * 1024, 'mobile'), isTrue);
    });

    test('a disabled network blocks all automatic downloads', () {
      final defaults = ZenoraAutoDownloadSettings.defaults();
      final settings = defaults.copyWith(
        networkEnabled: <String, bool>{
          ...defaults.networkEnabled,
          'wifi': false,
        },
      );
      expect(settings.allows('photo', 0, 'wifi'), isFalse);
    });

    test('disabled media kinds are skipped', () {
      final defaults = ZenoraAutoDownloadSettings.defaults();
      final media = <String, Map<String, bool>>{
        for (final entry in defaults.mediaEnabled.entries)
          entry.key: Map<String, bool>.from(entry.value),
      };
      media['mobile']!['gif'] = false;
      final settings = defaults.copyWith(mediaEnabled: media);
      expect(settings.allows('gif', 1 * 1024 * 1024, 'mobile'), isFalse);
    });

    test('unknown-size videos and files remain manual', () {
      final settings = ZenoraAutoDownloadSettings.defaults();
      expect(settings.allows('file', 0, 'wifi'), isFalse);
      expect(settings.allows('video', 0, 'mobile'), isFalse);
      expect(settings.allows('voice', 0, 'mobile'), isTrue);
    });

    test('policy survives a Map round-trip', () {
      final defaults = ZenoraAutoDownloadSettings.defaults();
      final media = <String, Map<String, bool>>{
        for (final entry in defaults.mediaEnabled.entries)
          entry.key: Map<String, bool>.from(entry.value),
      };
      media['roaming']!['gif'] = true;
      final settings = defaults.copyWith(
        networkEnabled: <String, bool>{...defaults.networkEnabled, 'roaming': false},
        mediaEnabled: media,
        presets: <String, int>{...defaults.presets, 'mobile': 2},
      );
      final restored = ZenoraAutoDownloadSettings.fromMap(settings.toMap());
      expect(restored.networkEnabled['roaming'], isFalse);
      expect(restored.mediaEnabled['roaming']?['gif'], isTrue);
      expect(restored.presets['mobile'], 2);
    });
  });
}
