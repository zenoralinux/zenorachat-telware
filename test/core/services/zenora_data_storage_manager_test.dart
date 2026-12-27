import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:telware_cross_platform/core/services/zenora_data_storage_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late Box<String> session;
  var transport = 'mobile';
  var roaming = false;
  var connected = true;
  var validated = true;
  var vpnActive = false;
  var underlyingTransport = '';
  dynamic metered = true;

  const channel = MethodChannel('zenora/data_storage');

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('zenora-data-storage-');
    Hive.init(directory.path);
    session = await Hive.openBox<String>('zenora-session');
    await Hive.openBox<Map>('zenora-data-storage-settings');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'getNetworkState') return null;
      return <String, dynamic>{
        'transport': transport,
        'roaming': roaming,
        'connected': connected,
        'validated': validated,
        'vpnActive': vpnActive,
        'underlyingTransport': underlyingTransport,
        'metered': metered,
      };
    });
  });

  setUp(() async {
    transport = 'mobile';
    roaming = false;
    connected = true;
    validated = true;
    vpnActive = false;
    underlyingTransport = '';
    metered = true;
    await session.clear();
    await session.put('zenora_upload_account_id', 'user-a');
    ZenoraDataStorageManager.instance.invalidateNetworkStateCache();
    await ZenoraDataStorageManager.instance.loadSettings(force: true);
    // Each test must start from a clean automatic-download policy.
    await ZenoraDataStorageManager.instance.resetAutoDownloadSettings();
  });

  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await Hive.close();
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  });

  group('account-scoped Data and Storage settings', () {
    test('mobile policy checks media type, chat type and maximum size', () async {
      final manager = ZenoraDataStorageManager.instance;

      expect(
        await manager.shouldAutoDownload(
          mediaType: 'photo',
          chatType: 'private',
          sizeBytes: 2 * 1024 * 1024,
        ),
        isTrue,
      );
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'files',
          chatType: 'private',
          sizeBytes: 100,
        ),
        isFalse,
      );

      await manager.setProfileValue('mobile', 'limits.photos', 1024 * 1024);
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'photos',
          chatType: 'private',
          sizeBytes: 2 * 1024 * 1024,
        ),
        isFalse,
      );
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'photos',
          chatType: 'private',
          sizeBytes: 0,
        ),
        isTrue,
        reason: 'Missing size metadata is verified during transfer, not denied up front.',
      );
    });

    test('music, voice and Video Note aliases map to their policy categories', () async {
      final manager = ZenoraDataStorageManager.instance;
      await manager.setProfileValue('mobile', 'audio', true);
      await manager.setProfileValue('mobile', 'videoNotes', true);

      expect(
        await manager.shouldAutoDownload(
          mediaType: 'music',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isTrue,
      );
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'voiceMessage',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isTrue,
      );
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'video_note',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isTrue,
      );
    });

    test('Video Notes use their independent media flag and size limit', () async {
      final manager = ZenoraDataStorageManager.instance;
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'videoNotes',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isFalse,
      );
      await manager.setProfileValue('mobile', 'videoNotes', true);
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'videoNotes',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isTrue,
      );
      await manager.setProfileValue(
        'mobile',
        'limits.videoNotes',
        512,
      );
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'videoNotes',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isFalse,
      );
    });

    test('disabled networks and excluded chat categories are respected', () async {
      final manager = ZenoraDataStorageManager.instance;
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'video',
          chatType: 'channel',
          sizeBytes: 1024,
        ),
        isFalse,
      );

      transport = 'roaming';
      roaming = true;
      manager.invalidateNetworkStateCache();
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'photo',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isFalse,
      );

      await manager.setProfileValue('roaming', 'enabled', true);
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'photo',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isTrue,
      );
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'video',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isFalse,
      );

      transport = 'other';
      roaming = false;
      manager.invalidateNetworkStateCache();
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'photo',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isFalse,
      );
    });

    test('Wi-Fi settings are independent and changes survive reload', () async {
      final manager = ZenoraDataStorageManager.instance;
      await manager.setProfileValue('wifi', 'files', false);
      transport = 'wifi';
      manager.invalidateNetworkStateCache();

      expect(
        await manager.shouldAutoDownload(
          mediaType: 'files',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isFalse,
      );

      await manager.setProfileValue('wifi', 'files', true);
      await manager.loadSettings(force: true);
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'files',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isTrue,
      );
    });

    test('settings are isolated when the signed-in account changes', () async {
      final manager = ZenoraDataStorageManager.instance;
      await manager.setProfileValue('mobile', 'photos', false);
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'photos',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isFalse,
      );

      await session.put('zenora_upload_account_id', 'user-b');
      await manager.loadSettings(force: true);
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'photos',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isTrue,
      );
    });

    test('reset restores independent network defaults', () async {
      final manager = ZenoraDataStorageManager.instance;
      await manager.setProfileValue('mobile', 'enabled', false);
      await manager.setProfileValue('wifi', 'files', false);
      await manager.resetAutoDownloadSettings();
      await manager.loadSettings(force: true);

      expect(manager.valueAt('autoDownload.mobile.enabled'), isTrue);
      expect(manager.valueAt('autoDownload.wifi.files'), isTrue);
      expect(manager.valueAt('autoDownload.roaming.enabled'), isFalse);
    });
    test('records media transfers by direction, category and active network', () async {
      final manager = ZenoraDataStorageManager.instance;
      transport = 'wifi';
      roaming = false;
      manager.invalidateNetworkStateCache();

      await manager.recordTransfer(direction: 'sent', bytes: 1200, category: 'video');
      await manager.recordTransfer(direction: 'received', bytes: 3400, category: 'voice');
      final stats = await manager.usageStatistics();
      expect(stats['sent'], 1200);
      expect(stats['received'], 3400);
      final networks = (stats['networks'] as Map).cast<String, dynamic>();
      final wifi = (networks['wifi'] as Map).cast<String, dynamic>();
      expect(wifi['sent'], 1200);
      expect(wifi['received'], 3400);
      final categories = (wifi['categories'] as Map).cast<String, dynamic>();
      final videos = (categories['videos'] as Map).cast<String, dynamic>();
      final voice = (categories['voiceMessages'] as Map).cast<String, dynamic>();
      expect(videos['sent'], 1200);
      expect(voice['received'], 3400);
    });

    test('reset clears totals and per-network category breakdowns', () async {
      final manager = ZenoraDataStorageManager.instance;
      await manager.recordTransfer(direction: 'sent', bytes: 555, category: 'documents');
      await manager.resetUsageStatistics();
      final stats = await manager.usageStatistics();
      expect(stats['sent'], 0);
      expect(stats['received'], 0);
      expect((stats['networks'] as Map), isEmpty);
    });

    test('concurrent transfer accounting does not lose increments', () async {
      final manager = ZenoraDataStorageManager.instance;
      await Future.wait(
        List<Future<void>>.generate(
          30,
          (_) => manager.recordTransfer(
            direction: 'sent',
            bytes: 100,
            category: 'messages',
          ),
        ),
      );
      final stats = await manager.usageStatistics();
      expect(stats['sent'], 3000);
      final networks = (stats['networks'] as Map).cast<String, dynamic>();
      final mobile = (networks['mobile'] as Map).cast<String, dynamic>();
      expect(mobile['sent'], 3000);
      final categories = (mobile['categories'] as Map).cast<String, dynamic>();
      final messages = (categories['messages'] as Map).cast<String, dynamic>();
      expect(messages['sent'], 3000);
    });

    test('unknown chat and unknown media types fail closed', () async {
      final manager = ZenoraDataStorageManager.instance;
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'photo',
          chatType: 'unknown',
          sizeBytes: 1024,
        ),
        isFalse,
      );
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'unclassified',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isFalse,
      );
    });

    test('stickers use the photo policy and GIFs use their own profile', () async {
      final manager = ZenoraDataStorageManager.instance;
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'sticker',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isTrue,
      );
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'gif',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isTrue,
      );
      await manager.setProfileValue('mobile', 'gifs', false);
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'gif',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isFalse,
      );
    });

    test('unvalidated Wi-Fi and ambiguous VPN routes block automatic downloads', () async {
      final manager = ZenoraDataStorageManager.instance;
      transport = 'wifi';
      connected = true;
      validated = false;
      manager.invalidateNetworkStateCache();
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'photo',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isFalse,
      );

      validated = true;
      vpnActive = true;
      transport = 'unknown';
      underlyingTransport = 'unknown';
      metered = null;
      manager.invalidateNetworkStateCache();
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'photo',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isFalse,
      );
    });

    test('validated VPN with hidden underlay uses the metered network profile', () async {
      final manager = ZenoraDataStorageManager.instance;
      vpnActive = true;
      transport = 'unknown';
      underlyingTransport = 'unknown';
      connected = true;
      validated = true;
      metered = true;
      manager.invalidateNetworkStateCache();

      expect(
        await manager.shouldAutoDownload(
          mediaType: 'photos',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isTrue,
        reason: 'A validated metered VPN must use the conservative mobile profile.',
      );
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'files',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isFalse,
        reason: 'The mobile profile still protects files when the VPN underlay is hidden.',
      );

      roaming = true;
      manager.invalidateNetworkStateCache();
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'photos',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isFalse,
        reason: 'A potentially roaming VPN underlay must use the roaming policy.',
      );

      roaming = false;
      metered = false;
      manager.invalidateNetworkStateCache();
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'files',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isTrue,
        reason: 'An unmetered validated VPN can use the Wi-Fi profile.',
      );
    });

    test('preset changes are atomic and custom is inferred from actual values', () async {
      final manager = ZenoraDataStorageManager.instance;
      await manager.applyAutoDownloadPreset('mobile', 'medium');
      var settings = await manager.loadSettings(force: true);
      var profile = (settings['autoDownload'] as Map)['mobile']
          .cast<String, dynamic>();
      expect(manager.detectAutoDownloadPreset(profile), 'medium');

      final changed = Map<String, dynamic>.from(profile);
      final limits = (profile['limits'] as Map).cast<String, dynamic>();
      changed['limits'] = Map<String, dynamic>.from(limits)
        ..['photos'] = 7 * 1024 * 1024;
      await manager.saveAutoDownloadProfile('mobile', changed);

      settings = await manager.loadSettings(force: true);
      profile = (settings['autoDownload'] as Map)['mobile']
          .cast<String, dynamic>();
      expect(manager.detectAutoDownloadPreset(profile), 'custom');
      expect(profile['limits']['photos'], 7 * 1024 * 1024);
    });

    test('Stories preloading obeys the network toggle and maximum size', () async {
      final manager = ZenoraDataStorageManager.instance;
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'story',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isFalse,
        reason: 'Mobile stories are disabled by the default profile.',
      );

      await manager.setProfileValue('mobile', 'stories', true);
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'stories',
          chatType: 'private',
          sizeBytes: 256,
        ),
        isTrue,
      );

      await manager.setProfileValue(
        'mobile',
        'limits.stories',
        512,
      );
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'stories',
          chatType: 'private',
          sizeBytes: 1024,
        ),
        isFalse,
      );
      expect(
        await manager.shouldAutoDownload(
          mediaType: 'stories',
          chatType: 'private',
          sizeBytes: 512,
        ),
        isTrue,
      );
    });

  });
}
