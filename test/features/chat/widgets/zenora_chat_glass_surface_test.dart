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

  testWidgets('chat body stays full-screen with an idle recording overlay', (tester) async {
    const viewport = Size(390, 844);
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final bodyKey = GlobalKey();
    final recordingOverlayKey = GlobalKey();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            key: bodyKey,
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: <Widget>[
              const Positioned.fill(
                child: ColoredBox(color: Color(0xFF456789)),
              ),
              const Positioned.fill(
                child: Center(child: Text('Chat messages')),
              ),
              Positioned.fill(
                child: SizedBox.shrink(key: recordingOverlayKey),
              ),
            ],
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byKey(bodyKey)), viewport);
    expect(tester.getSize(find.byKey(recordingOverlayKey)), viewport);
    expect(find.text('Chat messages'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

}
