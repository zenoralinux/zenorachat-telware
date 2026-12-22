import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_media_playback_focus.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_playback_service.dart';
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

  testWidgets('tapping the music mini-player opens its music player destination',
      (tester) async {
    final service = ZenoraMusicPlaybackService.instance;
    service.currentTrackNotifier.value = const ZenoraMusicTrack(
      id: 'music-42',
      roomId: '42',
      messageId: '42',
      title: 'Test track',
      artist: 'Test artist',
      fileName: 'test-track.mp3',
      downloadUrl: 'https://example.invalid/test-track.mp3',
    );
    ZenoraMediaPlaybackFocus.activeKind.value = ZenoraActiveMediaKind.music;

    String? openedRoomId;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ZenoraMediaMiniPlayer(
            onOpenMusicPlayer: (roomId) async {
              openedRoomId = roomId;
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Test track'));
    await tester.pump();

    expect(openedRoomId, '42');

    ZenoraMediaPlaybackFocus.activeKind.value = null;
    service.currentTrackNotifier.value = null;
  });
}
