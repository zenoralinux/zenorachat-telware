import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_alpha_skeleton.dart';

void main() {
  testWidgets('does not draw a fabricated shape without a local preview',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: StickerAlphaSkeleton(previewPath: null),
        ),
      ),
    );

    expect(find.byType(CustomPaint), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
