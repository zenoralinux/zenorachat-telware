import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/view/widget/lottie_viewer.dart';
import 'package:telware_cross_platform/features/chat/view/widget/composer_recording_controls.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_recording_composer.dart';

void main() {
  Widget buildComposer({required bool videoMode}) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            child: ZenoraRecordingComposer(
              elapsedText: '00:12',
              isLocked: false,
              isPaused: false,
              dragPosition: 0,
              isVideoNoteMode: videoMode,
              isStarting: false,
              onCancel: () {},
              onPauseToggle: () {},
              onFinish: () {},
              onToggleMode: () {},
              onLongPress: () {},
              onLongPressUp: () {},
              onLongPressMoveUpdate: (_) {},
              emojiPicker: const SizedBox(
                key: ValueKey<String>('shared-composer-picker-slot'),
                height: 0,
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('voice and video use the same complete recording surface geometry',
      (WidgetTester tester) async {
    await tester.pumpWidget(buildComposer(videoMode: false));
    await tester.pump();

    final voiceSurface = find.byKey(
      const ValueKey<String>('zenora-shared-recording-composer-surface'),
    );
    expect(voiceSurface, findsOneWidget);
    expect(find.byType(ComposerRecordingControls), findsOneWidget);
    expect(find.byType(LottieViewer), findsNWidgets(2));
    expect(find.byIcon(Icons.videocam_rounded), findsNothing);
    final voiceSize = tester.getSize(voiceSurface);
    final voiceControlsSize = tester.getSize(
      find.byType(ComposerRecordingControls),
    );

    await tester.pumpWidget(buildComposer(videoMode: true));
    await tester.pump(const Duration(milliseconds: 200));

    final videoSurface = find.byKey(
      const ValueKey<String>('zenora-shared-recording-composer-surface'),
    );
    expect(videoSurface, findsOneWidget);
    expect(find.byType(ComposerRecordingControls), findsOneWidget);
    expect(find.byType(LottieViewer), findsOneWidget);
    expect(find.byIcon(Icons.videocam_rounded), findsOneWidget);
    expect(tester.getSize(videoSurface), voiceSize);
    expect(
      tester.getSize(find.byType(ComposerRecordingControls)),
      voiceControlsSize,
    );
    expect(
      find.byKey(const ValueKey<String>('shared-composer-picker-slot')),
      findsOneWidget,
    );
  });
}
