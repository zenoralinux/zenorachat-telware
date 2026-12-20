import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/video_note_camera_preview.dart';

void main() {

  test('uses the same orientation precedence as CameraPreview', () {
    expect(
      videoNoteApplicablePreviewOrientation(
        isRecordingVideo: true,
        recordingOrientation: DeviceOrientation.portraitUp,
        deviceOrientation: DeviceOrientation.landscapeLeft,
      ),
      DeviceOrientation.portraitUp,
    );
    expect(
      videoNoteApplicablePreviewOrientation(
        isRecordingVideo: false,
        previewPauseOrientation: DeviceOrientation.portraitDown,
        lockedCaptureOrientation: DeviceOrientation.landscapeLeft,
        deviceOrientation: DeviceOrientation.landscapeRight,
      ),
      DeviceOrientation.portraitDown,
    );
    expect(
      videoNoteApplicablePreviewOrientation(
        isRecordingVideo: false,
        lockedCaptureOrientation: DeviceOrientation.landscapeLeft,
        deviceOrientation: DeviceOrientation.portraitUp,
      ),
      DeviceOrientation.landscapeLeft,
    );
  });


  test('camera preview ratio follows CameraPreview orientation', () {
    expect(
      videoNoteOrientedPreviewAspectRatio(
        cameraAspectRatio: 16 / 9,
        deviceOrientation: DeviceOrientation.portraitUp,
      ),
      closeTo(9 / 16, 0.0001),
    );
    expect(
      videoNoteOrientedPreviewAspectRatio(
        cameraAspectRatio: 16 / 9,
        deviceOrientation: DeviceOrientation.landscapeLeft,
      ),
      closeTo(16 / 9, 0.0001),
    );
    expect(
      videoNoteOrientedPreviewAspectRatio(
        cameraAspectRatio: 0,
        deviceOrientation: DeviceOrientation.portraitUp,
      ),
      1.0,
    );
  });

  testWidgets('renders a floating transparent circular viewfinder and switch action',
      (WidgetTester tester) async {
    var switchCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VideoNoteCameraPreview(
            controller: null,
            progress: .25,
            isStarting: true,
            canSwitchCamera: true,
            onSwitchCamera: () => switchCount++,
          ),
        ),
      ),
    );

    final viewfinder = find.byKey(
      const ValueKey<String>('video-note-camera-viewfinder'),
    );
    expect(viewfinder, findsOneWidget);
    expect(find.byType(ClipOval), findsOneWidget);
    expect(tester.getSize(viewfinder), const Size(184, 184));
    expect(find.byType(CircularProgressIndicator), findsNWidgets(2));
    expect(find.byIcon(Icons.cameraswitch_rounded), findsOneWidget);
    expect(
      find.descendant(of: viewfinder, matching: find.byType(ColoredBox)),
      findsNothing,
    );

    await tester.tap(find.byIcon(Icons.cameraswitch_rounded));
    expect(switchCount, 1);
  });

  testWidgets('keeps the circular media surface unpainted when no camera is ready',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: VideoNoteCircularPreview(
              key: ValueKey<String>('standalone-transparent-video-circle'),
              child: null,
            ),
          ),
        ),
      ),
    );

    final circle = find.byKey(
      const ValueKey<String>('standalone-transparent-video-circle'),
    );
    expect(circle, findsOneWidget);
    expect(find.byType(ClipOval), findsOneWidget);
    expect(find.byType(ColoredBox), findsNothing);
    expect(find.byType(Container), findsNothing);
  });
  testWidgets('keeps preview outside the composer background as a sibling layer',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VideoNoteFloatingPreviewLayout(
            preview: const SizedBox(
              key: ValueKey<String>('test-floating-preview'),
              width: 184,
              height: 184,
            ),
            controls: const ColoredBox(
              key: ValueKey<String>('test-composer-background'),
              color: Colors.red,
              child: SizedBox(height: 52),
            ),
          ),
        ),
      ),
    );

    final layout = tester.widget<Column>(
      find.byKey(const ValueKey<String>('video-note-floating-preview-layout')),
    );
    expect(layout.children, hasLength(2));
    expect(
      layout.children[0].key,
      const ValueKey<String>('video-note-floating-preview-layer'),
    );
    expect(
      layout.children[1].key,
      const ValueKey<String>('video-note-floating-controls-layer'),
    );
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey<String>('test-floating-preview')),
        matching: find.byKey(const ValueKey<String>('test-composer-background')),
      ),
      findsNothing,
    );
    expect(layout.crossAxisAlignment, CrossAxisAlignment.stretch);
  });

}
