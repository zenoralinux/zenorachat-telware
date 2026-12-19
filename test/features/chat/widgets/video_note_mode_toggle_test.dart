import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/video_note_mode_toggle.dart';

void main() {
  testWidgets(
    'voice and Video Note share one capture button hit target and gesture surface',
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
      expect(tester.getSize(hitTarget), const Size(48, 48));
      expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
      expect(find.byIcon(Icons.videocam_rounded), findsNothing);

      await tester.tap(find.byIcon(Icons.mic_rounded));
      await tester.pumpAndSettle();

      expect(isVideoNoteMode, isTrue);
      expect(tester.getSize(hitTarget), const Size(48, 48));
      expect(find.byIcon(Icons.videocam_rounded), findsOneWidget);
      expect(find.byIcon(Icons.mic_rounded), findsNothing);
      expect(longPressCount, 0);

      await tester.longPress(find.byIcon(Icons.videocam_rounded));
      await tester.pump();

      expect(longPressCount, 1);
      expect(longPressUpCount, 1);

      await tester.tap(find.byIcon(Icons.videocam_rounded));
      await tester.pumpAndSettle();

      expect(isVideoNoteMode, isFalse);
      expect(tester.getSize(hitTarget), const Size(48, 48));
      expect(find.byIcon(Icons.mic_rounded), findsOneWidget);
    },
  );

  testWidgets('capture-start spinner keeps the same shared hit-target size',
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
    expect(tester.getSize(hitTarget), const Size(48, 48));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
