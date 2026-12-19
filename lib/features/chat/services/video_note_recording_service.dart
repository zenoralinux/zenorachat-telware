import 'dart:io';
import 'package:camera/camera.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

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

/// Camera-only recorder. It never falls back to the audio recorder and returns
/// a durable local draft; sending is owned by the composer after trimming.
class VideoNoteRecordingService {
  CameraController? _controller;
  Stopwatch? _stopwatch;
  bool isRecording = false;
  bool isPaused = false;
  CameraLensDirection _lensDirection = CameraLensDirection.front;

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
    if (cameras.isEmpty) throw StateError('No camera is available on this device.');
    final selected = cameras.firstWhere(
      (candidate) => candidate.lensDirection == _lensDirection,
      orElse: () => cameras.first,
    );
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

  Future<void> switchCamera() async {
    if (isRecording) throw StateError('Stop recording before switching cameras.');
    final cameras = await availableCameras();
    if (cameras.length < 2) return;
    final nextDirection = _lensDirection == CameraLensDirection.front
        ? CameraLensDirection.back
        : CameraLensDirection.front;
    final selected = cameras.firstWhere(
      (camera) => camera.lensDirection == nextDirection,
      orElse: () => cameras.first,
    );
    final old = _controller;
    _controller = null;
    await old?.dispose();
    _lensDirection = selected.lensDirection;
    await initialize();
  }

  Future<void> setFlashMode(FlashMode mode) async {
    final camera = _controller;
    if (camera == null || !camera.value.isInitialized) return;
    await camera.setFlashMode(mode);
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
    final recorded = await camera.stopVideoRecording();
    isRecording = false;
    isPaused = false;
    stopwatch?.stop();

    final source = File(recorded.path);
    if (!await source.exists() || await source.length() <= 0) {
      _stopwatch = null;
      throw StateError('The recorded Video Note file is empty.');
    }

    final support = await getApplicationSupportDirectory();
    final directory = Directory(p.join(support.path, 'video_notes'));
    await directory.create(recursive: true);
    var extension = p.extension(recorded.path).toLowerCase();
    if (extension.isEmpty) extension = '.mp4';
    final name = 'video-note-\${DateTime.now().microsecondsSinceEpoch}$extension';
    final destination = File(p.join(directory.path, name));
    await source.copy(destination.path);
    try {
      await source.delete();
    } catch (_) {}
    final elapsedMs = stopwatch?.elapsedMilliseconds ?? 0;
    _stopwatch = null;
    return VideoNoteRecordingResult(
      filePath: destination.path,
      durationMilliseconds: elapsedMs,
    );
  }

  Future<void> cancelRecording() async {
    final camera = _controller;
    if (isRecording && camera != null) {
      try {
        final recorded = await camera.stopVideoRecording();
        final file = File(recorded.path);
        if (await file.exists()) await file.delete();
      } catch (_) {}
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
