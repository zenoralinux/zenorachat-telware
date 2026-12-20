import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/view/widget/lottie_viewer.dart';
import 'package:telware_cross_platform/features/chat/services/audio_recording_service.dart';
import 'package:telware_cross_platform/features/chat/view/widget/composer_recording_overlay_controller.dart';

/// The floating recording affordances used by the voice recorder.
///
/// Video Notes deliberately reuse this exact widget: its active/locked state
/// is supplied by [ComposerRecordingOverlayController], while the audio path
/// continues to use [AudioRecorderService]. The camera preview itself remains
/// owned by BottomInputBarWidget and is rendered immediately above the
/// shared bottom composer.
class MagicRecordingButton extends StatelessWidget {
  final AudioRecorderService audioRecorderService;
  final ComposerRecordingOverlayController overlayController;
  final void Function({
    required String contentType,
    String? filePath,
    int? durationSeconds,
  }) sendMessage;

  const MagicRecordingButton({
    super.key,
    required this.audioRecorderService,
    required this.overlayController,
    required this.sendMessage,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: overlayController,
      builder: (context, _) {
        final isVideoNote = overlayController.isVideoNoteRecording;
        final isRecording =
            isVideoNote || audioRecorderService.isRecording;
        final isLocked = isVideoNote
            ? overlayController.isVideoNoteLocked
            : audioRecorderService.isRecordingLocked;
        final dragPosition = isVideoNote
            ? overlayController.videoNoteDragPosition
            : audioRecorderService.lockRecordingDragPosition;

        void finishCapture() {
          if (isVideoNote) {
            overlayController.finishVideoNote();
          } else {
            audioRecorderService.startOrStopRecording(context);
          }
        }

        return Stack(
          children: [
            isRecording
                ? AnimatedPositioned(
                    bottom: 90,
                    right: 10,
                    width: 30,
                    height: 30,
                    duration: const Duration(milliseconds: 300),
                    child: GestureDetector(
                      onTap: finishCapture,
                      child: Transform.translate(
                        offset: Offset(0, dragPosition),
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: Palette.quaternary,
                            borderRadius: BorderRadius.circular(50),
                          ),
                          child: Center(
                            child: isLocked
                                ? IconButton(
                                    key: GlobalKeyCategoryManager.addKey(
                                      'toggleAudioRecording',
                                    ),
                                    onPressed: finishCapture,
                                    padding: const EdgeInsets.all(5),
                                    icon: Icon(
                                      audioRecorderService.isRecordingCompleted
                                          ? Icons.mic
                                          : Icons.pause,
                                      color: Colors.white,
                                      size: 20,
                                    ),
                                  )
                                : LottieViewer(
                                    path: audioRecorderService.lockPath,
                                    width: 20,
                                    height: 20,
                                    isLooping: true,
                                  ),
                          ),
                        ),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
            if (isRecording) ...[
              const Positioned(
                bottom: -50,
                right: -50,
                child: LottieViewer(
                  path: 'assets/json/wave_animation_2.json',
                  width: 150,
                  height: 150,
                  isLooping: true,
                ),
              ),
              const Positioned(
                bottom: -50,
                right: -50,
                child: LottieViewer(
                  path: 'assets/json/wave_animation_1.json',
                  width: 150,
                  height: 150,
                  isLooping: true,
                ),
              ),
            ],
            AnimatedPositioned(
              bottom: -20,
              right: -20,
              duration: const Duration(milliseconds: 300),
              child: isRecording
                  ? Container(
                      width: 90,
                      height: 90,
                      decoration: BoxDecoration(
                        color: Palette.accent,
                        borderRadius: BorderRadius.circular(50),
                      ),
                      child: Center(
                        child: IconButton(
                          key: GlobalKeyCategoryManager.addKey(
                            'sendAudioMessageWhileRecording',
                          ),
                          icon: Icon(
                            size: 28,
                            isLocked ? Icons.send : Icons.mic,
                          ),
                          color: Colors.white,
                          onPressed: () async {
                            if (isVideoNote) {
                              // Finish enters the existing video trim draft;
                              // video is not uploaded before the user reviews it.
                              overlayController.finishVideoNote();
                              return;
                            }
                            if (audioRecorderService.isRecording) {
                              final filePath = await audioRecorderService
                                  .stopRecording(waitForSending: true);
                              final durationSeconds =
                                  audioRecorderService.getDuration();
                              sendMessage(
                                contentType: 'audio',
                                filePath: filePath,
                                durationSeconds: durationSeconds,
                              );
                              audioRecorderService.cancelRecording();
                            }
                          },
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        );
      },
    );
  }
}
