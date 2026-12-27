import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/user/view/widget/zenora_profile_photo_viewer.dart';

void main() {
  testWidgets(
    'photo viewer is visible while room gallery metadata is still loading',
    (tester) async {
      final result = Completer<List<Map<String, dynamic>>>();
      var loadCalls = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ZenoraProfilePhotoViewer(
              photos: const <Map<String, dynamic>>[],
              initialIndex: 0,
              title: 'Release Test Group',
              ownerId: 42,
              isOwnProfile: false,
              canManagePhotos: false,
              loadPhotos: () {
                loadCalls++;
                return result.future;
              },
            ),
          ),
        ),
      );
      await tester.pump();

      expect(loadCalls, 1);
      expect(find.text('Release Test Group'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      result.complete(const <Map<String, dynamic>>[]);
      await tester.pumpAndSettle();

      expect(find.text('No profile photos'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    },
  );

  testWidgets(
    'initial photo preview expands to the available viewer viewport',
    (tester) async {
      tester.view.physicalSize = const Size(900, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final pendingGallery = Completer<List<Map<String, dynamic>>>();
      const onePixelPng =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lS8AAAAASUVORK5CYII=';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ZenoraProfilePhotoViewer(
              photos: const <Map<String, dynamic>>[],
              initialIndex: 0,
              title: 'Viewport Test',
              ownerId: 42,
              isOwnProfile: false,
              canManagePhotos: false,
              initialPreviewBytes: base64Decode(onePixelPng),
              loadPhotos: () => pendingGallery.future,
            ),
          ),
        ),
      );
      await tester.pump();

      final viewport = find.byKey(
        const ValueKey<String>('zenora-profile-photo-viewport'),
      );
      expect(viewport, findsOneWidget);
      final viewportSize = tester.getSize(viewport);
      expect(viewportSize.width, greaterThan(700));
      expect(viewportSize.height, greaterThan(250));
      expect(find.byType(InteractiveViewer), findsOneWidget);

      pendingGallery.complete(const <Map<String, dynamic>>[]);
      await tester.pump();
      await tester.pump();
    },
  );
}
