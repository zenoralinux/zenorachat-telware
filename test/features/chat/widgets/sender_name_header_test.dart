import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sender_name_widget.dart';

void main() {
  testWidgets('keeps sender left and custom admin title at bubble right',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Directionality(
            textDirection: TextDirection.rtl,
            child: SizedBox(
              width: 280,
              child: SenderNameHeader(
                name: 'Group moderator',
                adminTitle: 'مدیر گروه',
                nameColor: Colors.blue,
                physicalLeftAlignment: true,
              ),
            ),
          ),
        ),
      ),
    );

    final nameRect = tester.getRect(find.text('Group moderator'));
    final titleRect = tester.getRect(find.text('مدیر گروه'));
    expect(nameRect.left, closeTo(0, 0.5));
    expect(titleRect.right, closeTo(280, 0.5));
    expect(nameRect.left, lessThan(titleRect.left));
    expect(tester.takeException(), isNull);
  });

  testWidgets('does not reserve a title slot when admin title is empty',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 240,
            child: SenderNameHeader(
              name: 'Member',
              nameColor: Colors.blue,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Member'), findsOneWidget);
    expect(find.text(''), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
