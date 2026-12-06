// audio_recorder.dart
import 'dart:async';
import 'dart:io';

import 'package:audio_waveforms/audio_waveforms.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:telware_cross_platform/core/utils.dart';

class AudioRecorderService {
  // TODO: This works only on mobile if you tried to run it on web it will throw an error
  final RecorderController _recorderController;
  String? musicFile;
  bool isRecording = false;
  bool isRecordingCompleted = false;
  bool isRecordingLocked = false;
  bool isRecordingPaused = false;
  double lockRecordingDragPosition = 0;
  final lockPath = "assets/json/passcode_lock.json";
  String? recordingPath;
  int _lastDurationSeconds = 0;
  late Directory appDirectory;

  final Function updateUI; // Function to update the chat screen

  // Constructor to receive setState
  bool _startingRecording = false;

  AudioRecorderService({required this.updateUI})
      : _recorderController = RecorderController()
          ..androidEncoder = AndroidEncoder.aac
          // The file is named .m4a and uploaded as audio/mp4. Use the matching
          // MPEG-4 container instead of raw AAC-ADTS bytes.
          ..androidOutputFormat = AndroidOutputFormat.mpeg4
          ..iosEncoder = IosEncoder.kAudioFormatMPEG4AAC
          ..bitRate = 128000
          ..sampleRate = 44100;

  void dispose() {
    _recorderController.dispose();
  }

  int getDuration() {
    if (_lastDurationSeconds > 0) return _lastDurationSeconds;
    return _recorderController.recordedDuration.inSeconds;
  }

  Future<String> _createRecordingPath() async {
    appDirectory = await getApplicationSupportDirectory();
    final recordingsDirectory =
        Directory('${appDirectory.path}/zenora-voice-recordings');
    await recordingsDirectory.create(recursive: true);
    final uniqueName = 'voice_${DateTime.now().microsecondsSinceEpoch}.m4a';
    return '${recordingsDirectory.path}/$uniqueName';
  }

  Future<void> getDir() async {
    recordingPath ??= await _createRecordingPath();
    if (isRecording || isRecordingCompleted) return;
    updateUI(() {});
  }

  Future<void> _record() async {
    if (_startingRecording) return;
    _startingRecording = true;
    try {
      recordingPath ??= await _createRecordingPath();
      await _recorderController.record(path: recordingPath);
      isRecording = true;
      debugPrint('Voice recording started: $recordingPath');
      updateUI(() {});
    } catch (error, stackTrace) {
      debugPrint('Voice recording failed to start: $error');
      debugPrint(stackTrace.toString());
      recordingPath = null;
      isRecording = false;
      updateUI(() {});
    } finally {
      _startingRecording = false;
    }
  }

  //wait for sending will not set the isRecording to false and you will have to set it manually
  // or call cancel recording to reset every thing
  Future<String?> stopRecording({bool waitForSending = false}) async {
    try {
      recordingPath = await _recorderController.stop(false);
      _lastDurationSeconds = _recorderController.recordedDuration.inSeconds;
      _recorderController.reset();

      if (recordingPath != null) {
        if (waitForSending) return recordingPath;
        isRecordingCompleted = true;
        isRecording = false;
        isRecordingPaused = false;
        updateUI(() {});
        debugPrint(recordingPath);
        debugPrint("Recorded file size: ${File(recordingPath!).lengthSync()}");
        return recordingPath!;
      }
    } catch (e) {
      debugPrint(e.toString());
      return null;
    }
    return null;
  }

  Future<void> startRecording(BuildContext context) async {
    if (isRecording || _startingRecording) return;

    if (isRecordingCompleted) {
      // Preserve the last sent file and allocate a different file next time.
      recordingPath = null;
      updateUI(() {
        isRecordingCompleted = false;
      });
    }
    _lastDurationSeconds = 0;

    var status = await Permission.microphone.status;
    if (status.isGranted) {
      await _record();
      if (isRecording) vibrate();
      return;
    }

    if (status.isDenied || status.isRestricted) {
      status = await Permission.microphone.request();
      if (status.isGranted) {
        await _record();
        if (isRecording) vibrate();
      } else {
        showSnackBarMessage(
            context, 'Microphone permission is required to record audio.');
      }
      return;
    }

    if (status.isPermanentlyDenied) {
      final action = SnackBarAction(
        label: 'Open Settings',
        onPressed: () => openAppSettings(),
      );
      showSnackBarMessage(
        context,
        'Microphone permission is permanently denied. Please enable it in settings.',
        action: action,
      );
    }
  }

  void startOrStopRecording(BuildContext context) async {
    try {
      if (isRecording) {
        stopRecording();
      } else {
        startRecording(context);
      }
    } catch (e) {
      debugPrint(e.toString());
    }
  }

  Future<void> pauseRecording() async {
    try {
      if (isRecordingPaused) {
        await _recorderController.record(path: recordingPath);
        isRecordingPaused = false;
        debugPrint('Voice recording resumed');
      } else {
        await _recorderController.pause();
        isRecordingPaused = true;
        debugPrint('Voice recording paused');
      }
      updateUI(() {});
    } catch (error) {
      debugPrint('Voice recording pause/resume failed: $error');
    }
  }

  String? resetRecording() {
    String? tempPath = recordingPath;
    _lastDurationSeconds = 0;
    isRecording = false;
    isRecordingLocked = false;
    isRecordingPaused = false;
    isRecordingCompleted = false;
    recordingPath = null;
    updateUI(() {});
    return tempPath;
  }

  void deleteRecording() {
    if (recordingPath == null) {
      debugPrint("No recording to delete");
      return;
    }
    if (File(recordingPath!).existsSync()) {
      File(recordingPath!).deleteSync();
      debugPrint("Recording deleted at $recordingPath");
      resetRecording();
    }
  }

  void cancelRecording() async {
    if (isRecording) {
      String? path = await _recorderController.stop(true);
      if (path != null) {
        if (File(path).existsSync()) {
          File(path).deleteSync();
          debugPrint("Recording deleted at $path");
        }
        debugPrint("Recording canceled");
      }
      resetRecording();
    }
  }

  void lockRecording() {
    if (!isRecordingLocked) vibrate();
    isRecordingLocked = true;
    updateUI(() {});
  }

  void lockRecordingDragPositionUpdate(double dragPosition) {
    if (isRecordingLocked) {
      lockRecordingDragPosition = 0;
      return;
    }
    if (dragPosition < 0) {
      lockRecordingDragPosition = dragPosition;
    }
    updateUI(() {});
  }
}
