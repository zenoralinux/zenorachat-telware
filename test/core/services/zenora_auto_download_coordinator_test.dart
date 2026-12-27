import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/services/zenora_auto_download_coordinator.dart';

void main() {
  group('ZenoraAutoDownloadSettings unified policy', () {
    test('one size preset is applied identically to every network type', () {
      final settings = ZenoraAutoDownloadSettings.defaults();
      for (final network in <String>['mobile', 'wifi', 'roaming', 'online']) {
        expect(settings.allows('video', 10 * 1024 * 1024, network), isTrue);
        expect(
          settings.allows('video', 10 * 1024 * 1024 + 1, network),
          isFalse,
        );
        expect(settings.allows('file', 1024 * 1024, network), isTrue);
        expect(settings.allows('file', 1024 * 1024 + 1, network), isFalse);
      }
    });

    test('photos do not depend on file-size metadata', () {
      final settings = ZenoraAutoDownloadSettings.defaults();
      for (final network in <String>['mobile', 'wifi', 'roaming']) {
        expect(settings.allows('photo', 0, network), isTrue);
        expect(settings.allows('photo', 900 * 1024 * 1024, network), isTrue);
      }
    });

    test('the single master switch blocks all media types', () {
      final settings = ZenoraAutoDownloadSettings.defaults()
          .copyWith(enabled: false);
      for (final type in <String>[
        'photo',
        'video',
        'videoNote',
        'gif',
        'voice',
        'music',
        'file',
      ]) {
        expect(settings.allows(type, 512 * 1024, 'wifi'), isFalse);
      }
    });

    test('one media toggle applies to mobile, Wi-Fi and roaming', () {
      final defaults = ZenoraAutoDownloadSettings.defaults();
      final settings = defaults.copyWith(
        mediaEnabled: <String, bool>{
          ...defaults.mediaEnabled,
          'gif': false,
        },
      );
      for (final network in <String>['mobile', 'wifi', 'roaming']) {
        expect(settings.allows('gif', 1 * 1024 * 1024, network), isFalse);
        expect(settings.allows('photo', 0, network), isTrue);
      }
    });

    test('offline is the only network state that pauses the policy', () {
      final settings = ZenoraAutoDownloadSettings.defaults();
      expect(settings.allows('photo', 0, 'offline'), isFalse);
      expect(settings.allows('photo', 0, 'mobile'), isTrue);
      expect(settings.allows('photo', 0, 'wifi'), isTrue);
      expect(settings.allows('photo', 0, 'roaming'), isTrue);
    });

    test('Low, Medium and High change the shared caps', () {
      final low = ZenoraAutoDownloadSettings.defaults();
      final medium = low.copyWith(preset: 1);
      final high = low.copyWith(preset: 2);
      const fileSize = 5 * 1024 * 1024;
      expect(low.allows('file', fileSize, 'wifi'), isFalse);
      expect(medium.allows('file', fileSize, 'mobile'), isTrue);
      expect(high.allows('file', fileSize, 'roaming'), isTrue);
    });

    test('unknown-size voice remains eligible; unknown files and videos do not', () {
      final settings = ZenoraAutoDownloadSettings.defaults();
      expect(settings.allows('file', 0, 'wifi'), isFalse);
      expect(settings.allows('video', 0, 'mobile'), isFalse);
      expect(settings.allows('voice', 0, 'roaming'), isTrue);
    });

    test('legacy settings merge enabled profiles and keep the lowest preset', () {
      final migrated = ZenoraAutoDownloadSettings.fromLegacyMap(
        <String, dynamic>{
          'networkEnabled': <String, bool>{
            'mobile': false,
            'wifi': true,
            'roaming': true,
          },
          'mediaEnabled': <String, dynamic>{
            'mobile': <String, bool>{
              'photo': true,
              'video': true,
              'videoNote': true,
              'gif': true,
              'voice': true,
              'music': true,
              'file': true,
            },
            'wifi': <String, bool>{
              'photo': true,
              'video': false,
              'videoNote': false,
              'gif': false,
              'voice': true,
              'music': false,
              'file': true,
            },
            'roaming': <String, bool>{
              'photo': true,
              'video': true,
              'videoNote': false,
              'gif': true,
              'voice': true,
              'music': false,
              'file': false,
            },
          },
          'presets': <String, int>{
            'mobile': 2,
            'wifi': 1,
            'roaming': 0,
          },
        },
      );

      expect(migrated.enabled, isTrue);
      expect(migrated.mediaEnabled['video'], isTrue);
      expect(migrated.mediaEnabled['gif'], isTrue);
      expect(migrated.mediaEnabled['file'], isTrue);
      expect(migrated.mediaEnabled['music'], isFalse);
      expect(migrated.preset, 0);
    });

    test('all-disabled legacy profiles migrate to a disabled master switch', () {
      final migrated = ZenoraAutoDownloadSettings.fromLegacyMap(
        <String, dynamic>{
          'networkEnabled': <String, bool>{
            'mobile': false,
            'wifi': false,
            'roaming': false,
          },
          'mediaEnabled': <String, dynamic>{},
          'presets': <String, int>{},
        },
      );
      expect(migrated.enabled, isFalse);
    });

    test('policy survives a Map round-trip', () {
      final defaults = ZenoraAutoDownloadSettings.defaults();
      final settings = defaults.copyWith(
        enabled: false,
        mediaEnabled: <String, bool>{
          ...defaults.mediaEnabled,
          'music': true,
        },
        preset: 2,
      );
      final restored = ZenoraAutoDownloadSettings.fromMap(settings.toMap());
      expect(restored.enabled, isFalse);
      expect(restored.mediaEnabled['music'], isTrue);
      expect(restored.preset, 2);
    });
  });
}
