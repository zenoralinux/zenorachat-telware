import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/video_note_camera_preview.dart';

void main() {
  testWidgets('renders the circular Video Note viewfinder above the composer',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: VideoNoteCameraPreview(
            controller: null,
            progress: .25,
            isStarting: true,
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
  });
}
