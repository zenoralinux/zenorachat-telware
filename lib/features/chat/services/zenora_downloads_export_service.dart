import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

/// Exports an authenticated, already-downloaded Zenora file to public Downloads.
class ZenoraDownloadsExportService {
  ZenoraDownloadsExportService._();

  static final ZenoraDownloadsExportService instance =
      ZenoraDownloadsExportService._();

  static const MethodChannel _channel = MethodChannel('zenora/downloads');

  Future<String> saveFile({
    required String filePath,
    required String fileName,
    String? mimeType,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('Saving to the public Downloads folder is supported on Android.');
    }

    final source = File(filePath);
    if (!await source.exists() || await source.length() <= 0) {
      throw StateError('The downloaded file is missing or empty.');
    }

    final sdkInt = await _channel.invokeMethod<int>('getAndroidSdkInt') ?? 0;
    if (sdkInt > 0 && sdkInt < 29) {
      final permission = await Permission.storage.request();
      if (!permission.isGranted) {
        throw StateError('Allow storage access to save files to Downloads.');
      }
    }

    final safeName = fileName
        .replaceAll('\\', '/')
        .split('/')
        .last
        .replaceAll(RegExp(r'[\r\n]'), '_')
        .trim();
    if (safeName.isEmpty || safeName == '.' || safeName == '..') {
      throw StateError('The original filename is invalid.');
    }

    final savedLocation = await _channel.invokeMethod<String>(
      'saveFile',
      <String, dynamic>{
        'path': source.path,
        'fileName': safeName,
        'mime': (mimeType ?? '').trim(),
      },
    );
    if (savedLocation == null || savedLocation.isEmpty) {
      throw StateError('Android did not return the saved Downloads location.');
    }
    return savedLocation;
  }
}
