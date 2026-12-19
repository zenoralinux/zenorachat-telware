import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_voice_waveform_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('zenora_voice/waveform');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    ZenoraVoiceWaveformService.clearMemoryCache();
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  Future<File> createVoiceFile() async {
    final directory = await Directory.systemTemp.createTemp('zenora-waveform-');
    final file = File(directory.path + '/voice.m4a');
    await file.writeAsBytes(<int>[1, 2, 3, 4], flush: true);
    return file;
  }

  test('extracts waveform from the local file and caches decoded samples',
      () async {
    final file = await createVoiceFile();
    var nativeCalls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      nativeCalls++;
      expect(call.method, 'extractWaveform');
      final arguments = call.arguments as Map<dynamic, dynamic>;
      expect(arguments['filePath'], file.path);
      expect(arguments['sampleCount'], 52);
      return List<double>.generate(
        52,
        (index) => (index + 1) / 52,
        growable: false,
      );
    });

    final first = await ZenoraVoiceWaveformService.extract(
      filePath: file.path,
    );
    final second = await ZenoraVoiceWaveformService.extract(
      filePath: file.path,
    );

    expect(first, hasLength(52));
    expect(first.first, closeTo(1 / 52, .0001));
    expect(first.last, closeTo(1, .0001));
    expect(second, equals(first));
    expect(nativeCalls, 1);

    await file.parent.delete(recursive: true);
  });

  test('does not turn a silent or invalid decode into a synthetic waveform',
      () async {
    final file = await createVoiceFile();
    messenger.setMockMethodCallHandler(channel, (call) async {
      return List<double>.filled(52, 0);
    });

    await expectLater(
      ZenoraVoiceWaveformService.extract(filePath: file.path),
      throwsA(isA<StateError>()),
    );

    await file.parent.delete(recursive: true);
  });

  test('resamples native output to the requested sample count', () async {
    final file = await createVoiceFile();
    messenger.setMockMethodCallHandler(channel, (call) async {
      return <double>[.1, .3, .7, 1];
    });

    final values = await ZenoraVoiceWaveformService.extract(
      filePath: file.path,
      sampleCount: 48,
    );

    expect(values, hasLength(48));
    expect(values.first, .1);
    expect(values.last, 1);
    await file.parent.delete(recursive: true);
  });
  test('quiet decoded bins remain visible as low waveform bars', () {
    expect(ZenoraVoiceWaveformService.displayAmplitude(0), .018);
    expect(ZenoraVoiceWaveformService.displayAmplitude(.004), .018);
    expect(ZenoraVoiceWaveformService.displayAmplitude(.018), .018);
    expect(ZenoraVoiceWaveformService.displayAmplitude(.42), .42);
    expect(ZenoraVoiceWaveformService.displayAmplitude(2), 1);
  });

  test('placeholder waveform stays stable for the same message key', () {
    final first = ZenoraVoiceWaveformService.placeholder(
      seed: 'room-12:message-84:6500',
    );
    final second = ZenoraVoiceWaveformService.placeholder(
      seed: 'room-12:message-84:6500',
    );
    final anotherMessage = ZenoraVoiceWaveformService.placeholder(
      seed: 'room-12:message-85:6500',
    );

    expect(first, hasLength(52));
    expect(second, equals(first));
    expect(anotherMessage, isNot(equals(first)));
    expect(first.every((value) => value > 0 && value <= 1), isTrue);
    expect(first.toSet().length, greaterThan(1));
  });

}
