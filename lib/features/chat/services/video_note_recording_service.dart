import 'dart:io';

import 'package:camera/camera.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

/// Result of a completed circular Video Note recording.
class VideoNoteRecordingResult {
  const VideoNoteRecordingResult({
    required this.filePath,
    required this.durationSeconds,
  });

  final String filePath;
  final int durationSeconds;
}

/// Owns the camera session used by the existing chat composer.
///
/// The camera source remains rectangular MP4; circular presentation belongs
/// to the Video Note message bubble, not to the encoded media file.
class VideoNoteRecordingService {
  CameraController? _controller;
  Stopwatch? _stopwatch;
  bool isRecording = false;
  bool isPaused = false;

  CameraController? get controller => _controller;
  Duration get elapsed => _stopwatch?.elapsed ?? Duration.zero;

  Future<void> initialize() async {
    if (_controller?.value.isInitialized == true) return;

    final cameraPermission = await Permission.camera.request();
    if (!cameraPermission.isGranted) {
      throw StateError('Camera permission is required for Video Notes.');
    }
    final microphonePermission = await Permission.microphone.request();
    if (!microphonePermission.isGranted) {
      throw StateError('Microphone permission is required for Video Notes.');
    }

    final cameras = await availableCameras();
    if (cameras.isEmpty) {
      throw StateError('No camera is available on this device.');
    }

    final camera = cameras.firstWhere(
      (candidate) => candidate.lensDirection == CameraLensDirection.front,
      orElse: () => cameras.first,
    );
    final nextController = CameraController(
      camera,
      ResolutionPreset.medium,
      enableAudio: true,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );

    try {
      await nextController.initialize();
      _controller = nextController;
    } catch (_) {
      await nextController.dispose();
      rethrow;
    }
  }

  Future<void> startRecording() async {
    await initialize();
    final camera = _controller;
    if (camera == null || !camera.value.isInitialized) {
      throw StateError('Camera initialization did not complete.');
    }
    if (isRecording) return;

    await camera.startVideoRecording();
    _stopwatch = Stopwatch()..start();
    isRecording = true;
    isPaused = false;
  }

  Future<void> pauseRecording() async {
    final camera = _controller;
    if (!isRecording || isPaused || camera == null) return;
    await camera.pauseVideoRecording();
    _stopwatch?.stop();
    isPaused = true;
  }

  Future<void> resumeRecording() async {
    final camera = _controller;
    if (!isRecording || !isPaused || camera == null) return;
    await camera.resumeVideoRecording();
    _stopwatch?.start();
    isPaused = false;
  }

  Future<VideoNoteRecordingResult?> stopRecording() async {
    final camera = _controller;
    if (!isRecording || camera == null) return null;

    final stopwatch = _stopwatch;
    final recordedFile = await camera.stopVideoRecording();
    isRecording = false;
    isPaused = false;
    stopwatch?.stop();

    final source = File(recordedFile.path);
    if (!await source.exists() || await source.length() <= 0) {
      _stopwatch = null;
      throw StateError('The recorded Video Note file is empty.');
    }

    // Keep an app-private durable copy; temp camera files may be evicted while
    // an optimistic Zenora send is waiting for network retry or app restart.
    final supportDirectory = await getApplicationSupportDirectory();
    final videoDirectory = Directory(p.join(supportDirectory.path, 'video_notes'));
    await videoDirectory.create(recursive: true);

    var extension = p.extension(recordedFile.path).toLowerCase();
    if (extension.isEmpty) extension = '.mp4';
    final fileName = 'video-note-${DateTime.now().microsecondsSinceEpoch}$extension';
    final destination = File(p.join(videoDirectory.path, fileName));
    await source.copy(destination.path);

    try {
      await source.delete();
    } catch (_) {
      // The durable copy is already complete; a leftover camera temp file is
      // harmless and must not turn a successful recording into a failure.
    }

    final durationSeconds =
        ((stopwatch?.elapsedMilliseconds ?? 0) / 1000).ceil();
    _stopwatch = null;
    return VideoNoteRecordingResult(
      filePath: destination.path,
      durationSeconds: durationSeconds,
    );
  }

  Future<void> cancelRecording() async {
    final camera = _controller;
    if (isRecording && camera != null) {
      try {
        final recordedFile = await camera.stopVideoRecording();
        final file = File(recordedFile.path);
        if (await file.exists()) await file.delete();
      } catch (_) {
        // Cancellation is best-effort; reset the state even if the camera
        // plugin has already stopped because of a lifecycle transition.
      }
    }
    _stopwatch?.stop();
    _stopwatch = null;
    isRecording = false;
    isPaused = false;
  }

  Future<void> dispose() async {
    await cancelRecording();
    final camera = _controller;
    _controller = null;
    await camera?.dispose();
  }
}
