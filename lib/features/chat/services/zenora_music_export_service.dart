import 'dart:io';

import 'package:flutter/services.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_playback_service.dart';

/// Exports a protected music attachment into Android's public Music collection.
/// The media bytes are obtained through the shared authenticated cache, so
/// saving a track never starts a second download when it is already cached.
class ZenoraMusicExportService {
  ZenoraMusicExportService._();

  static final ZenoraMusicExportService instance = ZenoraMusicExportService._();

  static const MethodChannel _channel = MethodChannel('zenora/media_store');

  Future<String> saveTrack(ZenoraMusicTrack track) async {
    final path = await ZenoraMusicPlaybackService.instance.downloadTrack(track);
    final file = File(path);
    if (!await file.exists() || await file.length() <= 0) {
      throw StateError('The music file is not available locally.');
    }

    final uri = await _channel.invokeMethod<String>('saveAudio', <String, dynamic>{
      'path': path,
      'fileName': track.fileName,
      'mime': track.mime,
      'title': track.title,
      'artist': track.artist,
      'album': track.album,
    });
    if (uri == null || uri.trim().isEmpty) {
      throw StateError('Android did not return a saved music item.');
    }
    return uri;
  }
}
