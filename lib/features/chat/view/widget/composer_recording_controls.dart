import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/view/widget/lottie_viewer.dart';
import 'package:telware_cross_platform/features/chat/view/widget/slide_to_cancel_widget.dart';

/// Shared gesture rules for Voice Messages and Video Notes.
///
/// The recorder engines stay separate, but the button applies the same
/// horizontal cancellation and vertical locking thresholds in both modes.
class ComposerRecordingGesturePolicy {
  const ComposerRecordingGesturePolicy._();

  static bool shouldCancel(
    Offset offsetFromOrigin, {
    double threshold = 100.0,
  }) =>
      offsetFromOrigin.dx < -threshold;

  static bool shouldLock(
    Offset offsetFromOrigin, {
    double threshold = 100.0,
  }) =>
      offsetFromOrigin.dy < -threshold;
}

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
          style: TextStyle(
            color: ZenoraThemeColors.of(context).composerText,
            fontSize: 16,
            fontWeight: FontWeight.w400,
          ),
        ),
        if (isLocked) ...[
          const Spacer(),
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
                    color: ZenoraThemeColors.of(context).primaryAccent,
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
              color: ZenoraThemeColors.of(context).primaryAccent,
            ),
            onPressed: onPauseToggle,
          ),
          IconButton(
            tooltip: 'Finish recording',
            icon: Icon(
              Icons.stop_circle_outlined,
              color: ZenoraThemeColors.of(context).primaryAccent,
            ),
            onPressed: onFinish,
          ),
          const Spacer(),
        ] else
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final slideWidth = math.min(300.0, constraints.maxWidth).toDouble();
                return Align(
                  alignment: Alignment.centerRight,
                  child: SizedBox(
                    width: slideWidth,
                    child: SlideToCancelWidget(
                      dragPosition: dragPosition,
                      width: slideWidth,
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
