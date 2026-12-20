import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/video_note_trim_editor.dart';

void main() {

  test('preview end detection stops exactly at or beyond selected range end', () {
    expect(
      videoNotePreviewReachedSelectionEnd(
        positionMilliseconds: 4999,
        endMilliseconds: 5000,
      ),
      isFalse,
    );
    expect(
      videoNotePreviewReachedSelectionEnd(
        positionMilliseconds: 5000,
        endMilliseconds: 5000,
      ),
      isTrue,
    );
    expect(
      videoNotePreviewReachedSelectionEnd(
        positionMilliseconds: 7400,
        endMilliseconds: 5000,
      ),
      isTrue,
    );
  });

  testWidgets('uses the compact Voice Trim capsule with video filmstrip handles',
      (WidgetTester tester) async {
    var previewed = false;
    var discarded = false;
    var sent = false;
    var changedStart = 1000;
    var changedEnd = 9000;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: VideoNoteTrimBar(
              durationMilliseconds: 10000,
              startMilliseconds: 1000,
              endMilliseconds: 9000,
              framePaths: const <String>[],
              positionMilliseconds: 3000,
              isPlaying: false,
              isPreparingPreview: false,
              previewAvailable: true,
              isSending: false,
              onStartChanged: (value) => changedStart = value,
              onEndChanged: (value) => changedEnd = value,
              onPreview: () => previewed = true,
              onDiscard: () => discarded = true,
              onSend: () => sent = true,
            ),
          ),
        ),
      ),
    );

    final editor = find.byKey(const ValueKey<String>('video-note-trim-editor'));
    expect(editor, findsOneWidget);
    expect(find.byKey(const ValueKey<String>('video-note-trim-filmstrip')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('video-note-trim-start-handle')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('video-note-trim-end-handle')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey<String>('video-note-trim-start-handle'))).width,
      greaterThanOrEqualTo(44),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey<String>('video-note-trim-end-handle'))).width,
      greaterThanOrEqualTo(44),
    );
    expect(find.byKey(const ValueKey<String>('video-note-trim-discard')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('video-note-trim-send')), findsOneWidget);
    expect(find.byType(ClipOval), findsNothing);
    expect(tester.getSize(editor).height, lessThan(90));

    await tester.tap(find.byKey(const ValueKey<String>('video-note-trim-preview-button')));
    expect(previewed, isTrue);

    await tester.drag(
      find.byKey(const ValueKey<String>('video-note-trim-start-handle')),
      const Offset(12, 0),
    );
    await tester.pump();
    expect(changedStart, greaterThan(1000));

    await tester.drag(
      find.byKey(const ValueKey<String>('video-note-trim-end-handle')),
      const Offset(12, 0),
    );
    await tester.pump();
    expect(changedEnd, greaterThan(9000));

    await tester.tap(find.byKey(const ValueKey<String>('video-note-trim-discard')));
    await tester.tap(find.byKey(const ValueKey<String>('video-note-trim-send')));
    expect(discarded, isTrue);
    expect(sent, isTrue);
  });

  testWidgets('disables trim and send interactions while preparing upload',
      (WidgetTester tester) async {
    var previewed = false;
    var discarded = false;
    var sent = false;
    var changedStart = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VideoNoteTrimBar(
            durationMilliseconds: 6000,
            startMilliseconds: 0,
            endMilliseconds: 6000,
            framePaths: const <String>[],
            positionMilliseconds: 0,
            isPlaying: false,
            isPreparingPreview: false,
            previewAvailable: true,
            isSending: true,
            onStartChanged: (_) => changedStart = true,
            onEndChanged: (_) {},
            onPreview: () => previewed = true,
            onDiscard: () => discarded = true,
            onSend: () => sent = true,
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey<String>('video-note-trim-preview-button')));
    await tester.tap(find.byKey(const ValueKey<String>('video-note-trim-discard')));
    await tester.tap(find.byKey(const ValueKey<String>('video-note-trim-send')));
    await tester.drag(
      find.byKey(const ValueKey<String>('video-note-trim-start-handle')),
      const Offset(10, 0),
    );
    await tester.pump();

    expect(previewed, isFalse);
    expect(discarded, isFalse);
    expect(sent, isFalse);
    expect(changedStart, isFalse);
  });

  testWidgets(
    'keeps draft actions and trim gesture enabled when frame extraction is pending',
    (WidgetTester tester) async {
      var discardCount = 0;
      var sendCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VideoNoteTrimEditor(
              filePath: '/video-note-frame-extraction-pending.mp4',
              durationMilliseconds: 8000,
              framePaths: const <String>[],
              startMilliseconds: 0,
              endMilliseconds: 8000,
              onRangeChanged: (_, __) {},
              onDiscard: () => discardCount++,
              onSend: () => sendCount++,
              // Frame extraction is optional draft decoration, not an upload.
              isSending: false,
            ),
          ),
        ),
      );
      await tester.pump();

      final discard = find.byKey(
        const ValueKey<String>('video-note-trim-discard'),
      );
      final send = find.byKey(
        const ValueKey<String>('video-note-trim-send'),
      );
      final filmstrip = find.byKey(
        const ValueKey<String>('video-note-trim-filmstrip'),
      );

      expect(discard, findsOneWidget);
      expect(send, findsOneWidget);
      expect(filmstrip, findsOneWidget);

      final discardInkWell = tester.widget<InkWell>(
        find.descendant(of: discard, matching: find.byType(InkWell)),
      );
      final sendInkWell = tester.widget<InkWell>(
        find.descendant(of: send, matching: find.byType(InkWell)),
      );
      final filmstripGestures = tester.widgetList<GestureDetector>(
        find.descendant(
          of: filmstrip,
          matching: find.byType(GestureDetector),
        ),
      );

      expect(discardInkWell.onTap, isNotNull);
      expect(sendInkWell.onTap, isNotNull);
      expect(
        filmstripGestures.any(
          (gesture) =>
              gesture.onHorizontalDragStart != null &&
              gesture.onHorizontalDragUpdate != null,
        ),
        isTrue,
      );

      await tester.tap(discard);
      await tester.pump();
      await tester.tap(send);
      await tester.pump();

      expect(discardCount, 1);
      expect(sendCount, 1);
    },
  );

}
