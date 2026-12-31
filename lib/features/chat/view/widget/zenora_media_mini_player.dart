import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:just_audio/just_audio.dart';

import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_media_playback_focus.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_playback_service.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_video_note_playback_service.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_voice_playback_service.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_music_message_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_chat_glass_surface.dart';

typedef ZenoraMediaMessageOpener = Future<void> Function(
  String roomId,
  String messageId,
);

typedef ZenoraMusicPlayerOpener = Future<void> Function(String roomId);

/// Compact app-wide media strip. It borrows the active service player for
/// every media kind; this widget never creates another audio/video decoder.
class ZenoraMediaMiniPlayer extends StatelessWidget {
  const ZenoraMediaMiniPlayer({
    super.key,
    this.onOpenMessage,
    this.onOpenMusicPlayer,
  });

  final ZenoraMediaMessageOpener? onOpenMessage;
  final ZenoraMusicPlayerOpener? onOpenMusicPlayer;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ZenoraActiveMediaKind?>(
      valueListenable: ZenoraMediaPlaybackFocus.activeKind,
      builder: (context, kind, _) {
        switch (kind) {
          case ZenoraActiveMediaKind.voice:
            return _VoiceMiniPlayer(onOpenMessage: onOpenMessage);
          case ZenoraActiveMediaKind.music:
            return _MusicMiniPlayer(onOpenPlayer: onOpenMusicPlayer);
          case ZenoraActiveMediaKind.videoNote:
            return _VideoNoteMiniPlayer(onOpenMessage: onOpenMessage);
          case null:
            return const SizedBox.shrink();
        }
      },
    );
  }
}

class _VoiceMiniPlayer extends StatelessWidget {
  const _VoiceMiniPlayer({this.onOpenMessage});

  final ZenoraMediaMessageOpener? onOpenMessage;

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
                    service.player.playing,
                    service.player.processingState,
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
                      onTap: () => _openMessage(
                        context,
                        roomId,
                        messageId,
                        onOpenMessage: onOpenMessage,
                      ),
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
  const _MusicMiniPlayer({this.onOpenPlayer});

