import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/view/widget/lottie_viewer.dart';
import 'package:telware_cross_platform/features/chat/services/audio_recording_service.dart';
import 'package:telware_cross_platform/features/chat/view/widget/composer_recording_overlay_controller.dart';
import 'package:telware_cross_platform/features/chat/view/widget/magic_recording_button.dart';

void main() {
  testWidgets('Video Notes reuse the complete floating voice recording overlay',
      (WidgetTester tester) async {
    final audioRecorder = AudioRecorderService(updateUI: (callback) => callback());
    final overlayController = ComposerRecordingOverlayController();
    var videoFinishCount = 0;
    var voiceSendCount = 0;
    overlayController.onVideoNoteFinish = () => videoFinishCount++;

    Widget buildOverlay() => MaterialApp(
          home: Scaffold(
            body: MagicRecordingButton(
              audioRecorderService: audioRecorder,
              overlayController: overlayController,
              sendMessage: ({
                required String contentType,
                String? filePath,
                int? durationSeconds,
              }) {
                voiceSendCount++;
              },
            ),
          ),
        );

    // Voice is the reference presentation.
    audioRecorder.isRecording = true;
    audioRecorder.isRecordingLocked = false;
    await tester.pumpWidget(buildOverlay());
    await tester.pump(const Duration(milliseconds: 350));

    final voiceWaveAnimations = find.byType(LottieViewer);
    final voicePositionedControls = find.byType(AnimatedPositioned);
    expect(voiceWaveAnimations, findsNWidgets(3));
    expect(voicePositionedControls, findsNWidgets(2));
    expect(find.byIcon(Icons.mic), findsOneWidget);

    final voicePrimarySize = tester.getSize(
      find.ancestor(
        of: find.byIcon(Icons.mic),
        matching: find.byType(Container),
      ).first,
    );

    // Switch to Video Note without changing the floating recording UI.
    audioRecorder.isRecording = false;
    audioRecorder.isRecordingLocked = false;
    overlayController.updateVideoNote(
      isRecording: true,
      isLocked: false,
      dragPosition: 0,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byType(LottieViewer), findsNWidgets(3));
    expect(find.byType(AnimatedPositioned), findsNWidgets(2));
    expect(find.byIcon(Icons.mic), findsOneWidget);

    final videoPrimarySize = tester.getSize(
      find.ancestor(
        of: find.byIcon(Icons.mic),
        matching: find.byType(Container),
      ).first,
    );
    expect(videoPrimarySize, voicePrimarySize);

    // The primary action follows the same large floating control, but Video
    // Note finishes into its trim draft instead of bypassing review and upload.
    await tester.tap(find.byIcon(Icons.mic));
    expect(videoFinishCount, 1);
    expect(voiceSendCount, 0);

    overlayController.clearVideoNote();
    audioRecorder.dispose();
    overlayController.dispose();
  });


  testWidgets('Voice overlay finish action does not send around Voice Trim',
      (WidgetTester tester) async {
    final audioRecorder = AudioRecorderService(updateUI: (callback) => callback());
    final overlayController = ComposerRecordingOverlayController();
    var directSendCount = 0;

    audioRecorder.isRecording = true;
    audioRecorder.isRecordingLocked = true;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MagicRecordingButton(
            audioRecorderService: audioRecorder,
            overlayController: overlayController,
            sendMessage: ({
              required String contentType,
              String? filePath,
              int? durationSeconds,
            }) {
              directSendCount++;
            },
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.byIcon(Icons.send));
    await tester.pump();

    expect(directSendCount, 0);

    overlayController.dispose();
    audioRecorder.dispose();
  });

  testWidgets('locked Voice and Video Note overlays expose identical actions',
      (WidgetTester tester) async {
    final audioRecorder = AudioRecorderService(updateUI: (callback) => callback());
    final overlayController = ComposerRecordingOverlayController();

    Widget buildOverlay() => MaterialApp(
          home: Scaffold(
            body: MagicRecordingButton(
              audioRecorderService: audioRecorder,
              overlayController: overlayController,
              sendMessage: ({
                required String contentType,
                String? filePath,
                int? durationSeconds,
              }) {},
            ),
          ),
        );

    audioRecorder.isRecording = true;
    audioRecorder.isRecordingLocked = true;
    await tester.pumpWidget(buildOverlay());
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byIcon(Icons.pause), findsOneWidget);
    expect(find.byIcon(Icons.send), findsOneWidget);
    final voiceControlCount = find.byType(IconButton).evaluate().length;

    audioRecorder.isRecording = false;
    audioRecorder.isRecordingLocked = false;
    overlayController.updateVideoNote(
      isRecording: true,
      isLocked: true,
      dragPosition: 0,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    expect(find.byIcon(Icons.pause), findsOneWidget);
    expect(find.byIcon(Icons.send), findsOneWidget);
    expect(find.byType(IconButton).evaluate().length, voiceControlCount);

    overlayController.clearVideoNote();
    audioRecorder.dispose();
    overlayController.dispose();
  });
}
