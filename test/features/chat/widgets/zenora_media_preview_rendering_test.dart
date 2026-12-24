import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/view/widget/gif_media_preview.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_preview_effect.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_photo_message_widget.dart';

void main() {
  late Directory tempDirectory;
  late String localImagePath;

  setUp(() async {
    tempDirectory = await Directory.systemTemp.createTemp('zenora-preview-test-');
    localImagePath = '${tempDirectory.path}/preview.png';
    await File(localImagePath).writeAsBytes(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADUlEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC',
      ),
    );
  });

  tearDown(() async {
    if (await tempDirectory.exists()) {
      await tempDirectory.delete(recursive: true);
    }
  });

  testWidgets('downloaded local photo remains blurred in its chat bubble',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ZenoraPhotoMessageWidget(
              content: ImageContent(
                fileName: 'preview.png',
                filePath: localImagePath,
                mediaUrl: 'file://$localImagePath',
              ),
              messageKey: 'local-photo',
              senderName: 'Sender',
              timestamp: DateTime(2026, 12, 24),
              onDownloadTap: (_) {},
            ),
          ),
        ),
      ),
    );

    expect(find.byType(ImageFiltered), findsOneWidget);
    final effect = tester.widget<ZenoraMediaPreviewEffect>(
      find.byType(ZenoraMediaPreviewEffect),
    );
    expect(effect.blurSigma, 14);
    expect(effect.enabled, isTrue);
  });

  testWidgets('each local album photo gets its own preview filter',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ZenoraPhotoMessageWidget(
              content: ImageContent(
                mediaItems: <Map<String, dynamic>>[
                  <String, dynamic>{
                    'fileName': 'first.png',
                    'mime': 'image/png',
                    'filePath': localImagePath,
                  },
                  <String, dynamic>{
                    'fileName': 'second.png',
                    'mime': 'image/png',
                    'filePath': localImagePath,
                  },
                ],
              ),
              messageKey: 'local-album',
              senderName: 'Sender',
              timestamp: DateTime(2026, 12, 24),
              onDownloadTap: (_) {},
            ),
          ),
        ),
      ),
    );

    expect(find.byType(ImageFiltered), findsNWidgets(2));
  });

  testWidgets('local GIF frame remains blurred inside the chat bubble',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: GifMediaPreview(
              url: '',
              mime: 'image/gif',
              fileName: 'preview.gif',
              filePath: localImagePath,
            ),
          ),
        ),
      ),
    );

    expect(find.byType(ImageFiltered), findsOneWidget);
    final effect = tester.widget<ZenoraMediaPreviewEffect>(
      find.byType(ZenoraMediaPreviewEffect),
    );
    expect(effect.blurSigma, 11);
  });

  testWidgets('motion previews use a clearly visible Gaussian blur',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: ZenoraMediaPreviewEffect.motion(
            child: ColoredBox(color: Colors.blue),
          ),
        ),
      ),
    );

    expect(find.byType(ImageFiltered), findsOneWidget);
    final effect = tester.widget<ZenoraMediaPreviewEffect>(
      find.byType(ZenoraMediaPreviewEffect),
    );
    expect(effect.blurSigma, 11);
    expect(effect.saturation, 0.86);
  });
}
