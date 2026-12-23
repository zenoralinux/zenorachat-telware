import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/stickerbot_inline_keyboard.dart';

void main() {
  testWidgets('renders every button in an inline keyboard row', (tester) async {
    final tapped = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: StickerBotInlineKeyboard(
                rows: <List<Map<String, String>>>[
                  <Map<String, String>>[
                    <String, String>{'text': 'First', 'data': 'first'},
                    <String, String>{'text': 'Second', 'data': 'second'},
                    <String, String>{'text': 'Third', 'data': 'third'},
                  ],
                ],
                onPressed: (data) async => tapped.add(data),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('First'), findsOneWidget);
    expect(find.text('Second'), findsOneWidget);
    expect(find.text('Third'), findsOneWidget);

    await tester.tap(find.text('Third'));
    await tester.pump();

    expect(tapped, <String>['third']);
  });
}
