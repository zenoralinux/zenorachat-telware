import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mime/mime.dart';
import 'package:path_provider/path_provider.dart';
import 'package:telware_cross_platform/core/constants/constant.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'dart:async';
import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/core/view/widget/lottie_viewer.dart';
import 'package:telware_cross_platform/features/chat/services/audio_recording_service.dart';
import 'package:telware_cross_platform/features/chat/services/voice_trim_service.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_voice_waveform_service.dart';
import 'package:telware_cross_platform/features/chat/services/video_note_recording_service.dart';
import 'package:telware_cross_platform/features/chat/services/video_note_trim_service.dart';
import 'package:telware_cross_platform/features/chat/view/widget/video_note_trim_editor.dart';
import 'package:telware_cross_platform/features/chat/view/widget/composer_recording_controls.dart';
import 'package:telware_cross_platform/features/chat/view/widget/video_note_camera_preview.dart';
import 'package:telware_cross_platform/features/chat/view/widget/video_note_mode_toggle.dart';
import 'package:telware_cross_platform/features/chat/view/widget/voice_trim_editor.dart';
import 'package:telware_cross_platform/features/chat/view/widget/composer_recording_overlay_controller.dart';
import 'package:telware_cross_platform/features/chat/models/gif_models.dart';
import 'package:telware_cross_platform/features/chat/view/widget/emoji_picker_widget.dart';

enum _ComposerCaptureMode { voice, videoNote }

class BottomInputBarWidget extends ConsumerStatefulWidget {
  final TextEditingController controller; // Accept controller as a parameter
  final bool isEditing;
  final bool notAllowedToSend;
  final String? chatID;
  final Future<bool> Function(String stickerName) onSendSticker;
  final Future<bool> Function(GifItem gif) onSendGif;
  final void Function() unreferenceMessages;
  final void Function() editMessage;
  final void Function({
    required String contentType,
    required WidgetRef ref,
    String? fileName,
    String? caption,
    String? filePath,
    bool? getRecordingPath,
    bool isMusic,
    int? durationSeconds,
    String? thumbnailPath,
  }) sendMessage;
  final Future<void> Function({
    required List<String> filePaths,
    required List<int> durationsSeconds,
    required WidgetRef ref,
  }) sendAlbum;
  final AudioRecorderService audioRecorderService;
  final ComposerRecordingOverlayController recordingOverlayController;

  const BottomInputBarWidget({
    super.key,
    this.chatID,
    required this.sendMessage,
    required this.sendAlbum,
    required this.controller,
    required this.onSendSticker,
    required this.onSendGif,
    required this.unreferenceMessages,
    required this.editMessage,
    required this.audioRecorderService,
    required this.recordingOverlayController,
    required this.isEditing,
    required this.notAllowedToSend,
  });

  @override
  ConsumerState<BottomInputBarWidget> createState() =>
      BottomInputBarWidgetState();
}

class BottomInputBarWidgetState extends ConsumerState<BottomInputBarWidget> {
  bool isTextEmpty = true;
  int elapsedTime = 0; // Track the elapsed time in seconds
  double _dragPosition = 0;
  final double _cancelThreshold = 100.0; // Drag threshold for complete fade
  final double _lockThreshold = 100.0; // Drag threshold for lock recording
  bool isCanceled = false;
  Timer? _timer;
  final FocusNode _textFieldFocusNode = FocusNode();
  bool _emojiShowing = false;
  final VideoNoteRecordingService _videoNoteRecorder =
      VideoNoteRecordingService();
  bool _isVideoNoteMode = false;
  bool _isVideoNoteLocked = false;
  bool _isStartingVideoNote = false;
  bool _isPreparingVideoNoteCamera = false;
  bool _isSwitchingVideoNoteCamera = false;
  bool _isCancellingVideoNote = false;
  bool _isFinishingVideoNote = false;
  int _videoNoteFrameExtractionGeneration = 0;
  bool _videoNoteLockRequestedWhileStarting = false;
  bool _videoNoteFingerReleased = false;
  bool _videoNoteCancelledWhileStarting = false;
  Timer? _videoNoteTimer;
  int _videoNoteElapsedSeconds = 0;
  int _voiceTrimStartMilliseconds = 0;
  int _voiceTrimEndMilliseconds = 0;
  List<double> _voiceDraftWaveform = <double>[];
  bool _isLoadingVoiceDraftWaveform = false;
  bool _isSendingVoiceDraft = false;
  _ComposerCaptureMode? _activeCaptureMode;
  String? _videoNoteDraftPath;
  int _videoNoteDraftDurationMilliseconds = 0;
  int _videoNoteTrimStartMilliseconds = 0;
  int _videoNoteTrimEndMilliseconds = 0;
  List<String> _videoNoteDraftFrames = <String>[];
  bool _isPreparingVideoNoteFrames = false;
  bool _isSendingVideoNoteDraft = false;

  bool get _isVideoNoteCaptureActive =>
      _isStartingVideoNote || _videoNoteRecorder.isRecording;

  void _syncVideoNoteOverlayState() {
    widget.recordingOverlayController.updateVideoNote(
      isRecording: _videoNoteRecorder.isRecording,
      isLocked: _videoNoteRecorder.isLocked,
      dragPosition: _dragPosition,
    );
  }

  void _attachVideoNoteOverlayCallback() {
    widget.recordingOverlayController.onVideoNoteFinish = () {
      if (!mounted) return;
      if (_isStartingVideoNote && !_videoNoteRecorder.isRecording) {
        unawaited(_cancelVideoNoteRecording());
      } else {
        unawaited(_stopVideoNoteToDraft());
      }
    };
    _syncVideoNoteOverlayState();
  }

