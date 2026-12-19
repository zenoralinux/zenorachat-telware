import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

/// One capture button for both Voice Messages and Video Notes.
///
/// The hit target, tap handling and long-press gesture recognizers never
/// change between modes. Only the glyph changes from microphone to camera.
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
      behavior: HitTestBehavior.opaque,
      onTap: isStarting ? null : onToggleMode,
      onLongPress: onLongPress,
      onLongPressUp: onLongPressUp,
      onLongPressMoveUpdate: onLongPressMoveUpdate,
      child: SizedBox(
        key: const ValueKey<String>('composer-capture-button-hit-target'),
        width: 48,
        height: 48,
        child: Center(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 160),
            child: isStarting
                ? const SizedBox(
                    key: ValueKey<String>('composer-capture-starting'),
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Palette.accent,
                    ),
                  )
                : Icon(
                    isVideoNoteMode ? Icons.videocam_rounded : Icons.mic_rounded,
                    key: ValueKey<String>(
                      isVideoNoteMode ? 'video-note-capture-icon' : 'voice-capture-icon',
                    ),
                    size: 29,
                    color: Palette.accent,
                  ),
          ),
        ),
      ),
    );
  }
}
