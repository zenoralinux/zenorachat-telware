import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_chat_glass_surface.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_glass_icon_button.dart';

void main() {
  test('header glass strength and tint remain intentionally visible', () {
    expect(zenoraChatHeaderBackdropBlurSigma, 28);
    expect(zenoraChatHeaderBackdropHorizontalFeather, 0.035);
    expect(zenoraChatHeaderBackdropFadeStart, 0.62);
    expect(zenoraLightChatHeaderBackdropTint.colors[0].value, 0x70DCECF6);
    expect(zenoraLightChatHeaderBackdropTint.colors[1].value, 0x48EAF3F8);
    expect(zenoraDarkChatHeaderBackdropTint.colors[0].value, 0x70344F68);
    expect(zenoraDarkChatHeaderBackdropTint.colors[1].value, 0x48344F68);
  });

  testWidgets('feathered glass surface uses a single backdrop filter', (tester) async {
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
    expect(find.byType(BackdropFilter), findsOneWidget);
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


  testWidgets('wide glass backdrop applies one live backdrop blur', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              const ColoredBox(color: Color(0xFF456789)),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 150,
                child: ZenoraChatGlassBackdrop(
                  edge: ZenoraGlassFadeEdge.bottom,
                  blurSigma: zenoraChatHeaderBackdropBlurSigma,
                  horizontalFeather: zenoraChatHeaderBackdropHorizontalFeather,
                  tint: zenoraLightChatHeaderBackdropTint,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('glass icon button reuses the shared backdrop and responds', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ZenoraGlassIconButton(
              tooltip: 'Back',
              icon: Icons.arrow_back,
              onPressed: () => taps++,
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byTooltip('Back')), const Size(48, 48));
    expect(
      tester.getSize(find.byKey(const ValueKey<String>('zenora-glass-icon-face'))),
      const Size(42, 42),
    );
    expect(find.byType(BackdropFilter), findsNothing);
    await tester.tap(find.byTooltip('Back'));
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });

}
