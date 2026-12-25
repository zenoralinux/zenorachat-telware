import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_list_media_preview.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_cached_media_preview.dart';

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

  testWidgets('normal chat-list previews use the persistent disk cache',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatListMediaPreview(
            imageUrls: const <String>[
              'https://miladalizadw.ir/telegram/api/media_download.php?path=photo-thumb.jpg',
            ],
            cacheKeys: const <String>['account-7-chat-list-photo-upload-42'],
          ),
        ),
      ),
    );
    await tester.pump();

    final cached = tester.widget<ZenoraCachedMediaPreview>(
      find.byType(ZenoraCachedMediaPreview),
    );
    expect(cached.cacheKey, 'account-7-chat-list-photo-upload-42');
    expect(cached.fallbackToNetwork, isFalse);
    expect(cached.url, contains('media_download.php'));
  });

}
