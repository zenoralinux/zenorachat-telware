import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_chat_glass_surface.dart';

void main() {
  testWidgets('glass surface clips and blurs one shared child region',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ZenoraChatGlassSurface(
              fillColor: Colors.black.withOpacity(.5),
              strokeColor: Colors.white.withOpacity(.2),
              child: const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Glass chrome'),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.byType(ClipRRect), findsOneWidget);
    expect(find.text('Glass chrome'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
