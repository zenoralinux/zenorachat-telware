import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/services/video_note_recording_service.dart';

void main() {
  test('camera switch and cancellation operations execute in submission order',
      () async {
    final queue = VideoNoteOperationQueue();
    final switchGate = Completer<void>();
    final switchStarted = Completer<void>();
    final events = <String>[];

    final switching = queue.run(() async {
      events.add('switch:start');
      switchStarted.complete();
      await switchGate.future;
      events.add('switch:end');
    });
    final cancelling = queue.run(() async {
      events.add('cancel');
    });

    // The operation queue intentionally starts work on a microtask so it can
    // serialize all camera calls, rather than running them inline.
    await switchStarted.future;
    expect(events, <String>['switch:start']);
    switchGate.complete();
    await Future.wait<void>(<Future<void>>[switching, cancelling]);

    expect(events, <String>['switch:start', 'switch:end', 'cancel']);
  });

  test('a failed camera operation does not block the next cleanup operation',
      () async {
    final queue = VideoNoteOperationQueue();
    var cleanupRan = false;

    final failedOperation = queue.run<void>(() async {
      throw StateError('camera switch failed');
    });
    final cleanupOperation = queue.run<void>(() async {
      cleanupRan = true;
    });

    await expectLater(failedOperation, throwsStateError);
    await cleanupOperation;
    expect(cleanupRan, isTrue);
  });

  test('video lock is persistent until cancellation resets the capture state',
      () async {
    final recorder = VideoNoteRecordingService();
    recorder.isRecording = true;

    recorder.lockRecording();
    expect(recorder.isLocked, isTrue);

    await recorder.cancelRecording();
    expect(recorder.isRecording, isFalse);
    expect(recorder.isLocked, isFalse);
  });
}
