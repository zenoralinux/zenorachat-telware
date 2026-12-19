import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/video_note_mode_toggle.dart';
import 'package:telware_cross_platform/core/view/widget/lottie_viewer.dart';

void main() {
  testWidgets(
    'mode tap is handled by the active child while long press stays a capture gesture',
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

      expect(find.byType(LottieViewer), findsOneWidget);
      await tester.tap(find.byType(LottieViewer));
      await tester.pumpAndSettle();

      expect(isVideoNoteMode, isTrue);
      expect(find.byIcon(Icons.videocam_rounded), findsOneWidget);
      expect(longPressCount, 0);

      await tester.longPress(find.byIcon(Icons.videocam_rounded));
      await tester.pump();

      expect(longPressCount, 1);
      expect(longPressUpCount, 1);

      await tester.tap(find.byIcon(Icons.videocam_rounded));
      await tester.pumpAndSettle();

      expect(isVideoNoteMode, isFalse);
      expect(find.byType(LottieViewer), findsOneWidget);
    },
  );
}
