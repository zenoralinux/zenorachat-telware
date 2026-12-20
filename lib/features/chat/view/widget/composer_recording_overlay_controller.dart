import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Bridges the video-note capture engine in BottomInputBarWidget to the
/// floating recording affordances rendered above the chat by ChatScreen.
///
/// Voice capture already drives those affordances through AudioRecorderService.
/// This small bridge lets Video Notes render the exact same overlay without
/// moving camera ownership or recording logic out of the composer.
class ComposerRecordingOverlayController extends ChangeNotifier {
  bool _isVideoNoteRecording = false;
  bool _isVideoNoteLocked = false;
  double _videoNoteDragPosition = 0;
  VoidCallback? onVideoNoteFinish;

  bool get isVideoNoteRecording => _isVideoNoteRecording;
  bool get isVideoNoteLocked => _isVideoNoteLocked;
  double get videoNoteDragPosition => _videoNoteDragPosition;

  void updateVideoNote({
    required bool isRecording,
    required bool isLocked,
    required double dragPosition,
  }) {
    if (_isVideoNoteRecording == isRecording &&
        _isVideoNoteLocked == isLocked &&
        _videoNoteDragPosition == dragPosition) {
      return;
    }
    _isVideoNoteRecording = isRecording;
    _isVideoNoteLocked = isLocked;
    _videoNoteDragPosition = dragPosition;
    notifyListeners();
  }

  void finishVideoNote() {
    onVideoNoteFinish?.call();
  }

  void clearVideoNote() {
    updateVideoNote(
      isRecording: false,
      isLocked: false,
      dragPosition: 0,
    );
  }
}
