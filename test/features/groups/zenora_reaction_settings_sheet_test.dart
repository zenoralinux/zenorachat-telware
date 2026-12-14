import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/groups/view/widget/zenora_reaction_settings_sheet.dart';

void main() {
  testWidgets('all-emojis mode saves an empty allowlist and enabled state',
      (tester) async {
    bool? savedEnabled;
    List<String>? savedAllowlist;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  ZenoraReactionSettingsSheet.show(
                    context,
                    initialEnabled: true,
                    initialAllowedEmojis: const <String>['👍', '❤️'],
                    onSave: (enabled, allowlist) async {
                      savedEnabled = enabled;
                      savedAllowlist = allowlist;
                    },
                  );
                },
                child: const Text('Open reaction settings'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open reaction settings'));
    await tester.pumpAndSettle();
    expect(find.text('Selected emojis'), findsOneWidget);
    expect(find.text('👍'), findsOneWidget);
    expect(find.text('❤️'), findsOneWidget);

    await tester.tap(find.text('All emojis'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(savedEnabled, isTrue);
    expect(savedAllowlist, isEmpty);
    expect(find.text('Reactions'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selected mode cannot save an empty custom allowlist',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  ZenoraReactionSettingsSheet.show(
                    context,
                    initialEnabled: true,
                    initialAllowedEmojis: const <String>[],
                    onSave: (_, __) async {},
                  );
                },
                child: const Text('Open reaction settings'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open reaction settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Selected emojis'));
    await tester.pumpAndSettle();

    final saveButton = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(saveButton.onPressed, isNull);
    expect(
      find.text(
        'Choose at least one emoji. An empty list means all emojis are allowed.',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
