import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:telware_cross_platform/features/chat/services/video_note_trim_service.dart';

/// Serializes all native camera operations. CameraController does not support
/// overlapping start/stop/pause/dispose calls; every Video Note transition
/// passes through this queue so a slide-cancel cannot race a camera switch.
class VideoNoteOperationQueue {
  Future<void> _tail = Future<void>.value();

  Future<T> run<T>(Future<T> Function() operation) {
    final completer = Completer<T>();
    _tail = _tail.then((_) async {
      try {
        completer.complete(await operation());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }
}

class VideoNoteRecordingResult {
  const VideoNoteRecordingResult({
    required this.filePath,
    required this.durationMilliseconds,
  });

  final String filePath;
  final int durationMilliseconds;

  int get durationSeconds =>
      (durationMilliseconds / 1000).round().clamp(1, 60).toInt();
}

/// Camera recorder with segmented lens switching. Every switch closes the
/// current camera segment and resumes on the new lens. The segments are
/// composed into one MP4 before the draft is returned to the trim editor.
class VideoNoteRecordingService {
  CameraController? _controller;
  Stopwatch? _stopwatch;
  List<CameraDescription> _availableCameras = <CameraDescription>[];
  final List<String> _recordedSegments = <String>[];
  final VideoNoteOperationQueue _operations = VideoNoteOperationQueue();
  bool isRecording = false;
  bool isPaused = false;
  bool isLocked = false;
  bool isSwitchingCamera = false;
  bool _switchRequestPending = false;
  CameraLensDirection _lensDirection = CameraLensDirection.front;

  CameraController? get controller => _controller;
  Duration get elapsed => _stopwatch?.elapsed ?? Duration.zero;
  bool get canSwitchCamera {
    final current = _controller;
    return current != null &&
        current.value.isInitialized &&
        !isSwitchingCamera &&
        !_switchRequestPending &&
        _availableCameras.any((camera) => camera.name != current.description.name);
  }

  void lockRecording() {
    if (isRecording) isLocked = true;
  }

  Future<void> initialize() => _operations.run(_initializeUnlocked);

  Future<void> _initializeUnlocked() async {
    if (_controller?.value.isInitialized == true) return;
    final cameraPermission = await Permission.camera.request();
    if (!cameraPermission.isGranted) {
      throw StateError('Camera permission is required for Video Notes.');
    }
    final microphonePermission = await Permission.microphone.request();
    if (!microphonePermission.isGranted) {
      throw StateError('Microphone permission is required for Video Notes.');
    }

    _availableCameras = await availableCameras();
    if (_availableCameras.isEmpty) {
      throw StateError('No camera is available on this device.');
    }
    final selected = _availableCameras.firstWhere(
      (candidate) => candidate.lensDirection == _lensDirection,
      orElse: () => _availableCameras.first,
    );
    await _initializeCamera(selected);
  }

  Future<void> _initializeCamera(CameraDescription selected) async {
    final next = CameraController(
      selected,
      ResolutionPreset.medium,
      enableAudio: true,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );
    try {
      await next.initialize();
      _controller = next;
      _lensDirection = selected.lensDirection;
    } catch (_) {
      await next.dispose();
      rethrow;
    }
  }

  Future<void> switchCamera() {
    // Drop duplicate taps instead of queueing a second switch back to the
    // original lens after the first switch has completed.
    if (_switchRequestPending) return Future<void>.value();
    _switchRequestPending = true;
    return _operations.run(() async {
      try {
        await _switchCameraUnlocked();
      } finally {
        _switchRequestPending = false;
      }
    });
  }

  Future<void> _switchCameraUnlocked() async {
    final current = _controller;
    if (current == null || !current.value.isInitialized) return;
    if (_availableCameras.length < 2) {
      _availableCameras = await availableCameras();
    }
    final alternatives = _availableCameras
        .where((camera) => camera.name != current.description.name)
        .toList(growable: false);
    if (alternatives.isEmpty) return;

    final previousDescription = current.description;
    final nextDirection = _lensDirection == CameraLensDirection.front
        ? CameraLensDirection.back
        : CameraLensDirection.front;
    final selected = alternatives.firstWhere(
      (camera) => camera.lensDirection == nextDirection,
      orElse: () => alternatives.first,
    );

    final wasRecording = isRecording;
    final wasPaused = isPaused;
    isSwitchingCamera = true;
    try {
      if (wasRecording) {
        _stopwatch?.stop();
        try {
          final recorded = await current.stopVideoRecording();
          await _rememberSegment(recorded.path);
        } catch (_) {
          // A failed segment close must not leave the UI in a false idle
          // state. Attempt to resume the old camera before surfacing failure.
          try {
            await current.startVideoRecording();
            if (wasPaused) await current.pauseVideoRecording();
            if (!wasPaused) _stopwatch?.start();
          } catch (_) {
            isRecording = false;
            isPaused = false;
            isLocked = false;
            _stopwatch?.stop();
          }
          rethrow;
        }
      }

      _controller = null;
      try {
        await current.dispose();
        await _initializeCamera(selected);
        if (wasRecording) {
          final nextController = _controller!;
          await nextController.startVideoRecording();
          if (wasPaused) {
            await nextController.pauseVideoRecording();
          } else {
            _stopwatch?.start();
          }
        }
      } catch (error) {
        // Recover the old lens if the requested camera fails to initialize.
        try {
          final failedController = _controller;
          _controller = null;
          await failedController?.dispose();
          await _initializeCamera(previousDescription);
          if (wasRecording) {
            final restored = _controller!;
            await restored.startVideoRecording();
            if (wasPaused) {
              await restored.pauseVideoRecording();
            } else {
              _stopwatch?.start();
            }
          }
        } catch (_) {
          isRecording = false;
          isPaused = false;
          isLocked = false;
          _stopwatch?.stop();
        }
        rethrow;
      }
    } finally {
      isSwitchingCamera = false;
    }
  }

  Future<void> setFlashMode(FlashMode mode) => _operations.run(() async {
        final camera = _controller;
        if (camera == null || !camera.value.isInitialized) return;
        await camera.setFlashMode(mode);
      });

  Future<void> startRecording() => _operations.run(() async {
        await _initializeUnlocked();
        final camera = _controller;
        if (camera == null || !camera.value.isInitialized) {
          throw StateError('Camera initialization did not complete.');
        }
        if (isRecording) return;
        _recordedSegments.clear();
        await camera.startVideoRecording();
        _stopwatch = Stopwatch()..start();
        isRecording = true;
        isPaused = false;
        isLocked = false;
      });

  Future<void> pauseRecording() => _operations.run(() async {
        final camera = _controller;
        if (!isRecording || isPaused || camera == null) return;
        await camera.pauseVideoRecording();
        _stopwatch?.stop();
        isPaused = true;
      });

  Future<void> resumeRecording() => _operations.run(() async {
        final camera = _controller;
        if (!isRecording || !isPaused || camera == null) return;
        await camera.resumeVideoRecording();
        _stopwatch?.start();
        isPaused = false;
      });

  Future<void> _rememberSegment(String path) async {
    final file = File(path);
    if (!await file.exists() || await file.length() <= 0) {
      throw StateError('A Video Note camera segment is missing or empty.');
    }
    _recordedSegments.add(path);
  }

  Future<VideoNoteRecordingResult?> stopRecording() =>
      _operations.run(_stopRecordingUnlocked);

  Future<VideoNoteRecordingResult?> _stopRecordingUnlocked() async {
    final camera = _controller;
    if (!isRecording || camera == null) return null;
    final stopwatch = _stopwatch;
    final recorded = await camera.stopVideoRecording();
    isRecording = false;
    isPaused = false;
    isLocked = false;
    stopwatch?.stop();
    await _rememberSegment(recorded.path);

    final support = await getApplicationSupportDirectory();
    final directory = Directory(p.join(support.path, 'video_notes'));
    await directory.create(recursive: true);
    final destination = File(
      p.join(directory.path, 'video-note-${DateTime.now().microsecondsSinceEpoch}.mp4'),
    );

    try {
      if (_recordedSegments.length == 1) {
        await File(_recordedSegments.single).copy(destination.path);
      } else {
        await VideoNoteTrimService.mergeSegments(
          inputPaths: List<String>.unmodifiable(_recordedSegments),
          outputPath: destination.path,
        );
      }
      if (!await destination.exists() || await destination.length() <= 0) {
        throw StateError('The final Video Note file is empty.');
      }

      for (final path in _recordedSegments) {
        final source = File(path);
        if (await source.exists()) {
          try {
            await source.delete();
          } catch (_) {}
        }
      }
      final elapsedMs = stopwatch?.elapsedMilliseconds ?? 0;
      _recordedSegments.clear();
      _stopwatch = null;
      return VideoNoteRecordingResult(
        filePath: destination.path,
        durationMilliseconds: elapsedMs,
      );
    } catch (_) {
      if (await destination.exists()) {
        try {
          await destination.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<void> cancelRecording() =>
      _operations.run(_cancelRecordingUnlocked);

  Future<void> _cancelRecordingUnlocked() async {
    final camera = _controller;
    final shouldStop = isRecording;
    try {
      if (shouldStop && camera != null) {
        try {
          final recorded = await camera.stopVideoRecording();
          await _rememberSegment(recorded.path);
        } catch (_) {
          // Cancellation is best-effort: cleanup and release the capture
          // state even if the native camera has already stopped or failed.
        }
      }
    } finally {
      _stopwatch?.stop();
      _stopwatch = null;
      isRecording = false;
      isPaused = false;
      isLocked = false;

      final segments = List<String>.from(_recordedSegments);
      _recordedSegments.clear();
      for (final path in segments) {
        final file = File(path);
        if (await file.exists()) {
          try {
            await file.delete();
          } catch (_) {}
        }
      }
    }
  }

  Future<void> dispose() => _operations.run(() async {
        await _cancelRecordingUnlocked();
        final camera = _controller;
        _controller = null;
        _availableCameras = <CameraDescription>[];
        await camera?.dispose();
      });
}
