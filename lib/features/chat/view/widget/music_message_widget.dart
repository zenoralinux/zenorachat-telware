import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_playback_service.dart';

/// Telegram-inspired music bubble backed by the app-wide Zenora music engine.
class MusicMessageWidget extends StatelessWidget {
  const MusicMessageWidget({
    super.key,
    required this.roomId,
    required this.messageId,
    required this.messageKey,
    required this.content,
  });

  final String roomId;
  final String messageId;
  final String messageKey;
  final AudioContent content;

  String _formatTime(Duration value) {
    final seconds = value.inSeconds < 0 ? 0 : value.inSeconds;
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    return '$minutes:${remainder.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final engine = ZenoraMusicPlaybackService.instance;
    return AnimatedBuilder(
      animation: engine,
      builder: (context, _) {
        final active = engine.isCurrentMessage(roomId, messageKey, messageId);
        final playing = active && engine.isPlaying;
        final loading = active && engine.isLoading;
        final total = active
            ? (engine.duration ?? _durationFromContent())
            : _durationFromContent();
        final position = active ? engine.position : Duration.zero;
        final totalMs = total.inMilliseconds;
        final progress = totalMs > 0
            ? (position.inMilliseconds / totalMs).clamp(0.0, 1.0).toDouble()
            : 0.0;
        final remaining = total > position ? total - position : Duration.zero;
        final title = (content.fileName ?? '').trim().isNotEmpty
            ? content.fileName!.trim()
            : 'Music';
        final artist = (content.artist ?? '').trim().isNotEmpty
            ? content.artist!.trim()
            : 'Unknown artist';
        final colors = Theme.of(context).colorScheme;

        return Container(
          width: 292,
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest.withValues(alpha: 0.82),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: active ? colors.primary.withValues(alpha: 0.55) : colors.outlineVariant.withValues(alpha: 0.45),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: SizedBox(
                      width: 52,
                      height: 52,
                      child: (content.artworkUrl ?? '').trim().isNotEmpty
                          ? Image.network(
                              content.artworkUrl!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => _coverFallback(colors),
                            )
                          : _coverFallback(colors),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                        ),
                        if ((content.album ?? '').trim().isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            content.album!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                  color: colors.onSurfaceVariant.withValues(alpha: 0.78),
                                ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton.filled(
                    tooltip: playing ? 'Pause' : 'Play',
                    onPressed: loading
                        ? null
                        : () => engine.playMessage(
                              roomId: roomId,
                              messageId: messageId,
                              messageKey: messageKey,
                              content: content,
                            ),
                    icon: loading
                        ? const SizedBox(
                            width: 19,
                            height: 19,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
                ),
                child: Slider(
                  min: 0,
                  max: 1,
                  value: progress,
                  onChanged: active && totalMs > 0
                      ? (value) => engine.seekFraction(value)
                      : null,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _formatTime(position),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                    ),
                    Text(
                      active && totalMs > 0
                          ? '-${_formatTime(remaining)}'
                          : _formatTime(total),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
              if (active && engine.errorMessage != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    engine.errorMessage!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colors.error,
                        ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Duration _durationFromContent() =>
      Duration(seconds: (content.duration ?? 0).clamp(0, 86400).toInt());

  Widget _coverFallback(ColorScheme colors) {
    return Container(
      color: colors.primaryContainer,
      alignment: Alignment.center,
      child: Icon(Icons.music_note_rounded, color: colors.onPrimaryContainer, size: 28),
    );
  }
}
