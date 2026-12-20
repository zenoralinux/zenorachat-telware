import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_media_playback_focus.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_media_mini_player.dart';

void main() {
  testWidgets('keeps the chat mini-player hidden when no audio owns focus',
      (tester) async {
    ZenoraMediaPlaybackFocus.activeKind.value = null;

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ZenoraMediaMiniPlayer(),
        ),
      ),
    );

    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('Voice message'), findsNothing);
  });
}
