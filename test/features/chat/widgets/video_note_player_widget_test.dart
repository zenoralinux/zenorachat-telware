import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/video_note_player_widget.dart';

void main() {
  testWidgets('renders an independent circular Video Note surface',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: VideoNotePlayerWidget(
              filePath: null,
              fileName: 'video-note.mp4',
              downloadUrl: '',
              thumbnailUrl: null,
              duration: 12,
              onDownloadTap: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(find.byType(VideoNotePlayerWidget), findsOneWidget);
    expect(find.byType(ClipOval), findsOneWidget);
    expect(tester.getSize(find.byType(ClipOval)), const Size(192, 192));
    expect(find.byIcon(Icons.download_rounded), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey<String>('video-note-center-action'))),
      const Size(56, 56),
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('00:12'), findsOneWidget);
  });
}
