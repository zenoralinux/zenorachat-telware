import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_media_playback_focus.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_video_note_playback_service.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_video_note_pip_overlay.dart';

void main() {
  testWidgets('does not render a floating Video Note without an active session',
      (tester) async {
    ZenoraMediaPlaybackFocus.activeKind.value = null;
    ZenoraVideoNotePlaybackService.instance.sessionNotifier.value = null;

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ZenoraVideoNotePipOverlay(),
        ),
      ),
    );

    expect(find.byKey(const ValueKey<String>('zenora-video-note-pip')), findsNothing);
  });
}
