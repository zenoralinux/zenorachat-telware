import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_list_media_preview.dart';

void main() {
  testWidgets('video-note media preview is clipped to a circle',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatListMediaPreview(
            imageUrls: const <String>['https://example.test/video-note.jpg'],
            isCircular: true,
            loadBytes: (_) async => null,
          ),
        ),
      ),
    );

    expect(find.byType(ClipOval), findsOneWidget);
    expect(find.byType(ClipRRect), findsNothing);
  });

  testWidgets('ordinary media preview uses a compact rounded square',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatListMediaPreview(
            imageUrls: const <String>['https://example.test/video.jpg'],
            loadBytes: (_) async => null,
          ),
        ),
      ),
    );

    expect(find.byType(ClipRRect), findsOneWidget);
    expect(find.byType(ClipOval), findsNothing);
  });

  testWidgets('album preview uses compact tiles and a remaining-count badge',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatListMediaPreview(
            imageUrls: const <String>[
              'https://example.test/one.jpg',
              'https://example.test/two.jpg',
              'https://example.test/three.jpg',
            ],
            totalCount: 5,
            loadBytes: (_) async => null,
          ),
        ),
      ),
    );

    expect(find.byType(ClipRRect), findsNWidgets(3));
    expect(find.text('+3'), findsOneWidget);
  });
}
