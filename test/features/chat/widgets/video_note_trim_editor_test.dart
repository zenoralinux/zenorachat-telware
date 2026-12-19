import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/video_note_trim_editor.dart';

void main() {
  testWidgets('Video Note trim editor renders inline preview and Filmstrip controls',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VideoNoteTrimEditor(
            filePath: '',
            frames: const [],
            durationMilliseconds: 2400,
            startMilliseconds: 0,
            endMilliseconds: 2400,
            onRangeChanged: (_) {},
            onDiscard: () {},
            onSend: () async {},
          ),
        ),
      ),
    );
    // The preview deliberately contains an indeterminate loading indicator
    // until the local media controller is ready; pump one frame only.
    await tester.pump();

    expect(find.byKey(const ValueKey<String>('video-note-trim-toolbar')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('video-note-trim-preview')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('video-note-trim-filmstrip')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('video-note-trim-range')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('video-note-trim-discard')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('video-note-trim-send')), findsOneWidget);
  });
}