  final ZenoraMusicPlayerOpener? onOpenPlayer;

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
                    service.player.playing,
                    service.player.processingState,
                  ),
                  builder: (context, stateSnapshot) {
                    final position = positionSnapshot.data ?? Duration.zero;
                    final duration = durationSnapshot.data ??
                        Duration(seconds: track.durationSeconds);
                    final isPlaying = stateSnapshot.data?.playing ?? false;
                    final hasArtist = track.artist.trim().isNotEmpty;
                    final subtitle = hasArtist
                        ? track.artist
                        : _formatTime(position) + ' / ' + _formatTime(duration);
                    return _MusicMiniPlayerBar(
                      title: track.title.trim().isEmpty ? 'Music' : track.title,
                      subtitle: subtitle,
                      subtitleIsTime: !hasArtist,
                      artworkUrl: track.artworkUrl,
                      artworkPath: track.artworkPath,
                      progress: _progress(position, duration),
                      isPlaying: isPlaying,
                      onOpenPlayer: () => onOpenPlayer != null
                          ? onOpenPlayer!(track.roomId)
                          : _openMusicPlayer(context, track.roomId),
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

class _MusicMiniPlayerBar extends StatelessWidget {
  const _MusicMiniPlayerBar({
    required this.title,
    required this.subtitle,
    required this.subtitleIsTime,
    required this.artworkUrl,
    required this.artworkPath,
    required this.progress,
    required this.isPlaying,
    required this.onOpenPlayer,
    required this.onToggle,
    required this.onClose,
  });

  final String title;
  final String subtitle;
  final bool subtitleIsTime;
  final String artworkUrl;
  final String? artworkPath;
  final double progress;
  final bool isPlaying;
  final VoidCallback onOpenPlayer;
  final VoidCallback onToggle;
  final VoidCallback onClose;

  Widget _artwork(BuildContext context) {
    final path = (artworkPath ?? '').trim();
    if (path.isNotEmpty && File(path).existsSync()) {
      return Image.file(
        File(path),
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _artworkFallback(context),
      );
    }
    if (artworkUrl.trim().isNotEmpty) {
      return Image.network(
        artworkUrl,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _artworkFallback(context),
      );
    }
    return _artworkFallback(context);
  }

  Widget _artworkFallback(BuildContext context) => Container(
        color: ZenoraThemeColors.of(context).surfaceSecondary,
        alignment: Alignment.center,
        child: Icon(
          Icons.music_note_rounded,
          color: ZenoraThemeColors.of(context).primaryAccent,
          size: 22,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final themeColors = ZenoraThemeColors.of(context);
    return ZenoraChatGlassSurface(
      blurSigma: 20,
      edgeFeather: 6,
      borderRadius: BorderRadius.circular(18),
      tint: themeColors.isLight
          ? const Color(0xD0EAF3F8)
          : const Color(0xB03B5875),
      backgroundGradient: themeColors.isLight
          ? zenoraLightGlassGradient
          : zenoraDarkGlassGradient,
      borderColor: Colors.white.withOpacity(0.22),
      padding: EdgeInsets.zero,
      child: Material(
        color: Colors.transparent,
        child: Container(
        height: 56,
        decoration: BoxDecoration(
          color: Colors.transparent,
          border: Border(
            bottom: BorderSide(color: themeColors.primaryText.withOpacity(0.06)),
          ),
        ),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: onOpenPlayer,
                      borderRadius: BorderRadius.circular(9),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(width: 40, height: 40, child: _artwork(context)),
                          ),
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
                                  style: TextStyle(
                                    color: themeColors.primaryText,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Directionality(
                                  textDirection: subtitleIsTime
                                      ? TextDirection.ltr
                                      : Directionality.of(context),
                                  child: Text(
                                    subtitle,
                                    textAlign: subtitleIsTime
                                        ? TextAlign.left
                                        : TextAlign.start,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: themeColors.secondaryText,
                                      fontSize: 10,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Tooltip(
                    message: isPlaying ? 'Pause' : 'Play',
                    child: Material(
                      color: ZenoraThemeColors.of(context).surfaceSecondary,
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: onToggle,
                        child: SizedBox(
                          width: 36,
                          height: 36,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              if ((artworkPath ?? '').trim().isNotEmpty &&
                                  File(artworkPath!).existsSync() ||
                                  artworkUrl.trim().isNotEmpty)
                                Positioned.fill(
                                  child: ClipOval(child: _artwork(context)),
                                ),
                              if ((artworkPath ?? '').trim().isNotEmpty &&
                                      File(artworkPath!).existsSync() ||
                                  artworkUrl.trim().isNotEmpty)
                                const Positioned.fill(
                                  child: ColoredBox(color: Color(0x66000000)),
                                ),
                              Icon(
                                isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints.tightFor(width: 34, height: 42),
                    tooltip: 'Close player',
                    onPressed: onClose,
                    icon: Icon(
                      Icons.close_rounded,
                      color: themeColors.secondaryText,
                      size: 18,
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
                backgroundColor: themeColors.primaryText.withOpacity(.07),
                valueColor: AlwaysStoppedAnimation<Color>(themeColors.primaryAccent),
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }
}

Future<void> _openMusicPlayer(BuildContext context, String roomId) async {
  if (roomId.trim().isEmpty) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: false,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black54,
    builder: (_) => ZenoraMusicPlayerSheet(roomId: roomId),
  );
}

class _VideoNoteMiniPlayer extends StatelessWidget {
  const _VideoNoteMiniPlayer({this.onOpenMessage});

  final ZenoraMediaMessageOpener? onOpenMessage;

  @override
  Widget build(BuildContext context) {
    final service = ZenoraVideoNotePlaybackService.instance;
    return ValueListenableBuilder<ZenoraVideoNoteSession?>(
      valueListenable: service.sessionNotifier,
      builder: (context, session, _) {
        if (session == null ||
            session.roomId.trim().isEmpty ||
            session.messageId.trim().isEmpty) {
          return const SizedBox.shrink();
        }
        return ValueListenableBuilder<int>(
          valueListenable: service.revisionNotifier,
          builder: (context, __, _) {
            final controller = service.controller;
            if (controller == null || !controller.value.isInitialized) {
              return const SizedBox.shrink();
            }
            final position = controller.value.position;
            final duration = controller.value.duration;
            return _MiniPlayerBar(
              title: 'Video message',
              subtitle: _formatTime(position) + ' / ' + _formatTime(duration),
              progress: _progress(position, duration),
              isPlaying: controller.value.isPlaying,
              icon: Icons.video_camera_back_rounded,
              onTap: () => _openMessage(
                context,
                session.roomId,
                session.messageId,
                onOpenMessage: onOpenMessage,
              ),
              onToggle: () => unawaited(service.togglePlayback()),
              onClose: () => unawaited(service.stop()),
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
    final themeColors = ZenoraThemeColors.of(context);
    return ZenoraChatGlassSurface(
      blurSigma: 20,
      edgeFeather: 6,
      borderRadius: BorderRadius.circular(18),
      tint: themeColors.isLight
          ? const Color(0xD0EAF3F8)
          : const Color(0xB03B5875),
      backgroundGradient: themeColors.isLight
          ? zenoraLightGlassGradient
          : zenoraDarkGlassGradient,
      borderColor: Colors.white.withOpacity(0.22),
      padding: EdgeInsets.zero,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 48,
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 40,
                        minHeight: 40,
                      ),
                      tooltip: isPlaying ? 'Pause' : 'Play',
                      onPressed: onToggle,
                      icon: Icon(
                        isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        color: themeColors.primaryText,
                        size: 23,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Icon(icon, size: 18, color: themeColors.primaryAccent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: themeColors.primaryText,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text(
                              subtitle,
                              textAlign: TextAlign.left,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: themeColors.secondaryText,
                                fontSize: 10,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 40,
                        minHeight: 40,
                      ),
                      tooltip: 'Close player',
                      onPressed: onClose,
                      icon: Icon(
                        Icons.close_rounded,
                        color: themeColors.secondaryText,
                        size: 18,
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
                  minHeight: 1.5,
                  backgroundColor: themeColors.primaryText.withOpacity(.07),
                  valueColor: AlwaysStoppedAnimation<Color>(themeColors.primaryAccent),
                ),
              ),
            ],
          ),
        ),
        ),
      ),
    );
  }
}

Future<void> _openMessage(
  BuildContext context,
  String roomId,
  String messageId, {
  ZenoraMediaMessageOpener? onOpenMessage,
}) async {
  if (roomId.trim().isEmpty || messageId.trim().isEmpty) return;
  if (onOpenMessage != null) {
    await onOpenMessage(roomId, messageId);
    return;
  }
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
  return minutesPart + ':' + secondsPart;
}
