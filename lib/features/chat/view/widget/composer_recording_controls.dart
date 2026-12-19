import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/view/widget/lottie_viewer.dart';
import 'package:telware_cross_platform/features/chat/view/widget/slide_to_cancel_widget.dart';

/// The shared recording control row used by Voice Messages and Video Notes.
/// Only the callbacks and elapsed time differ; the interaction layout stays
/// identical so both capture modes feel like one composer.
class ComposerRecordingControls extends StatelessWidget {
  const ComposerRecordingControls({
    super.key,
    required this.elapsedText,
    required this.isLocked,
    required this.isPaused,
    required this.dragPosition,
    required this.onCancel,
    required this.onPauseToggle,
    required this.onFinish,
  });

  final String elapsedText;
  final bool isLocked;
  final bool isPaused;
  final double dragPosition;
  final VoidCallback onCancel;
  final VoidCallback onPauseToggle;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const LottieViewer(
          path: 'assets/json/recording_led.json',
          width: 20,
          height: 20,
          isLooping: true,
        ),
        Text(
          elapsedText,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w400,
          ),
        ),
        const Spacer(),
        if (isLocked) ...[
          GestureDetector(
            key: GlobalKeyCategoryManager.addKey('cancelRecording'),
            onTap: onCancel,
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
            tooltip: isPaused ? 'Resume recording' : 'Pause recording',
            icon: Icon(
              isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
              color: const Color(0xFF2D8CFF),
            ),
            onPressed: onPauseToggle,
          ),
          IconButton(
            tooltip: 'Finish recording',
            icon: const Icon(
              Icons.stop_circle_outlined,
              color: Color(0xFF2D8CFF),
            ),
            onPressed: onFinish,
          ),
          const Spacer(),
        ] else
          SlideToCancelWidget(dragPosition: dragPosition),
      ],
    );
  }
}
