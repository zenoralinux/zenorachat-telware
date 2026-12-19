import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';

/// Extracts waveform samples from a local audio file on-device.
///
/// The native Android decoder reads PCM frames from the recording/downloaded
/// file. No waveform metadata is requested from the Zenora API.
class ZenoraVoiceWaveformService {
  ZenoraVoiceWaveformService._();

  static const MethodChannel _channel =
      MethodChannel('zenora_voice/waveform');

  /// Creates a stable visual placeholder while remote voice media is not local.
  /// These samples are deliberately used only with muted, non-seekable rendering;
  /// they are not presented as decoded audio data.
  static double displayAmplitude(double amplitude) {
    final normalized = amplitude.abs().clamp(0.0, 1.0).toDouble();
    return normalized < .018 ? .018 : normalized;
  }

  static List<double> placeholder({
    required String seed,
    int sampleCount = 52,
  }) {
    final count = sampleCount.clamp(24, 160).toInt();
    var state = 0x811c9dc5;
    for (final unit in seed.codeUnits) {
      state = ((state ^ unit) * 0x01000193) & 0x7fffffff;
    }
    if (state == 0) state = 0x13579bdf;

    return List<double>.generate(count, (index) {
      state = (state * 1664525 + 1013904223) & 0x7fffffff;
      final noise = state / 0x7fffffff;
      final contour =
          0.28 + 0.72 * ((math.sin(index * 0.37 + seed.length) + 1) / 2);
      return (0.10 + noise * 0.78) * contour;
    }, growable: false);
  }

  static final Map<String, List<double>> _cache =
      <String, List<double>>{};
  static final Map<String, Future<List<double>>> _inFlight =
      <String, Future<List<double>>>{};

  static Future<List<double>> extract({
    required String filePath,
    int sampleCount = 52,
  }) async {
    final path = filePath.trim();
    if (path.isEmpty) {
      throw ArgumentError.value(filePath, 'filePath', 'A local file is required.');
    }
    final count = sampleCount.clamp(24, 160).toInt();
    final file = File(path);
    if (!await file.exists()) {
      throw FileSystemException('Voice file does not exist.', path);
    }
    final stat = await file.stat();
    if (stat.size <= 0) {
      throw FileSystemException('Voice file is empty.', path);
    }

    final key = path + '|' +
        stat.size.toString() + '|' +
        stat.modified.microsecondsSinceEpoch.toString() + '|' +
        count.toString();
    final cached = _cache[key];
    if (cached != null) return cached;

    final sidecar = File(path + '.zenora-waveform-' + count.toString() + '.json');
    if (await sidecar.exists()) {
      try {
        final decoded = jsonDecode(await sidecar.readAsString());
        if (decoded is Map &&
            decoded['fileSize'] == stat.size &&
            decoded['modifiedMicros'] == stat.modified.microsecondsSinceEpoch &&
            decoded['sampleCount'] == count &&
            decoded['values'] is List) {
          final stored = (decoded['values'] as List)
              .whereType<num>()
              .map((value) => value.toDouble().clamp(0.0, 1.0).toDouble())
              .toList(growable: false);
          if (stored.length == count &&
              stored.any((value) => value > 0.0001)) {
            final immutable = List<double>.unmodifiable(stored);
            _cache[key] = immutable;
            return immutable;
          }
        }
      } catch (_) {
        // A corrupt or stale sidecar is ignored and regenerated from the file.
      }
    }

    final pending = _inFlight[key];
    if (pending != null) return pending;

    final request = _extractFromDevice(
      path: path,
      sampleCount: count,
    );
    _inFlight[key] = request;
    try {
      final values = await request;
      _cache[key] = values;
      if (_cache.length > 128) {
        _cache.remove(_cache.keys.first);
      }
      try {
        await sidecar.writeAsString(
          jsonEncode(<String, Object>{
            'fileSize': stat.size,
            'modifiedMicros': stat.modified.microsecondsSinceEpoch,
            'sampleCount': count,
            'values': values,
          }),
          flush: true,
        );
      } catch (_) {
        // Memory caching remains available when the media directory is read-only.
      }
      return values;
    } finally {
      _inFlight.remove(key);
    }
  }

  static Future<List<double>> _extractFromDevice({
    required String path,
    required int sampleCount,
  }) async {
    final values = await _channel.invokeListMethod<num>(
      'extractWaveform',
      <String, Object>{
        'filePath': path,
        'sampleCount': sampleCount,
      },
    );

    if (values == null || values.isEmpty) {
      throw StateError('The audio decoder returned no waveform samples.');
    }
    final amplitudes = values
        .map((value) => value.toDouble())
        .where((value) => value.isFinite)
        .map((value) => value.clamp(0.0, 1.0).toDouble())
        .toList(growable: false);
    if (amplitudes.isEmpty ||
        amplitudes.every((value) => value <= 0.0001)) {
      throw StateError('The selected audio contains no measurable waveform.');
    }

    if (amplitudes.length == sampleCount) {
      return List<double>.unmodifiable(amplitudes);
    }
    return List<double>.unmodifiable(
      List<double>.generate(sampleCount, (index) {
        final sourceIndex =
            (index * amplitudes.length / sampleCount).floor();
        return amplitudes[math.min(sourceIndex, amplitudes.length - 1)];
      }, growable: false),
    );
  }

  static void clearMemoryCache() {
    _cache.clear();
  }
}
