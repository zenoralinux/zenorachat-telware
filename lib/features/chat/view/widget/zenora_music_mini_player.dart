import 'dart:async';

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_playback_service.dart';

/// Compact, persistent control strip rendered above the current chat history.
class ZenoraMusicMiniPlayer extends StatelessWidget {
  const ZenoraMusicMiniPlayer({super.key, this.roomId});

  final String? roomId;

  @override
  Widget build(BuildContext context) {
    final engine = ZenoraMusicPlaybackService.instance;
    return AnimatedBuilder(
      animation: engine,
      builder: (context, _) {
        final track = engine.currentTrack;
        if (track == null) return const SizedBox.shrink();
        final colors = Theme.of(context).colorScheme;
        final position = engine.position;
        final total = engine.duration ?? track.duration;
        final fraction = total.inMilliseconds > 0
            ? (position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0).toDouble()
            : 0.0;

        return Material(
          color: colors.surfaceContainerHigh,
          elevation: 3,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                onTap: () => _openPlayer(context),
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(10, 7, 7, 7),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: SizedBox(
                          width: 39,
                          height: 39,
                          child: track.artworkUrl.isNotEmpty
                              ? Image.network(
                                  track.artworkUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => _miniCover(colors),
                                )
                              : _miniCover(colors),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              track.artist.isEmpty ? 'Unknown artist' : track.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: engine.isPlaying ? 'Pause' : 'Play',
                        visualDensity: VisualDensity.compact,
                        onPressed: engine.isLoading
                            ? null
                            : () => unawaited(engine.togglePlayback()),
                        icon: engine.isLoading
                            ? const SizedBox(
                                width: 19,
                                height: 19,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Icon(
                                engine.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                                size: 27,
                              ),
                      ),
                      IconButton(
                        tooltip: 'Stop music',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => unawaited(engine.stop()),
                        icon: const Icon(Icons.close_rounded, size: 21),
                      ),
                    ],
                  ),
                ),
              ),
              LinearProgressIndicator(
                minHeight: 2,
                value: fraction,
                backgroundColor: colors.surfaceContainerHighest,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _miniCover(ColorScheme colors) => Container(
        color: colors.primaryContainer,
        alignment: Alignment.center,
        child: Icon(Icons.music_note_rounded, color: colors.onPrimaryContainer),
      );

  void _openPlayer(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _ZenoraMusicPlayerSheet(),
    );
  }
}

class _ZenoraMusicPlayerSheet extends StatelessWidget {
  const _ZenoraMusicPlayerSheet();

