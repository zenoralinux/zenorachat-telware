import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/attachment_photo_edit_models.dart';
import 'package:telware_cross_platform/features/chat/view/widget/attachment_photo_editor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('rebuilt photo editor exposes contextual Telegram-style tools', (tester) async {
    final directory = await Directory.systemTemp.createTemp('zenora-photo-editor-');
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
    expect(data, isNotNull);
    final file = File('${directory.path}/source.png');
    await file.writeAsBytes(data!.buffer.asUint8List(), flush: true);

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
    await tester.pumpAndSettle();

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
    await tester.pumpAndSettle();
    expect(find.text('Brightness'), findsOneWidget);
    expect(find.text('Exposure'), findsOneWidget);
    expect(find.text('Temperature'), findsOneWidget);
    expect(find.text('Vignette'), findsOneWidget);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(savedDraft, isNotNull);
    expect(savedDraft!.isValid, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await directory.delete(recursive: true);
  });
}
