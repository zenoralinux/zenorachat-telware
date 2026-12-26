import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_alpha_skeleton.dart';

void main() {
  testWidgets('keeps transparent space without a local preview',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: StickerAlphaSkeleton(previewPath: null),
        ),
      ),
    );

    final skeleton = find.byType(StickerAlphaSkeleton);
    expect(tester.getSize(skeleton), const Size(200, 200));
    expect(
      find.descendant(of: skeleton, matching: find.byType(Image)),
      findsNothing,
    );
    expect(
      find.descendant(of: skeleton, matching: find.byType(ShaderMask)),
      findsNothing,
    );
    expect(
      find.descendant(
        of: skeleton,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
  });
}
