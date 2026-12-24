import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_preview_effect.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_photo_message_widget.dart';

const _onePixelPng = <int>[
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82,
  0, 0, 0, 1, 0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137,
  0, 0, 0, 13, 73, 68, 65, 84, 120, 156, 99, 248, 207, 192, 240,
  31, 0, 5, 0, 1, 255, 137, 153, 61, 29, 0, 0, 0, 0, 73, 69,
  78, 68, 174, 66, 96, 130,
];

Future<File> _createTempImageFile(
  WidgetTester tester, {
  required String directoryPrefix,
  required String fileName,
}) async {
  late Directory directory;
  late File file;

  // File-system futures must run outside the widget test's FakeAsync zone.
  await tester.runAsync(() async {
    directory = await Directory.systemTemp.createTemp(directoryPrefix);
    file = File('${directory.path}/$fileName');
    await file.writeAsBytes(_onePixelPng);
  });

  addTearDown(() async {
    await tester.runAsync(() async {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    });
  });

  return file;
}

void main() {
  Widget buildPhotoMessage(ImageContent content) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 320,
            child: ZenoraPhotoMessageWidget(
              content: content,
              messageKey: 'preview-test',
              senderName: 'Test',
              timestamp: DateTime.utc(2026, 12, 24),
              roomId: 1,
              messageId: 1,
              onDownloadTap: (_) {},
            ),
          ),
        ),
      ),
    );
  }

  Map<String, dynamic> photoItem({String? filePath}) => <String, dynamic>{
        'uploadId': 1,
        'fileName': 'photo.jpg',
        'mime': 'image/jpeg',
        'mediaKind': 'photo',
        'previewUrl': '',
        'thumbnailUrl': 'https://example.test/legacy-photo-thumbnail.jpg',
        'filePath': filePath ?? '',
      };

  testWidgets(
    'single photo blurs its rendered fallback thumbnail when previewUrl is blank',
    (tester) async {
      await tester.pumpWidget(buildPhotoMessage(
        ImageContent(mediaItems: <Map<String, dynamic>>[photoItem()]),
      ));

      expect(find.byType(ImageFiltered), findsOneWidget);
    },
  );

  testWidgets('album photo tiles use the shared preview effect', (tester) async {
    await tester.pumpWidget(buildPhotoMessage(
      ImageContent(
        mediaItems: <Map<String, dynamic>>[
          photoItem(),
          <String, dynamic>{
            ...photoItem(),
            'uploadId': 2,
            'fileName': 'second.jpg',
          },
        ],
      ),
    ));

    expect(find.byType(ImageFiltered), findsNWidgets(2));
    expect(find.byType(ZenoraMediaPreviewEffect), findsNWidgets(2));
  });

  testWidgets('downloaded video in an album keeps its static poster blurred', (tester) async {
    final localFile = await _createTempImageFile(
      tester,
      directoryPrefix: 'zenora-preview-test-',
      fileName: 'downloaded-video-placeholder.png',
    );

    await tester.pumpWidget(buildPhotoMessage(
      ImageContent(
        mediaItems: <Map<String, dynamic>>[
          <String, dynamic>{
            'uploadId': 5,
            'fileName': 'clip.mp4',
            'mime': 'video/mp4',
            'mediaKind': 'video',
            'previewUrl': '',
            'thumbnailUrl': 'https://example.test/video-poster.jpg',
            'filePath': localFile.path,
          },
          photoItem(),
        ],
      ),
    ));

    expect(find.byType(ImageFiltered), findsNWidgets(2));
  });

  testWidgets('a locally rendered full photo is not blurred', (tester) async {
    final localFile = await _createTempImageFile(
      tester,
      directoryPrefix: 'zenora-full-photo-test-',
      fileName: 'full-photo.png',
    );

    await tester.pumpWidget(buildPhotoMessage(
      ImageContent(
        filePath: localFile.path,
        mediaItems: <Map<String, dynamic>>[photoItem()],
      ),
    ));

    expect(find.byType(ImageFiltered), findsNothing);
    expect(find.byType(Image), findsOneWidget);
  });
}
