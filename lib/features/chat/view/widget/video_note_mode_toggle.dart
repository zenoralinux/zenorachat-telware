import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/view/widget/lottie_viewer.dart';

/// One capture button for both Voice Messages and Video Notes.
///
/// The voice Lottie and camera glyph occupy the same original 29x29 slot.
/// The same parent owns long-press capture gestures in both modes.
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
    final themeColors = ZenoraThemeColors.of(context);
    return GestureDetector(
      onLongPress: onLongPress,
      onLongPressUp: onLongPressUp,
      onLongPressMoveUpdate: onLongPressMoveUpdate,
      child: SizedBox(
        key: const ValueKey<String>('composer-capture-button-hit-target'),
        width: 29,
        height: 29,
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
                      color: themeColors.primaryAccent,
                    ),
                  )
                : isVideoNoteMode
                    ? GestureDetector(
                        key: const ValueKey<String>('video-note-mode-tap'),
                        onTap: onToggleMode,
                        child: Icon(
                          Icons.videocam_rounded,
                          key: ValueKey<String>('video-note-capture-icon'),
                          size: 29,
                          color: themeColors.primaryAccent,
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
        ),
      ),
    );
  }
}
