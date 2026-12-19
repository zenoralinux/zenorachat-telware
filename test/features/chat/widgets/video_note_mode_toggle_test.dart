import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/view/widget/lottie_viewer.dart';
import 'package:telware_cross_platform/features/chat/view/widget/video_note_mode_toggle.dart';

void main() {
  testWidgets(
    'voice and Video Note share one capture slot and long-press gesture surface',
    (WidgetTester tester) async {
      var isVideoNoteMode = false;
      var longPressCount = 0;
      var longPressUpCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (context, setState) => VideoNoteModeToggle(
                  isVideoNoteMode: isVideoNoteMode,
                  isStarting: false,
                  onToggleMode: () {
                    setState(() => isVideoNoteMode = !isVideoNoteMode);
                  },
                  onLongPress: () => longPressCount++,
                  onLongPressUp: () => longPressUpCount++,
                  onLongPressMoveUpdate: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final hitTarget = find.byKey(
        const ValueKey<String>('composer-capture-button-hit-target'),
      );
      expect(hitTarget, findsOneWidget);
      expect(tester.getSize(hitTarget), const Size(29, 29));
      expect(find.byType(LottieViewer), findsOneWidget);
      expect(find.byIcon(Icons.videocam_rounded), findsNothing);

      await tester.tap(find.byType(LottieViewer));
      await tester.pumpAndSettle();

      expect(isVideoNoteMode, isTrue);
      expect(tester.getSize(hitTarget), const Size(29, 29));
      expect(find.byType(LottieViewer), findsNothing);
      expect(find.byIcon(Icons.videocam_rounded), findsOneWidget);
      expect(longPressCount, 0);

      await tester.longPress(find.byIcon(Icons.videocam_rounded));
      await tester.pump();

      expect(longPressCount, 1);
      expect(longPressUpCount, 1);

      await tester.tap(find.byIcon(Icons.videocam_rounded));
      await tester.pumpAndSettle();

      expect(isVideoNoteMode, isFalse);
      expect(tester.getSize(hitTarget), const Size(29, 29));
      expect(find.byType(LottieViewer), findsOneWidget);
    },
  );

  testWidgets('capture-start spinner keeps the original shared slot size',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: VideoNoteModeToggle(
              isVideoNoteMode: true,
              isStarting: true,
              onToggleMode: () {},
              onLongPress: () {},
              onLongPressUp: () {},
              onLongPressMoveUpdate: (_) {},
            ),
          ),
        ),
      ),
    );

    final hitTarget = find.byKey(
      const ValueKey<String>('composer-capture-button-hit-target'),
    );
    expect(tester.getSize(hitTarget), const Size(29, 29));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
