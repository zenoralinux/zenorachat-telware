import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mime/mime.dart';
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:telware_cross_platform/core/constants/constant.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'dart:async';
import 'dart:io';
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
import 'package:telware_cross_platform/features/chat/utils/composer_text_policy.dart';
import 'package:telware_cross_platform/features/chat/view/widget/attachment_gallery_sheet.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_chat_glass_surface.dart';

enum _ComposerCaptureMode { voice, videoNote }

class BottomInputBarWidget extends ConsumerStatefulWidget {
  final TextEditingController controller; // Accept controller as a parameter
  final bool isEditing;
  final bool notAllowedToSend;
  final String? chatID;
  final Future<bool> Function(String stickerName) onSendSticker;
  final Future<bool> Function(GifItem gif) onSendGif;
  final Future<bool> Function({
    required String filePath,
    required String fileName,
    required int durationSeconds,
    required WidgetRef ref,
    String? caption,
  })? onSendVideoAsGif;
  final void Function() unreferenceMessages;
  final Future<void> Function() editMessage;
  final Future<void> Function({
    required String contentType,
    required WidgetRef ref,
    String? fileName,
    String? caption,
    String? filePath,
    bool? getRecordingPath,
    bool isMusic,
    bool? clearReplyAfterSend,
    int? durationSeconds,
    String? thumbnailPath,
    String? title,
    String? artist,
    String? album,
    String? mime,
    int? sizeBytes,
    String? artworkPath,
  }) sendMessage;
  final Future<void> Function({
    required List<String> filePaths,
    required List<int> durationsSeconds,
    required WidgetRef ref,
    String? caption,
  }) sendAlbum;
  final AudioRecorderService audioRecorderService;
  final ComposerRecordingOverlayController recordingOverlayController;
  final ValueChanged<double>? onComposerPanelHeightChanged;

  const BottomInputBarWidget({
    super.key,
    this.chatID,
    required this.sendMessage,
    required this.sendAlbum,
    required this.controller,
    required this.onSendSticker,
    required this.onSendGif,
    this.onSendVideoAsGif,
    required this.unreferenceMessages,
    required this.editMessage,
    required this.audioRecorderService,
    required this.recordingOverlayController,
    required this.isEditing,
    required this.notAllowedToSend,
    this.onComposerPanelHeightChanged,
  });

  @override
  ConsumerState<BottomInputBarWidget> createState() =>
      BottomInputBarWidgetState();
}

class BottomInputBarWidgetState extends ConsumerState<BottomInputBarWidget> {
  bool isTextEmpty = true;
  bool _isSendingText = false;
  bool get _hasSendableText => hasSendableComposerText(widget.controller.text);
  int elapsedTime = 0; // Track the elapsed time in seconds
  double _dragPosition = 0;
  final double _cancelThreshold = 100.0; // Drag threshold for complete fade
  final double _lockThreshold = 100.0; // Drag threshold for lock recording
  bool isCanceled = false;
  Timer? _timer;
  final FocusNode _textFieldFocusNode = FocusNode();
  bool _emojiShowing = false;
  bool _isSwitchingToKeyboard = false;
  int _selectedEmojiPanelIndex = 0;
  double _lastKeyboardHeight = 280;
  double _pendingKeyboardHeight = 280;
  double _previousKeyboardInset = 0;
  Orientation? _keyboardOrientation;
  final VideoNoteRecordingService _videoNoteRecorder =
      VideoNoteRecordingService();
  bool _isVideoNoteMode = false;
  bool _isVideoNoteLocked = false;
  bool _isStartingVideoNote = false;
  bool _isCancellingVideoNote = false;
  bool _isStoppingVideoNote = false;
  bool _isPreparingVideoNoteCamera = false;
  bool _isSwitchingVideoNoteCamera = false;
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
  int _videoNoteFramesGeneration = 0;
  bool _isSendingVideoNoteDraft = false;

  bool get _isVideoNoteCaptureActive =>
      _isStartingVideoNote || _videoNoteRecorder.isRecording;

