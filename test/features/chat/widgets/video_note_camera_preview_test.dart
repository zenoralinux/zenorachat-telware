import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/video_note_camera_preview.dart';

void main() {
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
}
