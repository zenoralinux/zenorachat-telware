import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/composer_recording_controls.dart';
import 'package:telware_cross_platform/features/chat/view/widget/slide_to_cancel_widget.dart';

void main() {
  test('Voice and Video Note apply the same cancel and lock gesture thresholds', () {
    expect(
      ComposerRecordingGesturePolicy.shouldCancel(const Offset(-101, 0)),
      isTrue,
    );
    expect(
      ComposerRecordingGesturePolicy.shouldCancel(const Offset(101, 0)),
      isFalse,
    );
    expect(
      ComposerRecordingGesturePolicy.shouldCancel(const Offset(-100, 0)),
      isFalse,
    );
    expect(
      ComposerRecordingGesturePolicy.shouldCancel(const Offset(-101, 0)),
      isTrue,
    );

    expect(
      ComposerRecordingGesturePolicy.shouldLock(const Offset(0, -101)),
      isTrue,
    );
    expect(
      ComposerRecordingGesturePolicy.shouldLock(const Offset(0, 101)),
      isFalse,
    );
    expect(
      ComposerRecordingGesturePolicy.shouldLock(const Offset(0, -100)),
      isFalse,
    );
    expect(
      ComposerRecordingGesturePolicy.shouldLock(const Offset(0, -101)),
      isTrue,
    );
  });

  testWidgets('unlocked Voice and Video capture share the slide-to-cancel row',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ComposerRecordingControls(
            elapsedText: '00:07',
            isLocked: false,
            isPaused: false,
            dragPosition: 0,
            onCancel: _noop,
            onPauseToggle: _noop,
            onFinish: _noop,
          ),
        ),
      ),
    );

    expect(find.text('00:07'), findsOneWidget);
    expect(find.text('Slide to cancel'), findsOneWidget);
    expect(find.text('CANCEL'), findsNothing);
  });

  testWidgets('slide-to-cancel respects the available narrow width',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 154,
            child: ComposerRecordingControls(
              elapsedText: '00:07',
              isLocked: false,
              isPaused: false,
              dragPosition: 0,
              onCancel: _noop,
              onPauseToggle: _noop,
              onFinish: _noop,
            ),
          ),
        ),
      ),
    );

    final slide = find.byType(SlideToCancelWidget);
    expect(slide, findsOneWidget);
    expect(tester.getSize(slide).width, lessThanOrEqualTo(154));
  });

  testWidgets('locked Voice and Video capture share cancel, pause and finish',
      (WidgetTester tester) async {
    var cancelled = false;
    var toggledPause = false;
    var finished = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ComposerRecordingControls(
            elapsedText: '00:12',
            isLocked: true,
            isPaused: false,
            dragPosition: 0,
            onCancel: () => cancelled = true,
            onPauseToggle: () => toggledPause = true,
            onFinish: () => finished = true,
          ),
        ),
      ),
    );

    expect(find.text('00:12'), findsOneWidget);
    expect(find.text('CANCEL'), findsOneWidget);
    expect(find.byTooltip('Pause recording'), findsOneWidget);
    expect(find.byTooltip('Finish recording'), findsOneWidget);

    await tester.tap(find.text('CANCEL'));
    await tester.tap(find.byTooltip('Pause recording'));
    await tester.tap(find.byTooltip('Finish recording'));

    expect(cancelled, isTrue);
    expect(toggledPause, isTrue);
    expect(finished, isTrue);
  });
}

void _noop() {}