  Future<void> _toggleVideoNoteMode() async {
    if (widget.notAllowedToSend || _videoNoteRecorder.isRecording ||
        _isStartingVideoNote || _isPreparingVideoNoteCamera ||
        widget.audioRecorderService.isRecording ||
        widget.audioRecorderService.isRecordingCompleted) {
      return;
    }

    if (_isVideoNoteMode) {
      setState(() {
        _isVideoNoteMode = false;
        _isPreparingVideoNoteCamera = false;
      });
      widget.recordingOverlayController.clearVideoNote();
      await _videoNoteRecorder.dispose();
      return;
    }

    // Prepare the camera before long-press capture so recording starts
    // immediately and the user can frame the shot in the circular preview.
    setState(() {
      _isVideoNoteMode = true;
      _isPreparingVideoNoteCamera = true;
    });
    try {
      await _videoNoteRecorder.initialize();
      if (!mounted) {
        await _videoNoteRecorder.dispose();
        return;
      }
      setState(() => _isPreparingVideoNoteCamera = false);
    } catch (error) {
      if (mounted) {
        setState(() {
          _isVideoNoteMode = false;
          _isPreparingVideoNoteCamera = false;
        });
        showToastMessage('Camera could not be prepared: $error');
      }
      await _videoNoteRecorder.dispose();
    }
  }

