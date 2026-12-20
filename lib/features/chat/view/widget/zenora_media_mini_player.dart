import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:just_audio/just_audio.dart';

import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_media_playback_focus.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_playback_service.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_voice_playback_service.dart';

/// Small Telegram-style media strip shown above every chat's message list.
/// Voice and Music keep their existing singleton players and only share this
/// presentation; Video Notes use their own floating circular PiP surface.
class ZenoraMediaMiniPlayer extends StatelessWidget {
  const ZenoraMediaMiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ZenoraActiveMediaKind?>(
      valueListenable: ZenoraMediaPlaybackFocus.activeKind,
      builder: (context, kind, _) {
        switch (kind) {
          case ZenoraActiveMediaKind.voice:
            return const _VoiceMiniPlayer();
          case ZenoraActiveMediaKind.music:
            return const _MusicMiniPlayer();
          case ZenoraActiveMediaKind.videoNote:
          case null:
            return const SizedBox.shrink();
        }
      },
    );
  }
}

class _VoiceMiniPlayer extends StatelessWidget {
  const _VoiceMiniPlayer();

  @override
  Widget build(BuildContext context) {
    final service = ZenoraVoicePlaybackService.instance;
    return ValueListenableBuilder<String?>(
      valueListenable: service.activeMessageKey,
      builder: (context, messageKey, _) {
        if (messageKey == null || messageKey.trim().isEmpty) {
          return const SizedBox.shrink();
        }
        final separator = messageKey.indexOf(':');
        if (separator <= 0 || separator >= messageKey.length - 1) {
          return const SizedBox.shrink();
        }
        final roomId = messageKey.substring(0, separator);
        final messageId = messageKey.substring(separator + 1);
        return StreamBuilder<Duration>(
          stream: service.positionStream,
          initialData: service.player.position,
          builder: (context, positionSnapshot) {
            return StreamBuilder<Duration?>(
              stream: service.durationStream,
              initialData: service.player.duration,
              builder: (context, durationSnapshot) {
                return StreamBuilder<PlayerState>(
                  stream: service.playerStateStream,
                  initialData: PlayerState(
                    service.player.playing
                        ? PlayerState.playing.processingState
                        : service.player.processingState,
                    service.player.playing,
                  ),
                  builder: (context, stateSnapshot) {
                    final position = positionSnapshot.data ?? Duration.zero;
                    final duration = durationSnapshot.data ?? Duration.zero;
                    final isPlaying = stateSnapshot.data?.playing ?? false;
                    return _MiniPlayerBar(
                      title: 'Voice message',
                      subtitle: _formatTime(position) +
                          ' / ' +
                          _formatTime(duration),
                      progress: _progress(position, duration),
                      isPlaying: isPlaying,
                      icon: Icons.graphic_eq_rounded,
                      onTap: () => _openMessage(context, roomId, messageId),
                      onToggle: () => unawaited(service.toggleActivePlayback()),
                      onClose: () => unawaited(service.stopPlayback()),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

class _MusicMiniPlayer extends StatelessWidget {
  const _MusicMiniPlayer();

  @override
  Widget build(BuildContext context) {
    final service = ZenoraMusicPlaybackService.instance;
    return ValueListenableBuilder<ZenoraMusicTrack?>(
      valueListenable: service.currentTrackNotifier,
      builder: (context, track, _) {
        if (track == null) return const SizedBox.shrink();
        return StreamBuilder<Duration>(
          stream: service.positionStream,
          initialData: service.player.position,
          builder: (context, positionSnapshot) {
            return StreamBuilder<Duration?>(
              stream: service.durationStream,
              initialData: service.player.duration,
              builder: (context, durationSnapshot) {
                return StreamBuilder<PlayerState>(
                  stream: service.playerStateStream,
                  initialData: PlayerState(
                    service.player.playing
                        ? PlayerState.playing.processingState
                        : service.player.processingState,
                    service.player.playing,
                  ),
                  builder: (context, stateSnapshot) {
                    final position = positionSnapshot.data ?? Duration.zero;
                    final duration = durationSnapshot.data ??
                        Duration(seconds: track.durationSeconds);
                    final isPlaying = stateSnapshot.data?.playing ?? false;
                    final subtitle = track.artist.trim().isNotEmpty
                        ? track.artist
                        : _formatTime(position) + ' / ' + _formatTime(duration);
                    return _MiniPlayerBar(
                      title: track.title.trim().isEmpty
                          ? 'Music'
                          : track.title,
                      subtitle: subtitle,
                      progress: _progress(position, duration),
                      isPlaying: isPlaying,
                      icon: Icons.music_note_rounded,
                      onTap: () => _openMessage(
                        context,
                        track.roomId,
                        track.messageId,
                      ),
                      onToggle: () => unawaited(service.togglePlayback()),
                      onClose: () => unawaited(service.stopPlayback()),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

class _MiniPlayerBar extends StatelessWidget {
  const _MiniPlayerBar({
    required this.title,
    required this.subtitle,
    required this.progress,
    required this.isPlaying,
    required this.icon,
    required this.onTap,
    required this.onToggle,
    required this.onClose,
  });

  final String title;
  final String subtitle;
  final double progress;
  final bool isPlaying;
  final IconData icon;
  final VoidCallback onTap;
  final VoidCallback onToggle;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Palette.trinary,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 54,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: isPlaying ? 'Pause' : 'Play',
                      onPressed: onToggle,
                      icon: Icon(
                        isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        color: Palette.primaryText,
                        size: 25,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(icon, size: 19, color: Palette.accent),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Palette.primaryText,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Palette.accentText,
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Close player',
                      onPressed: onClose,
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Palette.accentText,
                        size: 19,
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 2,
                  backgroundColor: Palette.primaryText.withOpacity(.07),
                  valueColor: const AlwaysStoppedAnimation<Color>(Palette.accent),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _openMessage(
  BuildContext context,
  String roomId,
  String messageId,
) async {
  if (roomId.trim().isEmpty) return;
  await context.push(
    Routes.chatScreen,
    extra: <String, Object>{
      'chat_id': roomId,
      'message_id': messageId,
    },
  );
}

double _progress(Duration position, Duration duration) {
  final total = duration.inMilliseconds;
  if (total <= 0) return 0;
  return (position.inMilliseconds / total).clamp(0.0, 1.0).toDouble();
}

String _formatTime(Duration value) {
  final seconds = value.inSeconds;
  final minutesPart = (seconds ~/ 60).toString().padLeft(2, '0');
  final secondsPart = (seconds % 60).toString().padLeft(2, '0');
  return '$minutesPart:$secondsPart';
}
