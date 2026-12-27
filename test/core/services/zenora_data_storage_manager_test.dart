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
      };
    });
  });

  setUp(() async {
    transport = 'mobile';
    roaming = false;
    await session.clear();
    await session.put('zenora_upload_account_id', 'user-a');
    ZenoraDataStorageManager.instance.invalidateNetworkStateCache();
    await ZenoraDataStorageManager.instance.loadSettings(force: true);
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
        isFalse,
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
  });
}
