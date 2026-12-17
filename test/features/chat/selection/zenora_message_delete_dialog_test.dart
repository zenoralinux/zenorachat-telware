import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_message_delete_dialog.dart';

Future<void> _openDeleteDialog(
  WidgetTester tester, {
  required bool isPrivateChat,
  required ValueChanged<String?> onResult,
  int messageCount = 1,
  String counterpartName = 'Ali',
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () async {
                final result = await showZenoraMessageDeleteDialog(
                  context: context,
                  messageCount: messageCount,
                  isPrivateChat: isPrivateChat,
                  counterpartName: counterpartName,
                );
                onResult(result);
              },
              child: const Text('Open delete dialog'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open delete dialog'));
  await tester.pumpAndSettle();
}

void main() {
  group('Zenora message delete dialog', () {
    testWidgets('private chat uses the Zenora dialog and defaults to me',
        (tester) async {
      String? result;
      await _openDeleteDialog(
        tester,
        isPrivateChat: true,
        onResult: (value) => result = value,
      );

      expect(find.byType(Dialog), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Delete 1 message?'), findsOneWidget);
      expect(find.text('Also delete for Ali'), findsOneWidget);
      expect(find.text('Remove the message for both sides of this chat.'),
          findsOneWidget);

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(result, 'me');
    });

    testWidgets('checking Also delete for counterpart returns both',
        (tester) async {
      String? result;
      await _openDeleteDialog(
        tester,
        isPrivateChat: true,
        onResult: (value) => result = value,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('delete-for-both-option')),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(result, 'both');
    });

    testWidgets('group and channel style dialogs do not expose both scope',
        (tester) async {
      String? result;
      await _openDeleteDialog(
        tester,
        isPrivateChat: false,
        messageCount: 3,
        onResult: (value) => result = value,
      );

      expect(find.text('Delete 3 messages?'), findsOneWidget);
      expect(find.textContaining('Also delete for'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('delete-for-both-option')),
        findsNothing,
      );

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(result, 'me');
    });

    testWidgets('cancel returns null', (tester) async {
      String? result = 'not-closed';
      await _openDeleteDialog(
        tester,
        isPrivateChat: true,
        onResult: (value) => result = value,
      );

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(result, isNull);
    });

    testWidgets('empty counterpart name receives a safe fallback',
        (tester) async {
      await _openDeleteDialog(
        tester,
        isPrivateChat: true,
        counterpartName: '   ',
        onResult: (_) {},
      );

      expect(find.text('Also delete for the other person'), findsOneWidget);
    });
  });
}
