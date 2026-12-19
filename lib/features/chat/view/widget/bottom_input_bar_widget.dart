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
import 'dart:typed_data';
import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:camera/camera.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/core/view/widget/lottie_viewer.dart';
import 'package:telware_cross_platform/features/chat/services/audio_recording_service.dart';
import 'package:telware_cross_platform/features/chat/services/voice_trim_service.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_voice_waveform_service.dart';
import 'package:telware_cross_platform/features/chat/services/video_note_recording_service.dart';
import 'package:telware_cross_platform/features/chat/services/video_note_trim_service.dart';
import 'package:telware_cross_platform/features/chat/view/widget/voice_trim_editor.dart';
import 'package:telware_cross_platform/features/chat/view/widget/video_note_trim_editor.dart';
import 'package:telware_cross_platform/features/chat/models/gif_models.dart';
import 'package:telware_cross_platform/features/chat/view/widget/emoji_picker_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/slide_to_cancel_widget.dart';

class BottomInputBarWidget extends ConsumerStatefulWidget {
  final TextEditingController controller; // Accept controller as a parameter
  final bool isEditing;
  final bool notAllowedToSend;
  final String? chatID;
  final Future<bool> Function(String stickerName) onSendSticker;
  final Future<bool> Function(GifItem gif) onSendGif;
  final void Function() unreferenceMessages;
  final void Function() editMessage;
  final Future<bool> Function({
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
  bool _videoNoteFingerReleased = false;
  Timer? _videoNoteTimer;
  int _videoNoteElapsedSeconds = 0;
  int _voiceTrimStartMilliseconds = 0;
  int _voiceTrimEndMilliseconds = 0;
  List<double> _voiceDraftWaveform = <double>[];
  bool _isLoadingVoiceDraftWaveform = false;
  bool _isSendingVoiceDraft = false;
  String? _videoDraftPath;
  int _videoDraftDurationMilliseconds = 0;
  List<Uint8List> _videoDraftFrames = <Uint8List>[];
  int _videoTrimStartMilliseconds = 0;
  int _videoTrimEndMilliseconds = 0;
  bool _isLoadingVideoDraft = false;
  bool _isSendingVideoDraft = false;

  bool get _isVideoNoteCaptureActive => _videoNoteRecorder.isRecording;

  Future<void> _toggleVideoNoteMode() async {
    if (widget.notAllowedToSend || _videoNoteRecorder.isRecording ||
        _isStartingVideoNote) {
      return;
    }
    final enableVideoMode = !_isVideoNoteMode;
    setState(() => _isVideoNoteMode = enableVideoMode);
    if (!enableVideoMode) {
      await _videoNoteRecorder.dispose();
    }
  }

  Future<void> _startVideoNoteRecording() async {
    if (!_isVideoNoteMode || widget.notAllowedToSend ||
        _videoNoteRecorder.isRecording || _isStartingVideoNote) {
      return;
    }
    _videoNoteFingerReleased = false;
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
      setState(() {
        _isStartingVideoNote = false;
        _videoNoteElapsedSeconds = 0;
      });
      _videoNoteTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_videoNoteRecorder.isRecording) return;
        setState(() {
          _videoNoteElapsedSeconds = _videoNoteRecorder.elapsed.inSeconds;
        });
      });
      // Camera initialization can take longer than the platform long-press
      // callback. Honour a finger release that happened while it initialized.
      if (_videoNoteFingerReleased && !_isVideoNoteLocked) {
        unawaited(_finishVideoNoteRecordingDraft());
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _isStartingVideoNote = false;
          _isVideoNoteMode = false;
        });
        showToastMessage('Camera recording could not start: $error');
      }
      await _videoNoteRecorder.dispose();
    }
  }

  Future<void> _finishVideoNoteRecordingDraft() async {
    if (!_videoNoteRecorder.isRecording) return;
    _videoNoteTimer?.cancel();
    _videoNoteTimer = null;
    setState(() {
      _isLoadingVideoDraft = true;
      _isVideoNoteLocked = false;
      _isVideoNoteMode = false;
    });
    try {
      final result = await _videoNoteRecorder.stopRecording();
      if (result == null || result.filePath.isEmpty) {
        throw StateError('The recorded Video Note is empty.');
      }
      await _videoNoteRecorder.dispose();
      final preview = await VideoNoteTrimService.inspect(
        filePath: result.filePath,
        frameCount: 12,
      );
      if (!mounted) {
        await VideoNoteTrimService.deleteFile(result.filePath);
        return;
      }
      setState(() {
        _videoDraftPath = result.filePath;
        _videoDraftDurationMilliseconds = preview.durationMilliseconds;
        _videoDraftFrames = preview.frames;
        _videoTrimStartMilliseconds = 0;
        _videoTrimEndMilliseconds = preview.durationMilliseconds;
        _isLoadingVideoDraft = false;
        _videoNoteElapsedSeconds =
            (preview.durationMilliseconds / 1000).round();
      });
    } catch (error) {
      await _videoNoteRecorder.cancelRecording();
      await _videoNoteRecorder.dispose();
      if (mounted) {
        setState(() {
          _isLoadingVideoDraft = false;
          _isVideoNoteLocked = false;
          _isVideoNoteMode = false;
        });
        showToastMessage('Could not prepare Video Message preview: $error');
      }
    }
  }

  Future<void> _sendVideoNoteDraft() async {
    if (_isSendingVideoDraft) return;
    final sourcePath = (_videoDraftPath ?? '').trim();
    final duration = _videoDraftDurationMilliseconds;
    if (sourcePath.isEmpty ||
        !VideoNoteTrimService.isValidRange(
          startMilliseconds: _videoTrimStartMilliseconds,
          endMilliseconds: _videoTrimEndMilliseconds,
          durationMilliseconds: duration,
        )) {
      showToastMessage('Select a longer section of the Video Message.');
      return;
    }

    setState(() => _isSendingVideoDraft = true);
    String sendPath = sourcePath;
    String? thumbnailPath;
    var trimmedPath = '';
    try {
      final start = _videoTrimStartMilliseconds.clamp(0, duration).toInt();
      final end = _videoTrimEndMilliseconds.clamp(start, duration).toInt();
      final trimChanged = start > 20 || end < duration - 20;
      var sendDurationMilliseconds = end - start;
      if (trimChanged) {
        final trimmed = await VideoNoteTrimService.trim(
          inputPath: sourcePath,
          startMilliseconds: start,
          endMilliseconds: end,
          durationMilliseconds: duration,
        );
        sendPath = trimmed.filePath;
        trimmedPath = trimmed.filePath;
        sendDurationMilliseconds = trimmed.durationMilliseconds;
      }

      if (_videoDraftFrames.isNotEmpty) {
        final frameIndex = VideoNoteTrimService.thumbnailIndexForRange(
          startMilliseconds: start,
          endMilliseconds: end,
          durationMilliseconds: duration,
          frameCount: _videoDraftFrames.length,
        );
        thumbnailPath = await VideoNoteTrimService.saveThumbnail(
          _videoDraftFrames[frameIndex],
        );
      }

      final durationSeconds =
          (sendDurationMilliseconds / 1000).round().clamp(1, 86400).toInt();
      await widget.sendMessage(
        ref: ref,
        contentType: 'video_note',
        filePath: sendPath,
        fileName: sendPath.split('/').last,
        durationSeconds: durationSeconds,
        thumbnailPath: thumbnailPath,
        isMusic: false,
      );
      // The optimistic chat bubble and the room-refresh retry loop both
      // reference sendPath. Keep that final media file on disk after the
      // request, including when its first network attempt fails.
      if (sendPath != sourcePath) {
        await VideoNoteTrimService.deleteFile(sourcePath);
      }
      await VideoNoteTrimService.deleteFile(thumbnailPath);
      if (mounted) {
        setState(() {
          _videoDraftPath = null;
          _videoDraftDurationMilliseconds = 0;
          _videoDraftFrames = <Uint8List>[];
          _videoTrimStartMilliseconds = 0;
          _videoTrimEndMilliseconds = 0;
          _isSendingVideoDraft = false;
        });
      }
      widget.unreferenceMessages();
    } catch (error) {
      await VideoNoteTrimService.deleteFile(trimmedPath);
      await VideoNoteTrimService.deleteFile(thumbnailPath);
      if (mounted) {
        setState(() => _isSendingVideoDraft = false);
        showToastMessage(
          'Could not prepare the Video Message. The original recording is kept.',
        );
      }
      debugPrint('Video Note trim/send failed: $error');
    }
  }

  Future<void> _discardVideoNoteDraft() async {
    if (_isSendingVideoDraft) return;
    final path = _videoDraftPath;
    await VideoNoteTrimService.deleteFile(path);
    if (!mounted) return;
    setState(() {
      _videoDraftPath = null;
      _videoDraftDurationMilliseconds = 0;
      _videoDraftFrames = <Uint8List>[];
      _videoTrimStartMilliseconds = 0;
      _videoTrimEndMilliseconds = 0;
      _isLoadingVideoDraft = false;
      _isSendingVideoDraft = false;
    });
  }


  Future<void> _cancelVideoNoteRecording() async {
    _videoNoteTimer?.cancel();
    _videoNoteTimer = null;
    await _videoNoteRecorder.cancelRecording();
    if (!mounted) return;
    setState(() {
      _isVideoNoteLocked = false;
      _videoNoteElapsedSeconds = 0;
    });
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

  Widget _buildVideoNoteCaptureRow() {
    final camera = _videoNoteRecorder.controller;
    final cameraReady = camera?.value.isInitialized == true;
    return Row(
      children: [
        if (cameraReady)
          SizedBox(
            width: 48,
            height: 48,
            child: ClipOval(
              child: CameraPreview(camera!),
            ),
          ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.fiber_manual_record,
                      color: Palette.accent, size: 12),
                  const SizedBox(width: 5),
                  Text(
                    formatTime(_videoNoteElapsedSeconds),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              Text(
                _isStartingVideoNote
                    ? 'Opening camera…'
                    : _isVideoNoteLocked
                        ? 'Video Note recording locked'
                        : 'Swipe up to lock • release to send',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Palette.accentText,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
        if (_isVideoNoteLocked) ...[
          IconButton(
            tooltip: _videoNoteRecorder.isPaused ? 'Resume' : 'Pause',
            visualDensity: VisualDensity.compact,
            onPressed: _toggleVideoNotePause,
            icon: Icon(
              _videoNoteRecorder.isPaused
                  ? Icons.play_arrow_rounded
                  : Icons.pause_rounded,
              color: Colors.white,
            ),
          ),
          IconButton(
            tooltip: 'Discard Video Note',
            visualDensity: VisualDensity.compact,
            onPressed: _cancelVideoNoteRecording,
            icon: const Icon(Icons.delete_outline, color: Palette.accent),
          ),
          IconButton(
            tooltip: 'Send Video Note',
            visualDensity: VisualDensity.compact,
            onPressed: _finishVideoNoteRecordingDraft,
            icon: const Icon(Icons.send_rounded, color: Palette.accent),
          ),
        ],
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    startTimer();
    isTextEmpty = widget.controller.text.isEmpty;
  }

  @override
  void didUpdateWidget(BottomInputBarWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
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
    unawaited(_videoNoteRecorder.dispose());
    if (!_isSendingVideoDraft) {
      unawaited(VideoNoteTrimService.deleteFile(_videoDraftPath));
    }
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
      await widget.sendMessage(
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
  Future<void> _sendCaptionMedia({
    required String caption,
    required String filePath,
  }) async {
    final mimeType = (lookupMimeType(filePath) ?? '').toLowerCase();
    final contentType = mimeType == 'image/gif' ? 'GIF' : 'image';
    await widget.sendMessage(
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

  void _onLongPressUp() async {
    if (widget.notAllowedToSend) return;

    if (_isVideoNoteMode) {
      if (_isStartingVideoNote) {
        _videoNoteFingerReleased = true;
        return;
      }
      if (_isVideoNoteLocked || !_videoNoteRecorder.isRecording) return;
      await _finishVideoNoteRecordingDraft();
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

      final sent = await widget.sendMessage(
        ref: ref,
        contentType: 'audio',
        filePath: sendPath,
        durationSeconds: durationSeconds,
        isMusic: false,
      );
      if (!sent) {
        if (wasTrimmed) await VideoNoteTrimService.deleteFile(sendPath);
        if (mounted) setState(() => _isSendingVoiceDraft = false);
        return;
      }
      widget.audioRecorderService.resetRecording();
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
    if (widget.notAllowedToSend) return;

    if (_isVideoNoteMode) {
      if (_videoNoteRecorder.isRecording &&
          details.localPosition.dx < -_cancelThreshold) {
        unawaited(_cancelVideoNoteRecording());
        return;
      }
      if (!_isVideoNoteLocked &&
          details.localPosition.dy < -_lockThreshold) {
        setState(() => _isVideoNoteLocked = true);
      }
      return;
    }

    if (details.localPosition.dx.abs() > _cancelThreshold) {
      isCanceled = true;
      widget.audioRecorderService.cancelRecording();
      setState(() {});
      return;
    }
    widget.audioRecorderService
        .lockRecordingDragPositionUpdate(details.localPosition.dy);
    if (details.localPosition.dy.abs() > _lockThreshold) {
      widget.audioRecorderService.lockRecording();
      return;
    }
    setState(() {
      _dragPosition = details.localPosition.dx;
    });
  }

  Future<void> _onSend() async {
    if (widget.notAllowedToSend) return;

    if (widget.audioRecorderService.isRecordingCompleted) {
      unawaited(_sendVoiceDraft());
      return;
    }

    if (widget.isEditing) {
      widget.editMessage();
    } else {
      await widget.sendMessage(ref: ref, contentType: 'text');
    }
    widget.unreferenceMessages();
  }

  @override
  Widget build(BuildContext context) {
    final isVoiceTrimActive =
        widget.audioRecorderService.isRecordingCompleted &&
        (widget.audioRecorderService.recordingPath ?? '').trim().isNotEmpty;
    final isVideoTrimActive = (_videoDraftPath ?? '').trim().isNotEmpty;
    debugPrint('this is in the input field widget: ${widget.controller.text}');
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: (isVoiceTrimActive || isVideoTrimActive) ? 0 : 10,
        vertical: 0,
      ),
      color: Palette.trinary,
      child: Column(
        children: [
          if (_isLoadingVideoDraft)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 16),
              child: Row(
                children: [
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 10),
                  Text(
                    'Preparing Video Message…',
                    style: TextStyle(color: Palette.accentText),
                  ),
                ],
              ),
            )
          else if (isVideoTrimActive)
            VideoNoteTrimEditor(
              filePath: _videoDraftPath!,
              frames: _videoDraftFrames,
              durationMilliseconds: _videoDraftDurationMilliseconds,
              startMilliseconds: _videoTrimStartMilliseconds,
              endMilliseconds: _videoTrimEndMilliseconds,
              onRangeChanged: (range) {
                if (!mounted) return;
                setState(() {
                  _videoTrimStartMilliseconds =
                      range.start.round().clamp(0, _videoDraftDurationMilliseconds).toInt();
                  _videoTrimEndMilliseconds =
                      range.end.round().clamp(_videoTrimStartMilliseconds, _videoDraftDurationMilliseconds).toInt();
                });
              },
              onDiscard: _discardVideoNoteDraft,
              onSend: _sendVideoNoteDraft,
              isSending: _isSendingVideoDraft,
            )
          else if (isVoiceTrimActive)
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
            )
          else
            Row(
            children: [
              _videoNoteRecorder.isRecording
                  ? Expanded(child: _buildVideoNoteCaptureRow())
                  : widget.audioRecorderService.isRecording ||
                          widget.audioRecorderService.isRecordingCompleted
                      ? const SizedBox.shrink()
                      : Expanded(
                      child: Row(
                        children: [
                          isCanceled
                              ? LottieViewer(
                                  path:
                                      "assets/json/chat_audio_record_delete_3.json",
                                  width: 20,
                                  height: 20,
                                  onCompleted: () {
                                    isCanceled = false;
                                    setState(() {});
                                  },
                                )
                              : LottieViewer(
                                  lottieKey: GlobalKeyCategoryManager.addKey(
                                      'emojiPickerToggle'),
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
                                setState(() {
                                  _emojiShowing = false;
                                });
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
              if (widget.controller.text.isEmpty && isTextEmpty) ...[
                if (widget.audioRecorderService.isRecording ||
                    widget.audioRecorderService.isRecordingLocked) ...[
                  if (!widget.audioRecorderService.isRecordingCompleted) ...[
                    const LottieViewer(
                      path: "assets/json/recording_led.json",
                      width: 20,
                      height: 20,
                      isLooping: true,
                    ),
                    Text(
                      formatTime(elapsedTime),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                    const Spacer()
                  ],
                  if (widget.audioRecorderService.isRecordingLocked &&
                      !widget.audioRecorderService.isRecordingCompleted) ...[
                    GestureDetector(
                      key: GlobalKeyCategoryManager.addKey('cancelRecording'),
                      onTap: () {
                        widget.audioRecorderService.cancelRecording();
                        setState(() {});
                      },
                      child: const SizedBox(
                        width: 80,
                        height: 50,
                        child: Center(
                          child: Text(
                            'CANCEL',
                            style: TextStyle(
                              color: Palette.accent,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: widget.audioRecorderService.isRecordingPaused
                          ? 'Resume recording'
                          : 'Pause recording',
                      icon: Icon(
                        widget.audioRecorderService.isRecordingPaused
                            ? Icons.play_arrow_rounded
                            : Icons.pause_rounded,
                        color: Palette.accent,
                      ),
                      onPressed: () {
                        widget.audioRecorderService.pauseRecording();
                        if (mounted) setState(() {});
                      },
                    ),
                    IconButton(
                      tooltip: 'Finish recording',
                      icon: const Icon(Icons.stop_circle_outlined, color: Palette.accent),
                      onPressed: () => unawaited(_finishVoiceRecordingDraft()),
                    ),
                    const Spacer(),
                  ] else if (!widget.audioRecorderService.isRecordingCompleted)
                    SlideToCancelWidget(dragPosition: _dragPosition),
                ] else ...[
                  IconButton(
                    key: MessageKeys.messageAttachmentButton,
                    icon: _videoNoteRecorder.isRecording
                        ? const SizedBox.shrink()
                        : const Icon(Icons.attach_file_rounded),
                    color: Palette.accentText,
                    onPressed: _videoNoteRecorder.isRecording
                        ? null
                        : () {
                            if (widget.notAllowedToSend) return;
                            _loadMediaFiles();
                          },
                  ),
                ],
                if (!widget.audioRecorderService.isRecordingCompleted) ...[
                  GestureDetector(
                    onTap: _toggleVideoNoteMode,
                    onLongPress: () {
                      if (widget.notAllowedToSend) return;
                      if (_isVideoNoteMode) {
                        unawaited(_startVideoNoteRecording());
                      } else {
                        widget.audioRecorderService.startRecording(context);
                      }
                    },
                    onLongPressUp: _onLongPressUp,
                    onLongPressMoveUpdate: _onLongPressMoveUpdate,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 160),
                      child: _isStartingVideoNote
                          ? const SizedBox(
                              key: ValueKey<String>('video-note-starting'),
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Palette.accent,
                              ),
                            )
                          : _isVideoNoteMode
                              ? const Icon(
                                  Icons.videocam_rounded,
                                  key: ValueKey<String>('video-note-mode'),
                                  size: 29,
                                  color: Palette.accent,
                                )
                              : LottieViewer(
                              path: "assets/json/voice_to_video.json",
                              width: 29,
                              height: 29,
                              isIcon: true,
                              // LottieViewer owns an inner GestureDetector. Its tap
                              // recognizer wins over the parent GestureDetector, so
                              // mode changes must be handled here as well.
                              onTap: () => unawaited(_toggleVideoNoteMode()),
                            ),
                    ),
                  ),
                ],
              ],
              if (!widget.audioRecorderService.isRecordingCompleted &&
                  (widget.controller.text.isNotEmpty || !isTextEmpty)) ...[
                IconButton(
                  key: MessageKeys.messageSendButton,
                  padding: const EdgeInsets.only(left: 10),
                  iconSize: 28,
                  icon: widget.isEditing
                      ? const Icon(Icons.check_circle)
                      : const Icon(Icons.send),
                  color: Palette.accent,
                  onPressed: _onSend,
                ),
              ],
            ],
          ),
          if (!isVoiceTrimActive && !isVideoTrimActive && !_isLoadingVideoDraft) EmojiPickerWidget(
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
          )
        ],
      ),
    );
  }
}
