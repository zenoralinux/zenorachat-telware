import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:telware_cross_platform/features/chat/view/widget/video_note_player_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_telegram_media_action.dart';

void main() {
  setUp(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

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
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is ZenoraTelegramMediaActionIcon &&
            widget.icon == ZenoraTelegramMediaActionType.download &&
            !widget.showProgress,
      ),
      findsOneWidget,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey<String>('video-note-center-action'))),
      const Size(56, 56),
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('00:12'), findsOneWidget);
  });
  testWidgets('shows upload progress and exposes cancel from the round bubble',
      (WidgetTester tester) async {
    var cancelled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: VideoNotePlayerWidget(
              filePath: null,
              fileName: 'video-note.mp4',
              downloadUrl: '',
              duration: 7,
              isUploading: true,
              uploadProgress: .42,
              onCancelUpload: () => cancelled = true,
              onDownloadTap: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(find.byType(ClipOval), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is ZenoraTelegramMediaActionIcon &&
            widget.icon == ZenoraTelegramMediaActionType.cancel &&
            widget.showProgress &&
            (widget.progress! - .42).abs() < .001,
      ),
      findsOneWidget,
    );
    expect(
      tester.widget<IconButton>(
        find.byKey(const ValueKey<String>('video-note-center-action')),
      ).onPressed,
      isNotNull,
    );
    await tester.tapAt(tester.getCenter(find.byKey(const ValueKey<String>('video-note-center-action'))));
    await tester.pump();
    expect(cancelled, isTrue);
  });

  testWidgets('failed video-note upload shows a non-interactive error state',
      (WidgetTester tester) async {
    var retried = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: VideoNotePlayerWidget(
              filePath: null,
              fileName: 'video-note.mp4',
              downloadUrl: '',
              duration: 7,
              uploadFailed: true,
              uploadError: 'NETWORK_TIMEOUT',
              onRetryUpload: () => retried = true,
              onDownloadTap: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is ZenoraTelegramMediaActionIcon &&
            widget.icon == ZenoraTelegramMediaActionType.error,
      ),
      findsOneWidget,
    );
    expect(
      tester.widget<IconButton>(
        find.byKey(const ValueKey<String>('video-note-center-action')),
      ).onPressed,
      isNull,
    );
    await tester.tapAt(
      tester.getCenter(
        find.byKey(const ValueKey<String>('video-note-center-action')),
      ),
    );
    await tester.pump();
    expect(retried, isFalse);
    expect(find.text('NETWORK_TIMEOUT'), findsOneWidget);
  });


  testWidgets('a downloaded paused Video Note does not show a download icon',
      (WidgetTester tester) async {
    late Directory directory;
    late File file;
    await tester.runAsync(() async {
      directory = await Directory.systemTemp.createTemp('zenora-video-note-local-');
      file = File('${directory.path}/downloaded-note.mp4');
      await file.writeAsBytes(<int>[0, 1, 2, 3, 4]);
    });

    addTearDown(() async {
      await tester.runAsync(() async {
        if (await directory.exists()) {
          await directory.delete(recursive: true);
        }
      });
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: VideoNotePlayerWidget(
              filePath: file.path,
              fileName: 'downloaded-note.mp4',
              downloadUrl: 'https://example.test/downloaded-note.mp4',
              thumbnailUrl: null,
              duration: 12,
              onDownloadTap: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is ZenoraTelegramMediaActionIcon &&
            widget.icon == ZenoraTelegramMediaActionType.download &&
            !widget.showProgress,
      ),
      findsNothing,
    );
  });

}
