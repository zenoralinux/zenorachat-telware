import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:telware_cross_platform/features/chat/services/video_note_trim_service.dart';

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
///
/// Camera operations are serialized. CameraController does not support
/// overlapping start/stop/dispose calls, so callers may safely request a
/// cancel while a lens switch is in progress without racing the controller.
class VideoNoteRecordingService {
  CameraController? _controller;
  Stopwatch? _stopwatch;
  List<CameraDescription> _availableCameras = <CameraDescription>[];
  final List<String> _recordedSegments = <String>[];
  Future<void> _operationQueue = Future<void>.value();

  bool isRecording = false;
  bool isPaused = false;
  CameraLensDirection _lensDirection = CameraLensDirection.front;

  CameraController? get controller => _controller;
  Duration get elapsed => _stopwatch?.elapsed ?? Duration.zero;
  bool get canSwitchCamera => _availableCameras.length > 1;

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final pending = _operationQueue.then<T>((_) => operation());
    _operationQueue = pending.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return pending;
  }

  Future<void> initialize() => _serialize(_initializeInternal);

  Future<void> _initializeInternal() async {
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

  Future<void> switchCamera() => _serialize(_switchCameraInternal);

  Future<void> _switchCameraInternal() async {
    final current = _controller;
    if (current == null || !current.value.isInitialized) return;
    if (_availableCameras.length < 2) {
      _availableCameras = await availableCameras();
    }
    if (_availableCameras.length < 2) return;

    final previousDescription = current.description;
    final nextDirection = _lensDirection == CameraLensDirection.front
        ? CameraLensDirection.back
        : CameraLensDirection.front;
    final selected = _availableCameras.firstWhere(
      (camera) => camera.lensDirection == nextDirection,
      orElse: () => _availableCameras.firstWhere(
        (camera) => camera.name != previousDescription.name,
        orElse: () => _availableCameras.first,
      ),
    );

    final wasRecording = isRecording;
    final wasPaused = isPaused;
    if (wasRecording) {
      _stopwatch?.stop();
      try {
        final recorded = await current.stopVideoRecording();
        await _rememberSegment(recorded.path);
      } catch (_) {
        if (!wasPaused) _stopwatch?.start();
        rethrow;
      }
      // Keep the logical recording state active while the next lens is
      // initialized. A queued pointer-up/finish action must still stop the
      // resumed segment once this serialized switch operation completes.
    }

    _controller = null;
    try {
      await current.dispose();
      await _initializeCamera(selected);
      if (wasRecording) {
        final nextController = _controller!;
        await nextController.startVideoRecording();
        isRecording = true;
        if (wasPaused) {
          await nextController.pauseVideoRecording();
          isPaused = true;
        } else {
          _stopwatch?.start();
        }
      }
    } catch (error, stackTrace) {
      // Recover the old lens if the requested camera fails to initialize.
      try {
        final failedController = _controller;
        _controller = null;
        await failedController?.dispose();
        await _initializeCamera(previousDescription);
        if (wasRecording) {
          final restored = _controller!;
          await restored.startVideoRecording();
          isRecording = true;
          if (wasPaused) {
            await restored.pauseVideoRecording();
            isPaused = true;
          } else {
            _stopwatch?.start();
          }
        }
      } catch (_) {
        isRecording = false;
        isPaused = false;
        _stopwatch?.stop();
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  Future<void> setFlashMode(FlashMode mode) => _serialize(() async {
        final camera = _controller;
        if (camera == null || !camera.value.isInitialized) return;
        await camera.setFlashMode(mode);
      });

  Future<void> startRecording() => _serialize(() async {
        await _initializeInternal();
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
      });

  Future<void> pauseRecording() => _serialize(() async {
        final camera = _controller;
        if (!isRecording || isPaused || camera == null) return;
        await camera.pauseVideoRecording();
        _stopwatch?.stop();
        isPaused = true;
      });

  Future<void> resumeRecording() => _serialize(() async {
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
      _serialize(_stopRecordingInternal);

  Future<VideoNoteRecordingResult?> _stopRecordingInternal() async {
    final camera = _controller;
    if (!isRecording || camera == null) return null;
    final stopwatch = _stopwatch;
    final recorded = await camera.stopVideoRecording();
    isRecording = false;
    isPaused = false;
    stopwatch?.stop();
    await _rememberSegment(recorded.path);

    final support = await getApplicationSupportDirectory();
    final directory = Directory(p.join(support.path, 'video_notes'));
    await directory.create(recursive: true);
    final destination = File(
      p.join(
        directory.path,
        'video-note-${DateTime.now().microsecondsSinceEpoch}.mp4',
      ),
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

  Future<void> cancelRecording() => _serialize(_cancelRecordingInternal);

  Future<void> _cancelRecordingInternal() async {
    final camera = _controller;
    if (isRecording && camera != null) {
      try {
        final recorded = await camera.stopVideoRecording();
        await _rememberSegment(recorded.path);
      } catch (_) {}
    }
    _stopwatch?.stop();
    _stopwatch = null;
    isRecording = false;
    isPaused = false;
    for (final path in _recordedSegments) {
      final file = File(path);
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
    }
    _recordedSegments.clear();
  }

  Future<void> dispose() => _serialize(() async {
        await _cancelRecordingInternal();
        final camera = _controller;
        _controller = null;
        await camera?.dispose();
      });
}
