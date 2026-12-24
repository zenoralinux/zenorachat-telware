import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_telegram_media_action.dart';

void main() {
  testWidgets('media action paints transfer and playback transitions', (tester) async {
    Widget render(
      ZenoraTelegramMediaActionType icon, {
      bool progress = false,
      double? value,
      bool viewer = false,
    }) =>
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: ZenoraTelegramMediaActionIcon(
                icon: icon,
                size: 64,
                glyphSize: 30,
                showProgress: progress,
                progress: value,
                viewerStyle: viewer,
              ),
            ),
          ),
        );

    await tester.pumpWidget(render(ZenoraTelegramMediaActionType.download));
    expect(find.byType(CustomPaint), findsOneWidget);
    await tester.pumpWidget(render(ZenoraTelegramMediaActionType.cancel, progress: true, value: .42));
    await tester.pump(const Duration(milliseconds: 450));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(render(ZenoraTelegramMediaActionType.pause));
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(render(ZenoraTelegramMediaActionType.download, progress: true, viewer: true));
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.takeException(), isNull);
  });
}