  void _syncVideoNoteOverlayState() {
    widget.recordingOverlayController.updateVideoNote(
      isRecording: _videoNoteRecorder.isRecording,
      isLocked: _isVideoNoteLocked,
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
        _isStartingVideoNote || _isCancellingVideoNote ||
        _isStoppingVideoNote || _isPreparingVideoNoteCamera ||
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
    if (_activeCaptureMode != _ComposerCaptureMode.videoNote ||
        widget.notAllowedToSend ||
        _videoNoteRecorder.isRecording ||
        _isStartingVideoNote ||
        _isCancellingVideoNote ||
        _isStoppingVideoNote) {
      return;
    }
    _videoNoteFingerReleased = false;
    _videoNoteCancelledWhileStarting = false;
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
        if (mounted) {
          setState(() {
            _isStartingVideoNote = false;
            _isCancellingVideoNote = false;
            _isVideoNoteLocked = false;
            _dragPosition = 0;
            _activeCaptureMode = null;
          });
        }
        widget.recordingOverlayController.clearVideoNote();
        return;
      }
      // An overlay finish can arrive after the platform starts recording but
      // before this async start method resumes. In that case Stop is already
      // queued; do not install a fresh timer or overwrite its transition.
      if (_isStoppingVideoNote) {
        if (mounted) setState(() => _isStartingVideoNote = false);
        return;
      }
      setState(() {
        _isStartingVideoNote = false;
        _videoNoteElapsedSeconds = 0;
        _dragPosition = 0;
      });
      _syncVideoNoteOverlayState();
      _videoNoteTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_videoNoteRecorder.isRecording) return;
        setState(() {
          _videoNoteElapsedSeconds = _videoNoteRecorder.elapsed.inSeconds;
        });
        if (_videoNoteRecorder.elapsed >= const Duration(seconds: 59)) {
          unawaited(_stopVideoNoteToDraft());
        }
      });
      // Camera initialization can take longer than the platform long-press
      // callback. Honour a finger release that happened while it initialized.
      // An upward lock gesture remains valid even when it happened while the
      // camera was still starting.
      if (_videoNoteFingerReleased && !_isVideoNoteLocked) {
        unawaited(_stopVideoNoteToDraft());
      }
    } catch (error) {
      if (mounted) {
        widget.recordingOverlayController.clearVideoNote();
        setState(() {
          _isStartingVideoNote = false;
          _isCancellingVideoNote = false;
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
    if (_isStoppingVideoNote ||
        _isCancellingVideoNote ||
        !_videoNoteRecorder.isRecording) {
      return;
    }

    // Latch before the first await so pointer-up, overlay finish and the
    // recording time limit cannot stop the same CameraController twice.
    _isStoppingVideoNote = true;
    _videoNoteTimer?.cancel();
    _videoNoteTimer = null;
    try {
      final result = await _videoNoteRecorder.stopRecording();
      widget.recordingOverlayController.clearVideoNote();
      if (result == null || result.filePath.isEmpty) {
        throw StateError('The recorded video note is empty.');
      }
      if (result.durationMilliseconds <
          VideoNoteTrimService.minimumTrimMilliseconds) {
        final file = File(result.filePath);
        if (await file.exists()) await file.delete();
        await _videoNoteRecorder.dispose();
        if (mounted) {
          setState(() {
            _activeCaptureMode = null;
            _isVideoNoteMode = false;
            _isVideoNoteLocked = false;
            _dragPosition = 0;
          });
          showToastMessage('Record a slightly longer video message.');
        }
        return;
      }

      if (!mounted) return;
      final framesGeneration = ++_videoNoteFramesGeneration;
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
      });
      await _videoNoteRecorder.dispose();

      try {
        final frames = await VideoNoteTrimService.extractFrames(
          filePath: result.filePath,
          durationMilliseconds: result.durationMilliseconds,
          count: 12,
        );
        if (mounted &&
            _videoNoteDraftPath == result.filePath &&
            _videoNoteFramesGeneration == framesGeneration) {
          setState(() {
            _videoNoteDraftFrames = frames;
            _isPreparingVideoNoteFrames = false;
          });
        } else {
          await _deleteVideoNoteFrameFiles(frames);
        }
      } catch (error) {
        debugPrint('Video Note filmstrip extraction failed: $error');
      } finally {
        if (mounted &&
            _videoNoteDraftPath == result.filePath &&
            _videoNoteFramesGeneration == framesGeneration) {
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
        });
      }
      await _videoNoteRecorder.dispose();
    } finally {
      _isStoppingVideoNote = false;
    }
  }

  Future<void> _deleteVideoNoteFrameFiles(List<String> framePaths) async {
    for (final framePath in framePaths) {
      final frame = File(framePath);
      if (await frame.exists()) {
        try {
          await frame.delete();
        } catch (_) {}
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
      await widget.sendMessage(
        ref: ref,
        contentType: 'video_note',
        filePath: sendPath,
        fileName: sendPath.split('/').last,
        durationSeconds: (durationMs / 1000).round().clamp(1, 60).toInt(),
        thumbnailPath: thumbnailPath,
      );
      if (!mounted) return;
      _videoNoteFramesGeneration++;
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
    // Invalidate any native frame extraction still running for this draft.
    // Its eventual result is deleted instead of being attached to a new draft.
    _videoNoteFramesGeneration++;
    final path = _videoNoteDraftPath;
    final frames = List<String>.from(_videoNoteDraftFrames);
    if (path != null && path.isNotEmpty) {
      final file = File(path);
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
    }
    await _deleteVideoNoteFrameFiles(frames);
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
    if (_isCancellingVideoNote || _isStoppingVideoNote) return;

    // A long-press can keep emitting move callbacks after crossing the cancel
    // threshold. Set this latch synchronously to make cancellation idempotent.
    _isCancellingVideoNote = true;
    if (_isStartingVideoNote) {
      _videoNoteCancelledWhileStarting = true;
      _videoNoteFingerReleased = true;
      widget.recordingOverlayController.clearVideoNote();
      if (mounted) {
        setState(() {
          _activeCaptureMode = null;
          _dragPosition = 0;
        });
      }
      return;
    }

    _videoNoteTimer?.cancel();
    _videoNoteTimer = null;
    try {
      await _videoNoteRecorder.cancelRecording();
    } catch (error) {
      if (mounted) showToastMessage('Could not cancel Video Note: $error');
    } finally {
      widget.recordingOverlayController.clearVideoNote();
      if (mounted) {
        setState(() {
          _isCancellingVideoNote = false;
          _isVideoNoteLocked = false;
          _videoNoteElapsedSeconds = 0;
          _dragPosition = 0;
          _activeCaptureMode = null;
        });
      } else {
        _isCancellingVideoNote = false;
      }
    }
  }

  Future<void> _toggleVideoNotePause() async {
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
      if (mounted) setState(() => _isSwitchingVideoNoteCamera = false);
    }
  }

  Widget _buildVideoNoteCameraPreview() {
    final progress = (_videoNoteRecorder.elapsed.inMilliseconds / 59500)
        .clamp(0.0, 1.0)
        .toDouble();
    return VideoNoteCameraPreview(
      // Detach the old CameraController while switchCamera disposes it and
      // initializes the next lens; this prevents CameraPreview from retaining
      // a controller that is in the middle of disposal.
      controller: _isSwitchingVideoNoteCamera
          ? null
          : _videoNoteRecorder.controller,
      progress: progress,
      isStarting: _isStartingVideoNote ||
          _isPreparingVideoNoteCamera ||
          _isSwitchingVideoNoteCamera,
      canSwitchCamera: _videoNoteRecorder.canSwitchCamera,
      isSwitchingCamera: _isSwitchingVideoNoteCamera,
      onSwitchCamera: () => unawaited(_switchVideoNoteCamera()),
    );
  }

  void _onComposerControllerChanged() {
    final nextIsEmpty = !_hasSendableText;
    if (nextIsEmpty == isTextEmpty) return;
    if (!mounted) {
      isTextEmpty = nextIsEmpty;
      return;
    }
    setState(() => isTextEmpty = nextIsEmpty);
  }

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onComposerControllerChanged);
    _attachVideoNoteOverlayCallback();
    startTimer();
    isTextEmpty = !_hasSendableText;
  }

  @override
  void didUpdateWidget(BottomInputBarWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onComposerControllerChanged);
      widget.controller.addListener(_onComposerControllerChanged);
      isTextEmpty = !_hasSendableText;
    }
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
    widget.controller.removeListener(_onComposerControllerChanged);
    _textFieldFocusNode.dispose();
    widget.recordingOverlayController.onVideoNoteFinish = null;
    widget.recordingOverlayController.clearVideoNote();
    unawaited(_videoNoteRecorder.dispose());
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final orientation = MediaQuery.orientationOf(context);
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    if (_keyboardOrientation != null && _keyboardOrientation != orientation) {
      _lastKeyboardHeight = 280;
      _previousKeyboardInset = 0;
    }
    _keyboardOrientation = orientation;

    // Retain the largest settled IME measurement while it closes. On a
    // subsequent open, the increasing inset records the new device/rotation
    // keyboard height without shrinking the replacement panel mid-transition.
    if (!_emojiShowing &&
        !_isSwitchingToKeyboard &&
        keyboardInset > 80 &&
        keyboardInset > _previousKeyboardInset) {
      _lastKeyboardHeight = keyboardInset;
    }
    _previousKeyboardInset = keyboardInset;

    if (_emojiShowing &&
        _isSwitchingToKeyboard &&
        keyboardInset >= (_pendingKeyboardHeight * 0.92)) {
      _emojiShowing = false;
      _isSwitchingToKeyboard = false;
      _lastKeyboardHeight = keyboardInset;
      _notifyComposerPanelHeight(0, afterFrame: true);
    }
  }

  void _notifyComposerPanelHeight(double height, {bool afterFrame = false}) {
    final callback = widget.onComposerPanelHeightChanged;
    if (callback == null) return;
    if (afterFrame) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) callback(height);
      });
    } else {
      callback(height);
    }
  }

  void _toggleEmojiPanel() {
    if (widget.notAllowedToSend) return;
    if (_emojiShowing) {
      _requestKeyboardFromPanel();
      return;
    }

    setState(() {
      _emojiShowing = true;
      _isSwitchingToKeyboard = false;
    });
    _notifyComposerPanelHeight(_lastKeyboardHeight);
    _textFieldFocusNode.unfocus();
  }

  void _requestKeyboardFromPanel() {
    if (!_emojiShowing || _isSwitchingToKeyboard || widget.notAllowedToSend) {
      return;
    }
    _pendingKeyboardHeight = _lastKeyboardHeight.clamp(200.0, 460.0).toDouble();
    setState(() => _isSwitchingToKeyboard = true);
    // Keep the panel's keyboard-sized slot in place until the system IME has
    // actually occupied it. This prevents a one-frame collapse of the chat.
    _textFieldFocusNode.requestFocus();
  }

  IconData get _composerButtonIcon {
    if (_emojiShowing) return Icons.keyboard_outlined;
    final index = _selectedEmojiPanelIndex.clamp(0, 2).toInt();
    return EmojiPickerTab.values[index].composerIcon;
  }

  String get _composerButtonTooltip {
    if (_emojiShowing) return 'Show keyboard';
    final index = _selectedEmojiPanelIndex.clamp(0, 2).toInt();
    return 'Open ${EmojiPickerTab.values[index].composerLabel}';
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
    if (widget.notAllowedToSend ||
        _isVideoNoteCaptureActive ||
        _isPreparingVideoNoteCamera ||
        widget.audioRecorderService.isRecording) {
      return;
    }

    _textFieldFocusNode.unfocus();
    final restoreVideoNoteCamera = _isVideoNoteMode &&
        (_videoNoteRecorder.controller?.value.isInitialized ?? false);
    if (restoreVideoNoteCamera) {
      await _videoNoteRecorder.dispose();
    }

    AttachmentGalleryResult? result;
    try {
      result = await showZenoraAttachmentGallery(context);
    } finally {
      if (restoreVideoNoteCamera && mounted && _isVideoNoteMode) {
        try {
          await _videoNoteRecorder.initialize();
        } catch (error) {
          debugPrint('Could not restore Video Note camera after Gallery: $error');
        }
      }
    }
    if (!mounted ||
        result == null ||
        (result.assets.isEmpty && result.capturedMedia.isEmpty && result.localFiles.isEmpty)) {
      return;
    }

    const int maxFiles = MAX_SELECTED_FILES;
    const int maxSizeInBytes = MAX_FILE_SIZE;
    final Directory appDir = await getTemporaryDirectory();
    final selected = <Map<String, dynamic>>[];

    for (final asset in result.assets.take(maxFiles)) {
      try {
        final sourceFile = await asset.loadFile(isOrigin: true);
        if (sourceFile == null || !await sourceFile.exists()) continue;

        final size = await sourceFile.length();
        if (size <= 0) continue;
        if (size > maxSizeInBytes) {
          showToastMessage(
            'File size exceeds the limit of ${(maxSizeInBytes / 1024 / 1024).toStringAsFixed(0)} MB',
          );
          continue;
        }

        final rawName = (asset.title ?? '').trim();
        final fileName = rawName.isNotEmpty
            ? rawName
            : sourceFile.path.split('/').last;
        final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
        final uniqueName =
            '${DateTime.now().microsecondsSinceEpoch}_${selected.length}_$safeName';
        final localPath = '${appDir.path}/$uniqueName';
        await sourceFile.copy(localPath);

        final mimeType =
            (asset.mimeType ?? lookupMimeType(localPath) ?? '').toLowerCase();
        final String contentType;
        if (asset.type == AssetType.video) {
          contentType = 'video';
        } else if (mimeType == 'image/gif') {
          contentType = 'GIF';
        } else if (asset.type == AssetType.image) {
          contentType = 'image';
        } else {
          await File(localPath).delete();
          continue;
        }

        selected.add(<String, dynamic>{
          'path': localPath,
          'fileName': fileName,
          'contentType': contentType,
          'durationSeconds': asset.type == AssetType.video ? asset.duration : 0,
        });
      } catch (error) {
        debugPrint('Could not prepare selected gallery item: $error');
      }
    }

    final remainingSlots = (maxFiles - selected.length).clamp(0, maxFiles).toInt();
    for (final capture in result.capturedMedia.take(remainingSlots)) {
      try {
        final sourceFile = File(capture.path);
        if (!await sourceFile.exists()) continue;
        final size = await sourceFile.length();
        if (size <= 0) continue;
        if (size > maxSizeInBytes) {
          showToastMessage(
            'File size exceeds the limit of ${(maxSizeInBytes / 1024 / 1024).toStringAsFixed(0)} MB',
          );
          try {
            await sourceFile.delete();
          } catch (_) {}
          continue;
        }

        final safeName = capture.fileName.replaceAll(
          RegExp(r'[^A-Za-z0-9._-]'),
          '_',
        );
        final uniqueName =
            '${DateTime.now().microsecondsSinceEpoch}_${selected.length}_$safeName';
        final localPath = '${appDir.path}/$uniqueName';
        await sourceFile.copy(localPath);
        try {
          await sourceFile.delete();
        } catch (_) {}

        selected.add(<String, dynamic>{
          'path': localPath,
          'fileName': capture.fileName,
          'contentType': capture.contentType,
          'durationSeconds': capture.durationSeconds,
        });
      } catch (error) {
        debugPrint('Could not prepare captured gallery media: $error');
      }
    }

    final remainingLocalSlots =
        (maxFiles - selected.length).clamp(0, maxFiles).toInt();
    for (final local in result.localFiles.take(remainingLocalSlots)) {
      try {
        final file = File(local.path);
        if (!await file.exists()) continue;
        final size = await file.length();
        if (size <= 0) continue;
        if (size > maxSizeInBytes) {
          showToastMessage(
            'File size exceeds the limit of ${(maxSizeInBytes / 1024 / 1024).toStringAsFixed(0)} MB',
          );
          continue;
        }
        selected.add(<String, dynamic>{
          'path': local.path,
          'fileName': local.fileName,
          'contentType': local.isMusic ? 'audio' : 'file',
          'durationSeconds': local.durationSeconds,
          'isMusic': local.isMusic,
          'title': local.title,
          'artist': local.artist,
          'album': local.album,
          'mime': local.mime,
          'sizeBytes': local.sizeBytes,
          'artworkPath': local.artworkPath,
        });
      } catch (error) {
        debugPrint('Could not prepare selected local attachment: $error');
      }
    }

    if (selected.isEmpty) {
      showToastMessage('No supported media could be prepared');
      return;
    }

    if (result.sendAsGif) {
      if (selected.length != 1 || selected.single['contentType'] != 'video') {
        showToastMessage('Send as GIF requires exactly one video.');
        return;
      }
      final sourcePath = selected.single['path'] as String;
      final sourceName = selected.single['fileName'] as String;
      final durationSeconds =
          selected.single['durationSeconds'] as int? ?? 0;
      final tempDirectory = await getTemporaryDirectory();
      final outputPath =
          '${tempDirectory.path}/zenora_gif_${DateTime.now().microsecondsSinceEpoch}.mp4';
      try {
        await const MethodChannel('zenora_video/trim').invokeMethod<String>(
          'prepareGifVideo',
          <String, dynamic>{
            'inputPath': sourcePath,
            'outputPath': outputPath,
          },
        );
        final output = File(outputPath);
        if (!await output.exists() || await output.length() <= 0) {
          throw StateError('The silent MP4 conversion produced an empty file.');
        }
        final baseName = sourceName.contains('.')
            ? sourceName.substring(0, sourceName.lastIndexOf('.'))
            : sourceName;
        final sent = await widget.onSendVideoAsGif?.call(
          filePath: outputPath,
          fileName: '${baseName.isEmpty ? 'animation' : baseName}.mp4',
          durationSeconds: durationSeconds,
          ref: ref,
          caption: result.caption,
        );
        if (sent != true) {
          showToastMessage('Failed to send GIF');
          return;
        }
        if (mounted) setState(() {});
      } catch (error) {
        debugPrint('Gallery video-to-GIF conversion failed: $error');
        showToastMessage('Could not prepare this video as a GIF.');
      } finally {
        final output = File(outputPath);
        if (await output.exists()) {
          try { await output.delete(); } catch (_) {}
        }
      }
      return;
    }

    final albumCapable = selected.every((item) =>
        item['contentType'] == 'image' || item['contentType'] == 'video');

    if (!result.sendAsFile &&
        !result.sendWithoutGrouping &&
        selected.length >= 2 &&
        albumCapable) {
      final paths = selected.map((item) => item['path'] as String).toList();
      final durations = selected
          .map((item) => (item['durationSeconds'] as int?) ?? 0)
          .toList();
      await widget.sendAlbum(
        filePaths: paths,
        durationsSeconds: durations,
        ref: ref,
        caption: result.caption,
      );
      mediaFiles.addAll(paths);
      if (mounted) setState(() {});
      return;
    }

    // The API limits each account to four active chunk-upload sessions.
    // Keep a single bounded queue for gallery files so a large multi-select
    // cannot open one session per item and trigger HTTP 429 responses.
    // Two concurrent transfers leave room for other in-app uploads.
    const maxConcurrentTransfers = 2;
    for (var start = 0; start < selected.length; start += maxConcurrentTransfers) {
      final end = (start + maxConcurrentTransfers).clamp(0, selected.length);
      final sendTasks = <Future<void>>[];
      for (var index = start; index < end; index++) {
        final item = selected[index];
        sendTasks.add(widget.sendMessage(
          ref: ref,
          contentType: result.sendAsFile
              ? 'file'
              : item['contentType'] as String,
          fileName: item['fileName'] as String,
          filePath: item['path'] as String,
          caption: index == 0 ? result.caption : null,
          durationSeconds: item['durationSeconds'] as int? ?? 0,
          isMusic: result.sendAsFile ? false : ((item['isMusic'] as bool?) ?? false),
          title: item['title'] as String?,
          artist: item['artist'] as String?,
          album: item['album'] as String?,
          mime: item['mime'] as String?,
          sizeBytes: item['sizeBytes'] as int?,
          artworkPath: item['artworkPath'] as String?,
          clearReplyAfterSend: false,
        ));
        mediaFiles.add(item['path'] as String);
      }
      // Wait for this batch to release its upload sessions before opening
      // the next pair. Each message still owns its own progress/cancel state.
      await Future.wait<void>(sendTasks);
    }

    widget.unreferenceMessages();
    if (mounted) setState(() {});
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
      await widget.sendMessage(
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
        _isStoppingVideoNote) {
      return;
    }

    if (_activeCaptureMode == _ComposerCaptureMode.videoNote) {
      if (_isStartingVideoNote) {
        _videoNoteFingerReleased = true;
        _dragPosition = 0;
        return;
      }
      if (_isVideoNoteLocked || !_videoNoteRecorder.isRecording) return;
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
      await widget.sendMessage(
        ref: ref,
        contentType: 'audio',
        filePath: sendPath,
        durationSeconds: durationSeconds,
      );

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
        _isStoppingVideoNote) {
      return;
    }

    final captureMode = _activeCaptureMode!;
    final isVideoNote = captureMode == _ComposerCaptureMode.videoNote;
    final isLocked = isVideoNote
        ? _isVideoNoteLocked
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

  Future<void> _onSend() async {
    if (widget.notAllowedToSend || _isSendingText) return;

    // Voice drafts use their own trim/send transaction and do not depend on
    // the text field containing sendable text.
    if (widget.audioRecorderService.isRecordingCompleted) {
      unawaited(_sendVoiceDraft());
      return;
    }
    if (!_hasSendableText) return;

    setState(() => _isSendingText = true);
    try {
      if (widget.isEditing) {
        await widget.editMessage();
      } else {
        await widget.sendMessage(ref: ref, contentType: 'text');
      }
    } catch (error, stackTrace) {
      debugPrint('[Zenora composer] text submission failed: $error\n$stackTrace');
      showToastMessage('Could not send message. Please try again.');
    } finally {
      if (mounted) setState(() => _isSendingText = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeColors = ZenoraThemeColors.of(context);
    final isVoiceTrimActive = widget.audioRecorderService.isRecordingCompleted &&
        (widget.audioRecorderService.recordingPath ?? '').trim().isNotEmpty;
    final isVideoNoteDraftActive = (_videoNoteDraftPath ?? '').trim().isNotEmpty;
    final isVideoNoteCaptureActive = _isVideoNoteCaptureActive;
    final isVoiceRecordingActive = widget.audioRecorderService.isRecording ||
        widget.audioRecorderService.isRecordingLocked;
    final isAnyCaptureActive = isVideoNoteCaptureActive || isVoiceRecordingActive;
    final isCaptureLocked = isVideoNoteCaptureActive
        ? _isVideoNoteLocked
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
        // Filmstrip extraction is optional draft decoration, not a send
        // operation. Keep discard, trim and send controls responsive while
        // native frame extraction runs or fails.
        isSending: _isSendingVideoNoteDraft,
      );
    }

    // Keep this capture button mounted in the same Row slot for idle,
    // voice-recording and video-note-recording states. Only the Expanded
    // content changes; the recognizer that owns the active pointer does not.
    final bool shouldShowCaptureButton =
        !widget.audioRecorderService.isRecordingCompleted &&
        (isAnyCaptureActive || !_hasSendableText);

    final Widget composerSurface = AnimatedSize(
      duration: MediaQuery.of(context).disableAnimations
          ? Duration.zero
          : const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      alignment: Alignment.bottomCenter,
      child: Container(
      key: const ValueKey<String>('persistent-recording-composer-surface'),
      padding: EdgeInsets.symmetric(
        horizontal: widget.audioRecorderService.isRecordingCompleted ? 0 : 12,
        vertical: 6,
      ),
      color: Colors.transparent,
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
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: ZenoraChatGlassSurface(
                blurSigma: 17,
                edgeFeather: 7,
                borderRadius: BorderRadius.circular(999),
                tint: themeColors.isLight
                    ? const Color(0xD0EAF3F8)
                    : const Color(0xB03B5875),
                backgroundGradient: themeColors.isLight
                    ? zenoraLightGlassGradient
                    : zenoraDarkGlassGradient,
                borderColor: themeColors.isLight
                    ? const Color(0x99FFFFFF)
                    : const Color(0x3DFFFFFF),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                boxShadows: const <BoxShadow>[
                  BoxShadow(
                    color: Color(0x30000000),
                    blurRadius: 21,
                    spreadRadius: 0.5,
                    offset: Offset(0, 4),
                  ),
                ],
                child: Row(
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
                                : SizedBox(
                                    width: 40,
                                    height: 48,
                                    child: IconButton(
                                      key: GlobalKeyCategoryManager.addKey(
                                        'emojiPickerToggle',
                                      ),
                                      tooltip: _composerButtonTooltip,
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints.tightFor(
                                        width: 40,
                                        height: 48,
                                      ),
                                      onPressed: _toggleEmojiPanel,
                                      icon: AnimatedSwitcher(
                                        duration: const Duration(milliseconds: 150),
                                        switchInCurve: Curves.easeOutCubic,
                                        switchOutCurve: Curves.easeInCubic,
                                        child: Icon(
                                          _composerButtonIcon,
                                          key: ValueKey<IconData>(_composerButtonIcon),
                                          size: 24,
                                          color: _emojiShowing
                                              ? themeColors.primaryAccent
                                              : themeColors.secondaryText,
                                        ),
                                      ),
                                    ),
                                  ),
                            Expanded(
                              child: TextField(
                                focusNode: _textFieldFocusNode,
                                controller: widget.controller,
                                enabled: widget.notAllowedToSend == false,
                                minLines: 1,
                                maxLines: 6,
                                keyboardType: TextInputType.multiline,
                                textInputAction: TextInputAction.newline,
                                decoration: InputDecoration(
                                  filled: false,
                                  fillColor: Colors.transparent,
                                  hintText: widget.notAllowedToSend
                                      ? 'Text not Allowed'
                                      : 'Message',
                                  hintStyle: TextStyle(
                                    fontSize: 18,
                                    color: themeColors.secondaryText,
                                    fontWeight: FontWeight.w400,
                                  ),
                                  border: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  prefixIcon: widget.notAllowedToSend
                                      ? Icon(
                                          Icons.lock,
                                          color: themeColors.secondaryText,
                                        )
                                      : null,
                                ),
                                cursorColor: themeColors.primaryAccent,
                                onTap: () {
                                  if (widget.notAllowedToSend || !_emojiShowing) return;
                                  _requestKeyboardFromPanel();
                                },
                              ),
                            ),
                          ],
                        ),
                ),
                Visibility(
                  visible: !isAnyCaptureActive &&
                      !_hasSendableText &&
                      isTextEmpty &&
                      !widget.audioRecorderService.isRecordingCompleted,
                  maintainState: true,
                  maintainAnimation: true,
                  child: IconButton(
                    key: MessageKeys.messageAttachmentButton,
                    icon: const Icon(Icons.attach_file_rounded),
                    color: themeColors.secondaryText,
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
                      _hasSendableText,
                  maintainState: true,
                  maintainAnimation: true,
                  child: IconButton(
                    key: MessageKeys.messageSendButton,
                    padding: const EdgeInsets.only(left: 10),
                    iconSize: 28,
                    icon: widget.isEditing
                        ? const Icon(Icons.check_circle)
                        : const Icon(Icons.send),
                    color: themeColors.primaryAccent,
                    onPressed: _isSendingText ? null : _onSend,
                  ),
                ),
              ],
            ),
              ),
            ),
          if (!isVoiceTrimActive)
            EmojiPickerWidget(
              textEditingController: widget.controller,
              emojiShowing: _emojiShowing,
              initialTabIndex: _selectedEmojiPanelIndex,
              panelHeight: _lastKeyboardHeight,
              onTabChanged: (index) {
                if (!mounted || index == _selectedEmojiPanelIndex) return;
                setState(() => _selectedEmojiPanelIndex = index);
              },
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
      ),
    );

    // Keep the preview-layout and controls layers mounted for every composer
    // state. Before capture, the preview slot is zero-sized and invisible.
    // Once capture starts, the same controls subtree remains beside the camera.
    return PopScope<void>(
      canPop: !_emojiShowing,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop || !_emojiShowing || !mounted) return;
        setState(() {
          _emojiShowing = false;
          _isSwitchingToKeyboard = false;
        });
        _notifyComposerPanelHeight(0);
      },
      child: VideoNoteFloatingPreviewLayout(
        preview: isVideoNoteCaptureActive
            ? _buildVideoNoteCameraPreview()
            : const SizedBox.shrink(),
        controls: composerSurface,
      ),
    );
  }
}
