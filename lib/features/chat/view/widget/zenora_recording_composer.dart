import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/view/widget/composer_recording_controls.dart';
import 'package:telware_cross_platform/features/chat/view/widget/video_note_mode_toggle.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';

/// The complete in-recording composer surface shared by Voice Messages and
/// Video Notes. Capture engines remain owned by BottomInputBarWidget; this
/// widget owns the common visual hierarchy and interaction affordances.
///
/// Voice and Video Note therefore use the same Container, padding, row
/// geometry, timer/LED, slide-to-cancel/locked actions and picker placement.
/// The only mode-specific visual is the icon supplied by VideoNoteModeToggle;
/// the floating camera preview is deliberately rendered by the parent as a
/// sibling above this surface.
class ZenoraRecordingComposer extends StatelessWidget {
  const ZenoraRecordingComposer({
    super.key,
    required this.elapsedText,
    required this.isLocked,
    required this.isPaused,
    required this.dragPosition,
    required this.isVideoNoteMode,
    required this.isStarting,
    required this.onCancel,
    required this.onPauseToggle,
    required this.onFinish,
    required this.onToggleMode,
    required this.onLongPress,
    required this.onLongPressUp,
    required this.onLongPressMoveUpdate,
    required this.emojiPicker,
  });

  final String elapsedText;
  final bool isLocked;
  final bool isPaused;
  final double dragPosition;
  final bool isVideoNoteMode;
  final bool isStarting;
  final VoidCallback onCancel;
  final VoidCallback onPauseToggle;
  final VoidCallback onFinish;
  final VoidCallback onToggleMode;
  final VoidCallback onLongPress;
  final VoidCallback onLongPressUp;
  final GestureLongPressMoveUpdateCallback onLongPressMoveUpdate;
  final Widget emojiPicker;

  @override
  Widget build(BuildContext context) {
    final themeColors = ZenoraThemeColors.of(context);
    return Container(
      key: const ValueKey<String>('zenora-shared-recording-composer-surface'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
      color: themeColors.composerSurface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: ComposerRecordingControls(
                  elapsedText: elapsedText,
                  isLocked: isLocked,
                  isPaused: isPaused,
                  dragPosition: dragPosition,
                  onCancel: onCancel,
                  onPauseToggle: onPauseToggle,
                  onFinish: onFinish,
                ),
              ),
              VideoNoteModeToggle(
                isVideoNoteMode: isVideoNoteMode,
                isStarting: isStarting,
                onToggleMode: onToggleMode,
                onLongPress: onLongPress,
                onLongPressUp: onLongPressUp,
                onLongPressMoveUpdate: onLongPressMoveUpdate,
              ),
            ],
          ),
          emojiPicker,
        ],
      ),
    );
  }
}
