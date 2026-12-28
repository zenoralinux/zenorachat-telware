import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_playback_service.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_music_track_row.dart';

void main() {
  testWidgets('music overflow menu opens at a useful width and dispatches all actions',
      (tester) async {
    final actions = <String>[];
    const track = ZenoraMusicTrack(
      id: 'music-91-301',
      roomId: '91',
      messageId: '301',
      uploadId: 301,
      title: 'Night Drive',
      artist: 'Zenora Artist',
      fileName: 'night-drive.mp3',
      downloadUrl: '',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ZenoraMusicTrackRow(
            track: track,
            showOverflowMenu: true,
            onOverflowAction: actions.add,
          ),
        ),
      ),
    );

    final menuButton = tester.widget<PopupMenuButton<String>>(
      find.byType(PopupMenuButton<String>),
    );
    expect(menuButton.constraints?.minWidth, greaterThanOrEqualTo(180));
    expect(menuButton.constraints?.maxHeight, greaterThan(100));

    const options = <String, String>{
      'Save to Music': 'save',
      'Forward': 'forward',
      'Show in Chat': 'show_in_chat',
    };
    for (final option in options.entries) {
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      expect(find.text(option.key), findsOneWidget);
      await tester.tap(find.text(option.key));
      await tester.pumpAndSettle();
      expect(actions.last, option.value);
    }
  });
}
