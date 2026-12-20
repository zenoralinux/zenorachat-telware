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


  testWidgets(
    'keeps the long-press recognizer alive while the composer enters recording state',
    (WidgetTester tester) async {
      var isRecording = false;
      var longPressCount = 0;
      var moveUpdateCount = 0;
      var longPressUpCount = 0;
      Offset? lastOffsetFromOrigin;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => Row(
                children: [
                  Expanded(
                    child: Text(isRecording ? 'Recording' : 'Message'),
                  ),
                  VideoNoteModeToggle(
                    isVideoNoteMode: true,
                    isStarting: isRecording,
                    onToggleMode: () {},
                    onLongPress: () {
                      longPressCount++;
                      setState(() => isRecording = true);
                    },
                    onLongPressUp: () => longPressUpCount++,
                    onLongPressMoveUpdate: (details) {
                      moveUpdateCount++;
                      lastOffsetFromOrigin = details.offsetFromOrigin;
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      final hitTarget = find.byKey(
        const ValueKey<String>('composer-capture-button-hit-target'),
      );
      final gesture = await tester.startGesture(tester.getCenter(hitTarget));
      await tester.pump(const Duration(milliseconds: 600));

      expect(isRecording, isTrue);
      expect(longPressCount, 1);
      expect(hitTarget, findsOneWidget);

      await gesture.moveBy(const Offset(-110, 0));
      await tester.pump();
      expect(moveUpdateCount, greaterThan(0));
      expect(lastOffsetFromOrigin!.dx, lessThan(-100));

      await gesture.up();
      await tester.pump();
      expect(longPressUpCount, 1);
    },
  );


  testWidgets(
    'reports upward swipe movement so Video Note lock can be triggered',
    (WidgetTester tester) async {
      Offset? lastOffsetFromOrigin;
      var moveUpdateCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: VideoNoteModeToggle(
                isVideoNoteMode: true,
                isStarting: false,
                onToggleMode: () {},
                onLongPress: () {},
                onLongPressUp: () {},
                onLongPressMoveUpdate: (details) {
                  moveUpdateCount++;
                  lastOffsetFromOrigin = details.offsetFromOrigin;
                },
              ),
            ),
          ),
        ),
      );

      final hitTarget = find.byKey(
        const ValueKey<String>('composer-capture-button-hit-target'),
      );
      final gesture = await tester.startGesture(tester.getCenter(hitTarget));
      await tester.pump(const Duration(milliseconds: 600));
      await gesture.moveBy(const Offset(0, -110));
      await tester.pump();

      expect(moveUpdateCount, greaterThan(0));
      expect(lastOffsetFromOrigin!.dy, lessThan(-100));

      await gesture.up();
      await tester.pump();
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
