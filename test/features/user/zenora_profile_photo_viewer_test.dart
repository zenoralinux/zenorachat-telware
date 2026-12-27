import 'dart:async';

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
}
