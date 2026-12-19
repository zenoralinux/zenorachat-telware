import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/view/widget/lottie_viewer.dart';

/// Composer mode selector: taps are owned by the active child control while
/// the parent retains the long-press gesture used to begin recording.
class VideoNoteModeToggle extends StatelessWidget {
  final bool isVideoNoteMode;
  final bool isStarting;
  final VoidCallback onToggleMode;
  final VoidCallback onLongPress;
  final VoidCallback onLongPressUp;
  final GestureLongPressMoveUpdateCallback onLongPressMoveUpdate;

  const VideoNoteModeToggle({
    super.key,
    required this.isVideoNoteMode,
    required this.isStarting,
    required this.onToggleMode,
    required this.onLongPress,
    required this.onLongPressUp,
    required this.onLongPressMoveUpdate,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onLongPress: onLongPress,
      onLongPressUp: onLongPressUp,
      onLongPressMoveUpdate: onLongPressMoveUpdate,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 160),
        child: isStarting
            ? const SizedBox(
                key: ValueKey<String>('video-note-starting'),
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Palette.accent,
                ),
              )
            : isVideoNoteMode
                ? GestureDetector(
                    key: const ValueKey<String>('video-note-mode-tap'),
                    onTap: onToggleMode,
                    child: const Icon(
                      Icons.videocam_rounded,
                      key: ValueKey<String>('video-note-mode'),
                      size: 29,
                      color: Palette.accent,
                    ),
                  )
                : LottieViewer(
                    key: const ValueKey<String>('voice-to-video-mode'),
                    path: 'assets/json/voice_to_video.json',
                    width: 29,
                    height: 29,
                    isIcon: true,
                    onTap: onToggleMode,
                  ),
      ),
    );
  }
}
