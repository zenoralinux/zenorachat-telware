import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/voice_trim_editor.dart';

void main() {
  Widget buildEditor({
    required ValueChanged<RangeValues> onRangeChanged,
    VoidCallback? onDiscard,
    VoidCallback? onSend,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            child: VoiceTrimEditor(
              filePath: '',
              waveform: List<double>.generate(
                52,
                (index) => .2 + (index % 7) / 10,
              ),
              durationMilliseconds: 10000,
              startMilliseconds: 0,
              endMilliseconds: 10000,
              onRangeChanged: onRangeChanged,
              onDiscard: onDiscard ?? () {},
              onSend: onSend ?? () {},
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('trim is rendered as a compact Telegram-style action bar',
      (tester) async {
    await tester.pumpWidget(
      buildEditor(onRangeChanged: (_) {}),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('voice-trim-toolbar')), findsOneWidget);
    expect(find.byKey(const ValueKey('voice-trim-trash')), findsOneWidget);
    expect(find.byKey(const ValueKey('voice-trim-waveform')), findsOneWidget);
    expect(find.byKey(const ValueKey('voice-trim-preview-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('voice-trim-send')), findsOneWidget);
    expect(find.byKey(const ValueKey('voice-trim-start-handle')), findsOneWidget);
    expect(find.byKey(const ValueKey('voice-trim-end-handle')), findsOneWidget);
    expect(find.text('Trim voice message'), findsNothing);
    expect(find.text('Discard'), findsNothing);
    expect(find.text('Send'), findsNothing);
  });

  testWidgets('dragging the end handle trims directly on the waveform',
      (tester) async {
    RangeValues? changedRange;
    await tester.pumpWidget(
      buildEditor(onRangeChanged: (range) => changedRange = range),
    );
    await tester.pump();

    await tester.drag(
      find.byKey(const ValueKey('voice-trim-end-handle')),
      const Offset(-75, 0),
    );
    await tester.pump();

    expect(changedRange, isNotNull);
    expect(changedRange!.start, 0);
    expect(changedRange!.end, lessThan(10000));
    expect(changedRange!.end, greaterThan(250));
  });

  testWidgets('dragging the start handle cannot cross the end handle',
      (tester) async {
    RangeValues? changedRange;
    await tester.pumpWidget(
      buildEditor(onRangeChanged: (range) => changedRange = range),
    );
    await tester.pump();

    await tester.drag(
      find.byKey(const ValueKey('voice-trim-start-handle')),
      const Offset(500, 0),
    );
    await tester.pump();

    expect(changedRange, isNotNull);
    expect(changedRange!.start, lessThan(changedRange!.end));
    expect(changedRange!.end - changedRange!.start, greaterThanOrEqualTo(250));
  });

  testWidgets('trash and paper-plane actions preserve discard and send behavior',
      (tester) async {
    var discarded = false;
    var sent = false;
    await tester.pumpWidget(
      buildEditor(
        onRangeChanged: (_) {},
        onDiscard: () => discarded = true,
        onSend: () => sent = true,
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('voice-trim-trash')));
    await tester.tap(find.byKey(const ValueKey('voice-trim-send')));
    expect(discarded, isTrue);
    expect(sent, isTrue);
  });
}