  String _formatTime(Duration value) {
    final seconds = value.inSeconds < 0 ? 0 : value.inSeconds;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final engine = ZenoraMusicPlaybackService.instance;
    final colors = Theme.of(context).colorScheme;
    final height = MediaQuery.sizeOf(context).height * 0.88;

    return AnimatedBuilder(
      animation: engine,
      builder: (context, _) {
        final track = engine.currentTrack;
        if (track == null) return const SizedBox.shrink();
        final total = engine.duration ?? track.duration;
        final position = engine.position;
        final progress = total.inMilliseconds > 0
            ? (position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0).toDouble()
            : 0.0;
        final queue = engine.currentQueue;

        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: height),
          child: Material(
            color: colors.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.onSurfaceVariant.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  const SizedBox(height: 15),
                  Row(
                    children: [
                      const Spacer(),
                      Column(
                        children: [
                          Text(
                            'NOW PLAYING',
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                  letterSpacing: 1.4,
                                  color: colors.onSurfaceVariant,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Music from this chat',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Close player',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.keyboard_arrow_down_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          Center(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(22),
                              child: SizedBox(
                                width: 220,
                                height: 220,
                                child: track.artworkUrl.isNotEmpty
                                    ? Image.network(
                                        track.artworkUrl,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) => _largeCover(colors),
                                      )
                                    : _largeCover(colors),
                              ),
                            ),
                          ),
                          const SizedBox(height: 22),
                          Text(
                            track.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            track.artist.isEmpty ? 'Unknown artist' : track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                          ),
                          if (track.album.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              track.album,
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                            ),
                          ],
                          const SizedBox(height: 24),
                          Slider(
                            min: 0,
                            max: 1,
                            value: progress,
                            onChanged: total.inMilliseconds > 0
                                ? (value) => unawaited(engine.seekFraction(value))
                                : null,
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(_formatTime(position), style: Theme.of(context).textTheme.labelSmall),
                                Text(_formatTime(total), style: Theme.of(context).textTheme.labelSmall),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                tooltip: 'Shuffle',
                                onPressed: engine.toggleShuffle,
                                color: engine.shuffleEnabled ? colors.primary : colors.onSurfaceVariant,
                                icon: const Icon(Icons.shuffle_rounded),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: 'Previous track',
                                onPressed: () => unawaited(engine.previousTrack()),
                                iconSize: 30,
                                icon: const Icon(Icons.skip_previous_rounded),
                              ),
                              const SizedBox(width: 10),
                              SizedBox(
                                width: 64,
                                height: 64,
                                child: FilledButton(
                                  onPressed: engine.isLoading
                                      ? null
                                      : () => unawaited(engine.togglePlayback()),
                                  style: FilledButton.styleFrom(
                                    shape: const CircleBorder(),
                                    padding: EdgeInsets.zero,
                                  ),
                                  child: engine.isLoading
                                      ? const SizedBox(
                                          width: 24,
                                          height: 24,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        )
                                      : Icon(
                                          engine.isPlaying
                                              ? Icons.pause_rounded
                                              : Icons.play_arrow_rounded,
                                          size: 34,
                                        ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              IconButton(
                                tooltip: 'Next track',
                                onPressed: () => unawaited(engine.nextTrack()),
                                iconSize: 30,
                                icon: const Icon(Icons.skip_next_rounded),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: 'Repeat: ${engine.repeatMode.name}',
                                onPressed: engine.cycleRepeatMode,
                                color: engine.repeatMode == ZenoraMusicRepeatMode.off
                                    ? colors.onSurfaceVariant
                                    : colors.primary,
                                icon: Icon(
                                  engine.repeatMode == ZenoraMusicRepeatMode.one
                                      ? Icons.repeat_one_rounded
                                      : Icons.repeat_rounded,
                                ),
                              ),
                            ],
                          ),
                          if (engine.errorMessage != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              engine.errorMessage!,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.error),
                            ),
                          ],
                          const SizedBox(height: 20),
                          Row(
                            children: [
                              Text(
                                'PLAY QUEUE',
                                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                                      letterSpacing: 1.1,
                                      fontWeight: FontWeight.w800,
                                    ),
                              ),
                              const Spacer(),
                              Text(
                                '${queue.length} tracks',
                                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 7),
                          if (queue.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(14),
                              child: Text(
                                'No other tracks in this chat yet.',
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                    ),
                              ),
                            )
                          else
                            ...queue.map((item) {
                              final isCurrent = item.messageId == track.messageId &&
                                  item.roomId == track.roomId;
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: ClipRRect(
                                  borderRadius: BorderRadius.circular(7),
                                  child: SizedBox(
                                    width: 42,
                                    height: 42,
                                    child: item.artworkUrl.isEmpty
                                        ? _smallCover(colors)
                                        : Image.network(
                                            item.artworkUrl,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, __, ___) => _smallCover(colors),
                                          ),
                                  ),
                                ),
                                title: Text(
                                  item.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w500,
                                    color: isCurrent ? colors.primary : colors.onSurface,
                                  ),
                                ),
                                subtitle: Text(
                                  item.artist.isEmpty ? 'Unknown artist' : item.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: isCurrent
                                    ? Icon(Icons.equalizer_rounded, color: colors.primary)
                                    : Text(_formatTime(item.duration)),
                                onTap: () => unawaited(engine.playTrack(item)),
                              );
                            }),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _largeCover(ColorScheme colors) => Container(
        color: colors.primaryContainer,
        alignment: Alignment.center,
        child: Icon(Icons.album_rounded, color: colors.onPrimaryContainer, size: 86),
      );

  Widget _smallCover(ColorScheme colors) => Container(
        color: colors.primaryContainer,
        alignment: Alignment.center,
        child: Icon(Icons.music_note_rounded, color: colors.onPrimaryContainer),
      );
}
