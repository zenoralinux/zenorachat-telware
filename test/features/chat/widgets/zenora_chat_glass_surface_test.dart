import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_chat_glass_surface.dart';

void main() {
  testWidgets('soft glass surface composes a feathered backdrop halo', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              const ColoredBox(color: Color(0xFF456789)),
              Center(
                child: SizedBox(
                  width: 260,
                  height: 52,
                  child: ZenoraChatGlassSurface(
                    blurSigma: 24,
                    edgeFeather: 14,
                    borderRadius: BorderRadius.circular(999),
                    tint: const Color(0x88FFFFFF),
                    child: const Center(child: Text('Message')),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsNWidgets(2));
    expect(find.text('Message'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('standard glass surface keeps its single backdrop filter', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ZenoraChatGlassSurface(
              blurSigma: 20,
              tint: const Color(0x88FFFFFF),
              child: const Text('Pinned'),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.text('Pinned'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
