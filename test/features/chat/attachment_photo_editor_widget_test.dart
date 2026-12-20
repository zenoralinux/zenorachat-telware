import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/attachment_photo_edit_models.dart';
import 'package:telware_cross_platform/features/chat/view/widget/attachment_photo_editor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('rebuilt photo editor exposes contextual Telegram-style tools', (tester) async {
    late ui.Image sourceImage;
    // Prepare an already-decoded image outside FakeAsync. The editor still
    // uses its production decoder by default; injection keeps this widget
    // test deterministic and focused on the editing surface.
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 48, 48),
        Paint()..color = Colors.blue,
      );
      final picture = recorder.endRecording();
      sourceImage = await picture.toImage(48, 48);
      picture.dispose();
    });

    AttachmentPhotoEditDraft? savedDraft;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AttachmentPhotoEditor(
            filePath: 'injected-test-image',
            initialDraft: AttachmentPhotoEditDraft.empty,
            imageDecoder: (_) async => sourceImage,
            onCancel: () {},
            onDone: (draft) => savedDraft = draft,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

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
    expect(savedDraft, isNotNull);
    expect(savedDraft!.isValid, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
