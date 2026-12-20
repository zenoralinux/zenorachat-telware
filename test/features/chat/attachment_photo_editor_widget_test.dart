import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/attachment_photo_edit_models.dart';
import 'package:telware_cross_platform/features/chat/view/widget/attachment_photo_editor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('rebuilt photo editor exposes contextual Telegram-style tools', (tester) async {
    late Directory directory;
    late File file;

    // Filesystem and engine image work must run outside the widget test's
    // FakeAsync zone; otherwise codec/file futures can remain pending.
    await tester.runAsync(() async {
      directory = await Directory.systemTemp.createTemp('zenora-photo-editor-');
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 48, 48),
        Paint()..color = Colors.blue,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(48, 48);
      picture.dispose();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) throw StateError('Could not generate test source photo.');
      file = File('${directory.path}/source.png');
      await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
    });

    AttachmentPhotoEditDraft? savedDraft;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AttachmentPhotoEditor(
            filePath: file.path,
            initialDraft: AttachmentPhotoEditDraft.empty,
            onCancel: () {},
            onDone: (draft) => savedDraft = draft,
          ),
        ),
      ),
    );

    // Wait a bounded interval for the editor's asynchronous source decode.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    await tester.pump();

    for (final tool in <String>[
      'Crop',
      'Adjust',
      'Draw',
      'Text',
      'Sticker',
      'Blur',
      'Shapes',
    ]) {
      expect(find.text(tool), findsOneWidget, reason: 'Missing $tool tool');
    }

    await tester.tap(find.text('Adjust'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump();
    expect(find.text('Brightness'), findsOneWidget);
    expect(find.text('Exposure'), findsOneWidget);
    expect(find.text('Temperature'), findsOneWidget);
    expect(find.text('Vignette'), findsOneWidget);

    await tester.tap(find.text('Done'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump();
    expect(savedDraft, isNotNull);
    expect(savedDraft!.isValid, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => directory.delete(recursive: true));
  });
}
