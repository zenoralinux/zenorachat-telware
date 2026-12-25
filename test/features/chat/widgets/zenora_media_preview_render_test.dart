import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_preview_effect.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_photo_message_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_viewer.dart';
import 'package:telware_cross_platform/features/chat/view/widget/gif_media_preview.dart';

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

  testWidgets('Media Viewer blurs static photo previews but not a local full image',
      (tester) async {
    final localFile = await _createTempImageFile(
      tester,
      directoryPrefix: 'zenora-viewer-full-photo-',
      fileName: 'viewer-full-photo.png',
    );

    Widget viewer({required String filePath}) => MaterialApp(
          home: ZenoraMediaViewer(
            key: ValueKey<String>(filePath),
            items: <Map<String, dynamic>>[
              <String, dynamic>{
                'uploadId': 12,
                'fileName': 'viewer-photo.jpg',
                'mime': 'image/jpeg',
                'mediaKind': 'photo',
                'thumbnailUrl': 'https://example.test/viewer-photo-preview.jpg',
                'filePath': filePath,
              },
            ],
            initialIndex: 0,
            caption: '',
            senderName: 'Test',
            timestamp: DateTime.utc(2026, 12, 24),
            messageKey: 'viewer-preview-test',
          ),
        );

    await tester.pumpWidget(viewer(filePath: ''));
    expect(find.byType(ImageFiltered), findsOneWidget);

    await tester.pumpWidget(viewer(filePath: localFile.path));
    expect(find.byType(ImageFiltered), findsNothing);

    final pageViewSize = tester.getSize(find.byType(PageView));
    final interactiveViewerSize = tester.getSize(find.byType(InteractiveViewer));
    expect(interactiveViewerSize, pageViewSize);
  });

  testWidgets('Media Viewer blurs video posters with the shared motion effect',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ZenoraMediaViewer(
          items: <Map<String, dynamic>>[
            <String, dynamic>{
              'uploadId': 13,
              'fileName': 'viewer-video.mp4',
              'mime': 'video/mp4',
              'mediaKind': 'video',
              'thumbnailUrl': 'https://example.test/viewer-video-poster.jpg',
              'filePath': '',
            },
          ],
          initialIndex: 0,
          caption: '',
          senderName: 'Test',
          timestamp: DateTime.utc(2026, 12, 24),
          messageKey: 'viewer-video-preview-test',
        ),
      ),
    );

    expect(find.byType(ImageFiltered), findsOneWidget);
    expect(find.byType(InteractiveViewer), findsOneWidget);
  });

  testWidgets('video-backed GIF metadata still labels the media as GIF',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 280,
            height: 180,
            child: GifMediaPreview(
              url: 'https://example.test/animation.mp4',
              mime: 'video/mp4',
              fileName: 'animation.mp4',
              sizeBytes: 2 * 1024 * 1024,
              manualDownload: true,
            ),
          ),
        ),
      ),
    );

    expect(find.text('GIF  ·  2.0 MB'), findsOneWidget);
    expect(find.textContaining('VIDEO'), findsNothing);
  });

}