  Future<void> _startVideoNoteRecording() async {
    if (_activeCaptureMode != _ComposerCaptureMode.videoNote || widget.notAllowedToSend ||
        _videoNoteRecorder.isRecording || _isStartingVideoNote ||
        _isCancellingVideoNote || _isFinishingVideoNote) {
      return;
    }
    _videoNoteFingerReleased = false;
    _videoNoteCancelledWhileStarting = false;
    _videoNoteLockRequestedWhileStarting = false;
    setState(() {
      _isStartingVideoNote = true;
      _isVideoNoteLocked = false;
    });
    try {
      await _videoNoteRecorder.startRecording();
      if (!mounted) {
        await _videoNoteRecorder.cancelRecording();
        return;
      }
      _videoNoteTimer?.cancel();
      if (_videoNoteCancelledWhileStarting) {
        _videoNoteCancelledWhileStarting = false;
        await _videoNoteRecorder.cancelRecording();
        _videoNoteLockRequestedWhileStarting = false;
        if (mounted) setState(() {
          _isStartingVideoNote = false;
          _isCancellingVideoNote = false;
          _isVideoNoteLocked = false;
          _dragPosition = 0;
          _activeCaptureMode = null;
        });
        widget.recordingOverlayController.clearVideoNote();
        return;
      }
      if (_videoNoteLockRequestedWhileStarting) {
        _videoNoteRecorder.lockRecording();
      }
      _videoNoteLockRequestedWhileStarting = false;
      setState(() {
        _isStartingVideoNote = false;
        _isVideoNoteLocked = _videoNoteRecorder.isLocked;
        _videoNoteElapsedSeconds = 0;
        _dragPosition = 0;
      });
      _syncVideoNoteOverlayState();
      _videoNoteTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_videoNoteRecorder.isRecording) return;
        setState(() { _videoNoteElapsedSeconds = _videoNoteRecorder.elapsed.inSeconds; });
        if (_videoNoteRecorder.elapsed >= const Duration(seconds: 59)) {
          unawaited(_stopVideoNoteToDraft());
        }
      });
      // Camera initialization can take longer than the platform long-press
      // callback. Honour a finger release that happened while it initialized.
      if (_videoNoteFingerReleased && !_isVideoNoteLocked) {
        unawaited(_stopVideoNoteToDraft());
      }
    } catch (error) {
      if (mounted) {
        widget.recordingOverlayController.clearVideoNote();
        setState(() {
          _isStartingVideoNote = false;
          _isCancellingVideoNote = false;
          _isFinishingVideoNote = false;
          _isVideoNoteMode = false;
          _isVideoNoteLocked = false;
          _dragPosition = 0;
          _activeCaptureMode = null;
        });
        showToastMessage('Camera recording could not start: $error');
      }
      await _videoNoteRecorder.dispose();
    }
  }

  Future<void> _stopVideoNoteToDraft() async {
    // The pointer-up callback, floating Finish button and 59-second timer can
    // arrive in the same frame. Claim the finish transition synchronously.
    if (_isFinishingVideoNote ||
        _isCancellingVideoNote ||
        !_videoNoteRecorder.isRecording) {
      return;
    }
    _isFinishingVideoNote = true;
    _videoNoteTimer?.cancel();
    _videoNoteTimer = null;
    _activeCaptureMode = null;
    _dragPosition = 0;
    if (mounted) setState(() {});

    try {
      final result = await _videoNoteRecorder.stopRecording();
      widget.recordingOverlayController.clearVideoNote();
      if (result == null || result.filePath.isEmpty) {
        throw StateError('The recorded video note is empty.');
      }
      if (result.durationMilliseconds < VideoNoteTrimService.minimumTrimMilliseconds) {
        final file = File(result.filePath);
        if (await file.exists()) await file.delete();
        await _videoNoteRecorder.dispose();
        if (mounted) {
          setState(() {
            _activeCaptureMode = null;
            _isVideoNoteMode = false;
            _isVideoNoteLocked = false;
            _isFinishingVideoNote = false;
            _dragPosition = 0;
          });
          showToastMessage('Record a slightly longer video message.');
        }
        return;
      }
      if (!mounted) return;

      setState(() {
        _isVideoNoteLocked = false;
        _videoNoteElapsedSeconds = result.durationSeconds;
        _dragPosition = 0;
        _isVideoNoteMode = false;
        _activeCaptureMode = null;
        _videoNoteDraftPath = result.filePath;
        _videoNoteDraftDurationMilliseconds = result.durationMilliseconds;
        _videoNoteTrimStartMilliseconds = 0;
        _videoNoteTrimEndMilliseconds = result.durationMilliseconds;
        _videoNoteDraftFrames = <String>[];
        _isPreparingVideoNoteFrames = true;
        _isSendingVideoNoteDraft = false;
        _isFinishingVideoNote = false;
      });
      await _videoNoteRecorder.dispose();

      final extractionGeneration = ++_videoNoteFrameExtractionGeneration;
      try {
        final frames = await VideoNoteTrimService.extractFrames(
          filePath: result.filePath,
          durationMilliseconds: result.durationMilliseconds,
          count: 12,
        );
        if (mounted &&
            extractionGeneration == _videoNoteFrameExtractionGeneration &&
            _videoNoteDraftPath == result.filePath) {
          setState(() => _videoNoteDraftFrames = frames);
        }
      } catch (error) {
        debugPrint('Video Note filmstrip extraction failed: $error');
      } finally {
        if (mounted &&
            extractionGeneration == _videoNoteFrameExtractionGeneration &&
            _videoNoteDraftPath == result.filePath) {
          setState(() => _isPreparingVideoNoteFrames = false);
        }
      }
    } catch (error) {
      widget.recordingOverlayController.clearVideoNote();
      if (mounted) showToastMessage('Failed to finish Video Note: $error');
      await _videoNoteRecorder.cancelRecording();
      if (mounted) {
        setState(() {
          _isVideoNoteLocked = false;
          _isVideoNoteMode = false;
          _dragPosition = 0;
          _activeCaptureMode = null;
          _isFinishingVideoNote = false;
        });
      }
      await _videoNoteRecorder.dispose();
    } finally {
      if (mounted && _isFinishingVideoNote) {
        setState(() => _isFinishingVideoNote = false);
      }
    }
  }

  Future<void> _sendVideoNoteDraft() async {
    if (_isSendingVideoNoteDraft) return;
    final sourcePath = (_videoNoteDraftPath ?? '').trim();
    final sourceDuration = _videoNoteDraftDurationMilliseconds;
    if (sourcePath.isEmpty || sourceDuration < VideoNoteTrimService.minimumTrimMilliseconds) {
      showToastMessage('The video message draft is no longer available.');
      return;
    }
    final start = _videoNoteTrimStartMilliseconds.clamp(0, sourceDuration).toInt();
    final end = _videoNoteTrimEndMilliseconds.clamp(start, sourceDuration).toInt();
    if (end - start < VideoNoteTrimService.minimumTrimMilliseconds) {
      showToastMessage('Select at least one second of video.');
      return;
    }
    setState(() => _isSendingVideoNoteDraft = true);
    String sendPath = sourcePath;
    var durationMs = end - start;
    try {
      if (start > 20 || end < sourceDuration - 20) {
        final trimmed = await VideoNoteTrimService.trim(
          inputPath: sourcePath, startMilliseconds: start, endMilliseconds: end);
        sendPath = trimmed.filePath;
        durationMs = trimmed.durationMilliseconds;
      }
      String? thumbnailPath;
      if (_videoNoteDraftFrames.isNotEmpty) {
        final index = (((start + end) / 2 / sourceDuration) *
          (_videoNoteDraftFrames.length - 1)).round().clamp(0, _videoNoteDraftFrames.length - 1);
        thumbnailPath = _videoNoteDraftFrames[index];
      }
      widget.sendMessage(
        ref: ref,
        contentType: 'video_note',
        filePath: sendPath,
        fileName: sendPath.split('/').last,
        durationSeconds: (durationMs / 1000).round().clamp(1, 60).toInt(),
        thumbnailPath: thumbnailPath,
      );
      widget.unreferenceMessages();
      if (!mounted) return;
      setState(() {
        _videoNoteDraftPath = null;
        _videoNoteDraftDurationMilliseconds = 0;
        _videoNoteTrimStartMilliseconds = 0;
        _videoNoteTrimEndMilliseconds = 0;
        _videoNoteDraftFrames = <String>[];
        _isPreparingVideoNoteFrames = false;
        _isSendingVideoNoteDraft = false;
        _activeCaptureMode = null;
      });
    } catch (error) {
      debugPrint('Video Note trim/send preparation failed: $error');
      if (mounted) {
        setState(() => _isSendingVideoNoteDraft = false);
        showToastMessage('Could not prepare the video message. The original recording is kept.');
      }
    }
  }

  Future<void> _discardVideoNoteDraft() async {
    final path = _videoNoteDraftPath;
    final frames = List<String>.from(_videoNoteDraftFrames);
    if (path != null && path.isNotEmpty) {
      final file = File(path);
      if (await file.exists()) { try { await file.delete(); } catch (_) {} }
    }
    for (final framePath in frames) {
      final frame = File(framePath);
      if (await frame.exists()) { try { await frame.delete(); } catch (_) {} }
    }
    if (!mounted) return;
    setState(() {
      _videoNoteDraftPath = null;
      _videoNoteDraftDurationMilliseconds = 0;
      _videoNoteTrimStartMilliseconds = 0;
      _videoNoteTrimEndMilliseconds = 0;
      _videoNoteDraftFrames = <String>[];
      _isPreparingVideoNoteFrames = false;
      _isSendingVideoNoteDraft = false;
    });
  }

  Future<void> _cancelVideoNoteRecording() async {
    // Latch before the first await: repeated slide updates must not issue
    // multiple CameraController.stopVideoRecording calls.
    if (_isCancellingVideoNote || _isFinishingVideoNote) return;
    _isCancellingVideoNote = true;
    _videoNoteTimer?.cancel();
    _videoNoteTimer = null;

    if (_isStartingVideoNote && !_videoNoteRecorder.isRecording) {
      _videoNoteCancelledWhileStarting = true;
      _videoNoteLockRequestedWhileStarting = false;
      _videoNoteFingerReleased = true;
      _activeCaptureMode = null;
      widget.recordingOverlayController.clearVideoNote();
      if (mounted) {
        setState(() {
          _isVideoNoteLocked = false;
          _dragPosition = 0;
        });
      }
      // _startVideoNoteRecording owns the in-flight camera initialization and
      // will perform the one cancellation as soon as startRecording resolves.
      return;
    }

    _activeCaptureMode = null;
    if (mounted) {
      setState(() {
        _isVideoNoteLocked = false;
        _dragPosition = 0;
      });
    }
    try {
      await _videoNoteRecorder.cancelRecording();
    } catch (error) {
      if (mounted) showToastMessage('Could not cancel Video Note: $error');
    } finally {
      widget.recordingOverlayController.clearVideoNote();
      if (mounted) {
        setState(() {
          _isStartingVideoNote = false;
          _isCancellingVideoNote = false;
          _isVideoNoteLocked = false;
          _videoNoteElapsedSeconds = 0;
          _dragPosition = 0;
          _activeCaptureMode = null;
        });
      }
    }
  }

  Future<void> _toggleVideoNotePause() async {
    if (_isCancellingVideoNote || _isFinishingVideoNote) return;
    try {
      if (_videoNoteRecorder.isPaused) {
        await _videoNoteRecorder.resumeRecording();
      } else {
        await _videoNoteRecorder.pauseRecording();
      }
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) showToastMessage('Could not pause/resume Video Note: $error');
    }
  }

  Future<void> _switchVideoNoteCamera() async {
    if (_isSwitchingVideoNoteCamera ||
        _isCancellingVideoNote ||
        _isFinishingVideoNote ||
        !_videoNoteRecorder.canSwitchCamera) {
      return;
    }
    setState(() => _isSwitchingVideoNoteCamera = true);
    try {
      await _videoNoteRecorder.switchCamera();
    } catch (error) {
      if (mounted) {
        showToastMessage('Could not switch Video Note camera: $error');
      }
    } finally {
      _syncVideoNoteOverlayState();
      if (mounted) setState(() => _isSwitchingVideoNoteCamera = false);
    }
  }

  Widget _buildVideoNoteCameraPreview() {
    final progress = (_videoNoteRecorder.elapsed.inMilliseconds / 59500)
        .clamp(0.0, 1.0)
        .toDouble();
    return VideoNoteCameraPreview(
      controller: _videoNoteRecorder.controller,
      progress: progress,
      isStarting: _isStartingVideoNote || _isPreparingVideoNoteCamera,
      canSwitchCamera: _videoNoteRecorder.canSwitchCamera ||
          _isSwitchingVideoNoteCamera,
      isSwitchingCamera: _isSwitchingVideoNoteCamera,
      onSwitchCamera: () => unawaited(_switchVideoNoteCamera()),
    );
  }

  @override
  void initState() {
    super.initState();
    _attachVideoNoteOverlayCallback();
    startTimer();
    isTextEmpty = widget.controller.text.isEmpty;
  }

  @override
  void didUpdateWidget(BottomInputBarWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.recordingOverlayController != widget.recordingOverlayController) {
      oldWidget.recordingOverlayController.onVideoNoteFinish = null;
      oldWidget.recordingOverlayController.clearVideoNote();
      _attachVideoNoteOverlayCallback();
    }
    if (oldWidget.audioRecorderService.isRecording !=
            widget.audioRecorderService.isRecording ||
        oldWidget.audioRecorderService.isRecordingCompleted !=
            widget.audioRecorderService.isRecordingCompleted ||
        oldWidget.audioRecorderService.isRecordingLocked !=
            widget.audioRecorderService.isRecordingLocked ||
        oldWidget.audioRecorderService.isRecordingPaused !=
            widget.audioRecorderService.isRecordingPaused ||
        oldWidget.audioRecorderService.recordingPath !=
            widget.audioRecorderService.recordingPath) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _videoNoteTimer?.cancel();
    widget.recordingOverlayController.onVideoNoteFinish = null;
    widget.recordingOverlayController.clearVideoNote();
    unawaited(_videoNoteRecorder.dispose());
    super.dispose();
  }

  void startTimer() {
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (widget.audioRecorderService.isRecordingPaused) {
        return;
      }
      if (!widget.audioRecorderService.isRecording) {
        elapsedTime = 0;
        return;
      }
      setState(() {
        elapsedTime++;
      });
    });
  }

  List<String> mediaFiles = [];

  Future<void> _loadMediaFiles() async {
    if (widget.notAllowedToSend) return;
    mediaFiles.clear();
    const int maxFiles = MAX_SELECTED_FILES;
    const int maxSizeInBytes = MAX_FILE_SIZE;

    final List<XFile> media =
        await ImagePicker().pickMultipleMedia(limit: maxFiles);
    if (media.isEmpty) return;
    if (media.length > maxFiles) {
      showToastMessage('You can only select up to $maxFiles files');
      return;
    }

    final Directory appDir = await getTemporaryDirectory();
    final selected = <Map<String, dynamic>>[];
    for (final mediaFile in media) {
      final file = File(mediaFile.path);
      final size = await file.length();
      if (size <= 0) continue;
      if (size > maxSizeInBytes) {
        showToastMessage(
          'File size exceeds the limit of ${(maxSizeInBytes / 1024 / 1024).toStringAsFixed(0)} MB',
        );
        continue;
      }

      final fileName = mediaFile.name.isNotEmpty
          ? mediaFile.name
          : mediaFile.path.split('/').last;
      final uniqueName =
          '${DateTime.now().microsecondsSinceEpoch}_${selected.length}_$fileName';
      final localPath = '${appDir.path}/$uniqueName';
      await file.copy(localPath);
      final mimeType = (lookupMimeType(file.path) ?? '').toLowerCase();

      String contentType = 'unknown';
      if (mimeType == 'image/gif') {
        // Animated GIF remains on its own legacy media path. Never treat it as a photo.
        contentType = 'GIF';
      } else if (mimeType.startsWith('image/')) {
        contentType = 'image';
      } else if (mimeType.startsWith('video/')) {
        contentType = 'video';
      } else if (mimeType.startsWith('audio/')) {
        contentType = 'audio';
      } else if (mimeType.startsWith('application/')) {
        contentType = 'file';
      }

      var durationSeconds = 0;
      if (contentType == 'video') {
        VideoPlayerController? metadataController;
        try {
          metadataController = VideoPlayerController.file(File(localPath));
          await metadataController.initialize();
          durationSeconds = metadataController.value.duration.inSeconds;
        } catch (error) {
          debugPrint('Could not read selected video duration: $error');
        } finally {
          await metadataController?.dispose();
        }
      }
      selected.add(<String, dynamic>{
        'path': localPath,
        'fileName': fileName,
        'contentType': contentType,
        'durationSeconds': durationSeconds,
      });
    }

    if (selected.isEmpty) {
      showToastMessage('No supported media was selected');
      return;
    }

    final onlyStillPhotos =
        selected.every((item) => item['contentType'] == 'image');
    final albumCapable = selected.every((item) =>
        item['contentType'] == 'image' || item['contentType'] == 'video');

    // Keep the existing caption composer for a single still photo.
    if (selected.length == 1 &&
        (onlyStillPhotos || selected.first['contentType'] == 'GIF')) {
      final localPath = selected.first['path'] as String;
      if (mounted) {
        context.push(
          Routes.captionScreen,
          extra: {
            'filePath': localPath,
            'sendCaptionMedia': _sendCaptionMedia,
          },
        );
      }
      return;
    }

    // Ordered photos and videos publish as a single mixed-media album.
    // GIF, audio and document selections keep their existing independent routes.
    if (selected.length >= 2 && albumCapable) {
      final paths = selected.map((item) => item['path'] as String).toList();
      final durations = selected.map((item) => (item['durationSeconds'] as int?) ?? 0).toList();
      await widget.sendAlbum(filePaths: paths, durationsSeconds: durations, ref: ref);
      mediaFiles.addAll(paths);
      if (mounted) setState(() {});
      return;
    }

    for (final item in selected) {
      final localPath = item['path'] as String;
      widget.sendMessage(
        ref: ref,
        contentType: item['contentType'] as String,
        fileName: item['fileName'] as String,
        filePath: localPath,
        durationSeconds: item['durationSeconds'] as int? ?? 0,
        isMusic: true,
      );
      mediaFiles.add(localPath);
    }

    if (mounted) setState(() {});
  }

  // sends an image or video with a caption
  void _sendCaptionMedia({
    required String caption,
    required String filePath,
  }) {
    final mimeType = (lookupMimeType(filePath) ?? '').toLowerCase();
    final contentType = mimeType == 'image/gif' ? 'GIF' : 'image';
    widget.sendMessage(
      ref: ref,
      contentType: contentType,
      fileName: filePath.split('/').last,
      caption: caption,
      filePath: filePath,
      isMusic: true,
    );
    setState(() {});
  }

  void sendGifsStickers(String mediaPath, String mediaType) async {
    if (widget.notAllowedToSend) return;
    try {
      // Get the app's documents directory
      final directory = await getTemporaryDirectory();
      final fileName = mediaPath.split('/').last; // Extract the file name
      final newFilePath = '${directory.path}/$fileName';
      debugPrint('New Sticker Path: $newFilePath');
      // Copy the sticker asset to the new location
      final byteData = await rootBundle.load(mediaPath); // Load the asset
      final file = File(newFilePath);
      await file.writeAsBytes(byteData.buffer.asUint8List(
        byteData.offsetInBytes,
        byteData.lengthInBytes,
      ));

      // Call the sendMessage function with the new file path
      widget.sendMessage(
        filePath: newFilePath,
        fileName: fileName,
        contentType: mediaType,
        ref: ref,
      );
    } catch (e) {
      debugPrint("Error saving or sending sticker: $e");
    }
  }

  void _onComposerLongPress() {
    if (widget.notAllowedToSend || _videoNoteRecorder.isRecording ||
        widget.audioRecorderService.isRecording || _isStartingVideoNote ||
        _isCancellingVideoNote || _isFinishingVideoNote ||
        _isPreparingVideoNoteCamera ||
        _videoNoteDraftPath != null) return;
    // Snapshot the selected mode for the whole pointer gesture.
    if (_isVideoNoteMode) {
      _activeCaptureMode = _ComposerCaptureMode.videoNote;
      unawaited(_startVideoNoteRecording());
    } else {
      _activeCaptureMode = _ComposerCaptureMode.voice;
      widget.audioRecorderService.startRecording(context);
    }
  }

  void _onLongPressUp() async {
    if (widget.notAllowedToSend ||
        _activeCaptureMode == null ||
        _isCancellingVideoNote ||
        _isFinishingVideoNote) return;

    if (_activeCaptureMode == _ComposerCaptureMode.videoNote) {
      if (_isStartingVideoNote) {
        _videoNoteFingerReleased = true;
        _dragPosition = 0;
        return;
      }
      if (_videoNoteRecorder.isLocked || !_videoNoteRecorder.isRecording) return;
      _dragPosition = 0;
      await _stopVideoNoteToDraft();
      return;
    }

    if (widget.audioRecorderService.isRecordingLocked || isCanceled) return;
    await _finishVoiceRecordingDraft();
  }

  Future<void> _finishVoiceRecordingDraft() async {
    if (!widget.audioRecorderService.isRecording) return;
    final path = await widget.audioRecorderService.stopRecording();
    if (!mounted) return;
    if (path == null || path.trim().isEmpty) {
      widget.audioRecorderService.resetRecording();
      showToastMessage('Voice recording could not be saved.');
      setState(() {});
      return;
    }

    _activeCaptureMode = null;
    final duration = widget.audioRecorderService.recordedDuration.inMilliseconds;
    if (duration < VoiceTrimService.minimumTrimMilliseconds) {
      widget.audioRecorderService.deleteRecording();
      showToastMessage('Record a slightly longer voice message.');
      setState(() {});
      return;
    }

    setState(() {
      _voiceTrimStartMilliseconds = 0;
      _voiceTrimEndMilliseconds = duration;
      _voiceDraftWaveform = <double>[];
      _isLoadingVoiceDraftWaveform = true;
      _isSendingVoiceDraft = false;
    });
    unawaited(_loadVoiceDraftWaveform(path));
  }

  Future<void> _loadVoiceDraftWaveform(String path) async {
    try {
      final waveform = await ZenoraVoiceWaveformService.extract(
        filePath: path,
        sampleCount: 64,
      );
      if (!mounted ||
          widget.audioRecorderService.recordingPath != path ||
          !widget.audioRecorderService.isRecordingCompleted) {
        return;
      }
      setState(() => _voiceDraftWaveform = waveform);
    } catch (error) {
      debugPrint('Local voice trim waveform extraction failed: $error');
      // Keep the waveform empty rather than drawing fabricated amplitudes.
    } finally {
      if (mounted &&
          widget.audioRecorderService.recordingPath == path &&
          widget.audioRecorderService.isRecordingCompleted) {
        setState(() => _isLoadingVoiceDraftWaveform = false);
      }
    }
  }

  Future<void> _sendVoiceDraft() async {
    if (_isSendingVoiceDraft || !widget.audioRecorderService.isRecordingCompleted) return;
    final sourcePath = (widget.audioRecorderService.recordingPath ?? '').trim();
    final sourceDuration = widget.audioRecorderService.recordedDuration.inMilliseconds;
    if (sourcePath.isEmpty || sourceDuration < VoiceTrimService.minimumTrimMilliseconds) {
      showToastMessage('The voice recording is no longer available.');
      return;
    }

    final start = _voiceTrimStartMilliseconds.clamp(0, sourceDuration).toInt();
    final end = _voiceTrimEndMilliseconds.clamp(start, sourceDuration).toInt();
    if (end - start < VoiceTrimService.minimumTrimMilliseconds) {
      showToastMessage('Select a longer section of the recording.');
      return;
    }

    setState(() => _isSendingVoiceDraft = true);
    String sendPath = sourcePath;
    var sendDurationMilliseconds = end - start;
    var wasTrimmed = false;
    try {
      final trimChanged = start > 20 || end < sourceDuration - 20;
      if (trimChanged) {
        final trimmed = await VoiceTrimService.trim(
          inputPath: sourcePath,
          startMilliseconds: start,
          endMilliseconds: end,
        );
        sendPath = trimmed.filePath;
        sendDurationMilliseconds = trimmed.durationMilliseconds;
        wasTrimmed = true;
      }

      final durationSeconds =
          (sendDurationMilliseconds / 1000).round().clamp(1, 86400).toInt();

      widget.audioRecorderService.resetRecording();
      widget.sendMessage(
        ref: ref,
        contentType: 'audio',
        filePath: sendPath,
        durationSeconds: durationSeconds,
      );
      widget.unreferenceMessages();

      if (wasTrimmed) {
        final original = File(sourcePath);
        if (await original.exists()) {
          try {
            await original.delete();
          } catch (_) {}
        }
      }

      if (mounted) {
        setState(() {
          _voiceTrimStartMilliseconds = 0;
          _voiceTrimEndMilliseconds = 0;
          _voiceDraftWaveform = <double>[];
          _isLoadingVoiceDraftWaveform = false;
          _isSendingVoiceDraft = false;
        });
      }
    } catch (error) {
      debugPrint('Voice trim/send preparation failed: $error');
      if (mounted) {
        setState(() => _isSendingVoiceDraft = false);
        showToastMessage('Could not prepare the trimmed voice message. The original recording is kept.');
      }
    }
  }

  void _discardVoiceDraft() {
    widget.audioRecorderService.deleteRecording();
    if (!mounted) return;
    setState(() {
      _voiceTrimStartMilliseconds = 0;
      _voiceTrimEndMilliseconds = 0;
      _voiceDraftWaveform = <double>[];
      _isLoadingVoiceDraftWaveform = false;
      _isSendingVoiceDraft = false;
    });
  }

  void _onLongPressMoveUpdate(LongPressMoveUpdateDetails details) {
    if (widget.notAllowedToSend ||
        _activeCaptureMode == null ||
        _isCancellingVideoNote ||
        _isFinishingVideoNote) return;

    final captureMode = _activeCaptureMode!;
    final isVideoNote = captureMode == _ComposerCaptureMode.videoNote;
    final isLocked = isVideoNote
        ? (_videoNoteRecorder.isLocked || _videoNoteLockRequestedWhileStarting)
        : widget.audioRecorderService.isRecordingLocked;

    // Use displacement from the original pointer-down location. A local
    // coordinate is not a movement delta and can trigger in the wrong direction.
    final Offset offsetFromOrigin = details.offsetFromOrigin;

    // Left cancels; upward movement locks.
    if (ComposerRecordingGesturePolicy.shouldCancel(
      offsetFromOrigin,
      threshold: _cancelThreshold,
    )) {
      if (isVideoNote) {
        if (_videoNoteRecorder.isRecording || _isStartingVideoNote) {
          unawaited(_cancelVideoNoteRecording());
        }
      } else {
        isCanceled = true;
        widget.audioRecorderService.cancelRecording();
        if (mounted) setState(() {});
      }
      return;
    }

    if (!isVideoNote) {
      widget.audioRecorderService
          .lockRecordingDragPositionUpdate(offsetFromOrigin.dy);
    }

    if (!isLocked &&
        ComposerRecordingGesturePolicy.shouldLock(
          offsetFromOrigin,
          threshold: _lockThreshold,
        )) {
      if (isVideoNote) {
        if (_videoNoteRecorder.isRecording) {
          _videoNoteRecorder.lockRecording();
        } else if (_isStartingVideoNote) {
          _videoNoteLockRequestedWhileStarting = true;
        }
        setState(() {
          _isVideoNoteLocked = true;
          _dragPosition = 0;
        });
        _syncVideoNoteOverlayState();
      } else {
        widget.audioRecorderService.lockRecording();
        setState(() => _dragPosition = 0);
      }
      return;
    }

    if (!isLocked) {
      setState(() => _dragPosition =
          offsetFromOrigin.dx.clamp(-_cancelThreshold, 0.0).toDouble());
      if (isVideoNote) _syncVideoNoteOverlayState();
    }
  }

  void _onSend() {
    if (widget.notAllowedToSend) return;

    if (widget.audioRecorderService.isRecordingCompleted) {
      unawaited(_sendVoiceDraft());
      return;
    }

    widget.isEditing
        ? widget.editMessage()
        : widget.sendMessage(ref: ref, contentType: 'text');
    widget.unreferenceMessages();
  }

  @override
  Widget build(BuildContext context) {
    final isVoiceTrimActive = widget.audioRecorderService.isRecordingCompleted &&
        (widget.audioRecorderService.recordingPath ?? '').trim().isNotEmpty;
    final isVideoNoteDraftActive = (_videoNoteDraftPath ?? '').trim().isNotEmpty;
    final isVideoNoteCaptureActive = _isVideoNoteCaptureActive;
    final isVoiceRecordingActive = widget.audioRecorderService.isRecording ||
        widget.audioRecorderService.isRecordingLocked;
    final isAnyCaptureActive = isVideoNoteCaptureActive || isVoiceRecordingActive;
    final isCaptureLocked = isVideoNoteCaptureActive
        ? _videoNoteRecorder.isLocked
        : widget.audioRecorderService.isRecordingLocked;
    final isCapturePaused = isVideoNoteCaptureActive
        ? _videoNoteRecorder.isPaused
        : widget.audioRecorderService.isRecordingPaused;
    final captureElapsedText = formatTime(
      isVideoNoteCaptureActive ? _videoNoteElapsedSeconds : elapsedTime,
    );
    debugPrint('this is in the input field widget: ${widget.controller.text}');

    // Keep the draft preview/trim editor completely outside the colored
    // composer surface. The trim capsule paints only its own controls.
    if (isVideoNoteDraftActive) {
      return VideoNoteTrimEditor(
        filePath: _videoNoteDraftPath!,
        durationMilliseconds: _videoNoteDraftDurationMilliseconds,
        framePaths: _videoNoteDraftFrames,
        startMilliseconds: _videoNoteTrimStartMilliseconds,
        endMilliseconds: _videoNoteTrimEndMilliseconds,
        onRangeChanged: (start, end) {
          if (!mounted) return;
          setState(() {
            _videoNoteTrimStartMilliseconds = start;
            _videoNoteTrimEndMilliseconds = end;
          });
        },
        onDiscard: () => unawaited(_discardVideoNoteDraft()),
        onSend: () => unawaited(_sendVideoNoteDraft()),
        isPreparingFrames: _isPreparingVideoNoteFrames,
        isSending: _isSendingVideoNoteDraft,
      );
    }

    // Keep this capture button mounted in the same Row slot for idle,
    // voice-recording and video-note-recording states. Only the Expanded
    // content changes; the recognizer that owns the active pointer does not.
    final bool shouldShowCaptureButton =
        !widget.audioRecorderService.isRecordingCompleted &&
        (isAnyCaptureActive ||
            (widget.controller.text.isEmpty && isTextEmpty));

    final Widget composerSurface = Container(
      key: const ValueKey<String>('persistent-recording-composer-surface'),
      padding: EdgeInsets.symmetric(
        horizontal: widget.audioRecorderService.isRecordingCompleted ? 0 : 10,
        vertical: 0,
      ),
      color: Palette.trinary,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isVoiceTrimActive)
            VoiceTrimEditor(
              filePath: widget.audioRecorderService.recordingPath!,
              waveform: _voiceDraftWaveform,
              waveformLoading: _isLoadingVoiceDraftWaveform,
              durationMilliseconds: widget.audioRecorderService.recordedDuration.inMilliseconds,
              startMilliseconds: _voiceTrimStartMilliseconds,
              endMilliseconds: _voiceTrimEndMilliseconds,
              onRangeChanged: (range) {
                if (!mounted) return;
                setState(() {
                  final duration = widget.audioRecorderService.recordedDuration.inMilliseconds;
                  _voiceTrimStartMilliseconds =
                      range.start.round().clamp(0, duration).toInt();
                  _voiceTrimEndMilliseconds =
                      range.end.round().clamp(_voiceTrimStartMilliseconds, duration).toInt();
                });
              },
              onDiscard: _discardVoiceDraft,
              onSend: () => unawaited(_sendVoiceDraft()),
              isSending: _isSendingVoiceDraft,
            ),
          if (!isVoiceTrimActive)
            Row(
              key: const ValueKey<String>('persistent-composer-capture-row'),
              children: [
                Expanded(
                  child: isAnyCaptureActive
                      ? ComposerRecordingControls(
                          elapsedText: captureElapsedText,
                          isLocked: isCaptureLocked,
                          isPaused: isCapturePaused,
                          dragPosition: _dragPosition,
                          onCancel: isVideoNoteCaptureActive
                              ? () => unawaited(_cancelVideoNoteRecording())
                              : () {
                                  widget.audioRecorderService.cancelRecording();
                                  if (mounted) setState(() {});
                                },
                          onPauseToggle: isVideoNoteCaptureActive
                              ? () => unawaited(_toggleVideoNotePause())
                              : () {
                                  widget.audioRecorderService.pauseRecording();
                                  if (mounted) setState(() {});
                                },
                          onFinish: isVideoNoteCaptureActive
                              ? () => unawaited(_stopVideoNoteToDraft())
                              : () => unawaited(_finishVoiceRecordingDraft()),
                        )
                      : Row(
                          children: [
                            isCanceled
                                ? LottieViewer(
                                    path: "assets/json/chat_audio_record_delete_3.json",
                                    width: 20,
                                    height: 20,
                                    onCompleted: () {
                                      isCanceled = false;
                                      setState(() {});
                                    },
                                  )
                                : LottieViewer(
                                    lottieKey: GlobalKeyCategoryManager.addKey(
                                      'emojiPickerToggle',
                                    ),
                                    path: "assets/json/sticker_to_keyboard.json",
                                    width: 30,
                                    height: 30,
                                    isIcon: true,
                                    onTap: () {
                                      if (widget.notAllowedToSend) return;
                                      _emojiShowing = !_emojiShowing;
                                      if (_emojiShowing) {
                                        FocusScope.of(context).unfocus();
                                      } else {
                                        FocusScope.of(context)
                                            .requestFocus(_textFieldFocusNode);
                                      }
                                      setState(() {});
                                    },
                                  ),
                            Expanded(
                              child: TextField(
                                focusNode: _textFieldFocusNode,
                                controller: widget.controller,
                                enabled: widget.notAllowedToSend == false,
                                decoration: InputDecoration(
                                  hintText: widget.notAllowedToSend
                                      ? 'Text not Allowed'
                                      : 'Message',
                                  hintStyle: const TextStyle(
                                    fontSize: 18,
                                    color: Palette.accentText,
                                    fontWeight: FontWeight.w400,
                                  ),
                                  border: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  prefixIcon: widget.notAllowedToSend
                                      ? const Icon(
                                          Icons.lock,
                                          color: Palette.accentText,
                                        )
                                      : null,
                                ),
                                cursorColor: Palette.accent,
                                onTap: () {
                                  if (widget.notAllowedToSend) return;
                                  setState(() => _emojiShowing = false);
                                },
                                onChanged: (text) {
                                  if (isTextEmpty ^ text.isEmpty) {
                                    setState(() {
                                      isTextEmpty = text.isEmpty;
                                    });
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                ),
                Visibility(
                  visible: !isAnyCaptureActive &&
                      widget.controller.text.isEmpty &&
                      isTextEmpty &&
                      !widget.audioRecorderService.isRecordingCompleted,
                  maintainState: true,
                  maintainAnimation: true,
                  child: IconButton(
                    key: MessageKeys.messageAttachmentButton,
                    icon: const Icon(Icons.attach_file_rounded),
                    color: Palette.accentText,
                    onPressed: () {
                      if (widget.notAllowedToSend) return;
                      _loadMediaFiles();
                    },
                  ),
                ),
                Visibility(
                  visible: shouldShowCaptureButton,
                  maintainState: true,
                  maintainAnimation: true,
                  child: VideoNoteModeToggle(
                    key: const ValueKey<String>('persistent-composer-capture-toggle'),
                    isVideoNoteMode: _isVideoNoteMode,
                    isStarting: _isStartingVideoNote || _isPreparingVideoNoteCamera,
                    onToggleMode: _toggleVideoNoteMode,
                    onLongPress: _onComposerLongPress,
                    onLongPressUp: _onLongPressUp,
                    onLongPressMoveUpdate: _onLongPressMoveUpdate,
                  ),
                ),
                Visibility(
                  visible: !isAnyCaptureActive &&
                      !widget.audioRecorderService.isRecordingCompleted &&
                      (widget.controller.text.isNotEmpty || !isTextEmpty),
                  maintainState: true,
                  maintainAnimation: true,
                  child: IconButton(
                    key: MessageKeys.messageSendButton,
                    padding: const EdgeInsets.only(left: 10),
                    iconSize: 28,
                    icon: widget.isEditing
                        ? const Icon(Icons.check_circle)
                        : const Icon(Icons.send),
                    color: Palette.accent,
                    onPressed: _onSend,
                  ),
                ),
              ],
            ),
          if (!isVoiceTrimActive)
            EmojiPickerWidget(
              textEditingController: widget.controller,
              emojiShowing: _emojiShowing,
              onSelectedMedia: sendGifsStickers,
              onStickerSelected: (stickerName) async {
                if (widget.notAllowedToSend || widget.isEditing) return false;
                return widget.onSendSticker(stickerName);
              },
              onGifSelected: (uploadId) async {
                if (widget.notAllowedToSend || widget.isEditing) return false;
                return widget.onSendGif(uploadId);
              },
            ),
        ],
      ),
    );

    // Keep the preview-layout and controls layers mounted for every composer
    // state. Before capture, the preview slot is zero-sized and invisible.
    // Once capture starts, the same controls subtree remains beside the camera.
    return VideoNoteFloatingPreviewLayout(
      preview: isVideoNoteCaptureActive
          ? _buildVideoNoteCameraPreview()
          : const SizedBox.shrink(),
      controls: composerSurface,
    );
  }
}
