import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_playback_service.dart';
import 'package:telware_cross_platform/features/chat/view/widget/selection_check_indicator.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_telegram_media_action.dart';

/// Shared 48dp music row used by the attachment picker, profile music tab
/// and the expanded music queue. Keep dimensions aligned with the original
/// Attachment Gallery > Music row.
class ZenoraMusicLibraryTile extends StatelessWidget {
  const ZenoraMusicLibraryTile({
    super.key,
    required this.title,
    required this.artist,
    required this.durationLabel,
    required this.artwork,
    required this.leadingAction,
    this.onTap,
    this.selected = false,
    this.highlighted = false,
    this.trailing,
    this.showDivider = true,
  });

  final String title;
  final String artist;
  final String durationLabel;
  final Widget artwork;
  final Widget leadingAction;
  final VoidCallback? onTap;
  final bool selected;
  final bool highlighted;
  final Widget? trailing;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final subtitleArtist = artist.trim().isEmpty ? 'Unknown artist' : artist.trim();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: selected || highlighted
              ? Palette.accent.withValues(alpha: 0.08)
              : Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        ClipOval(
                          child: SizedBox(width: 48, height: 48, child: artwork),
                        ),
                        leadingAction,
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          title.trim().isEmpty ? 'Music' : title.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Palette.primaryText,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '$subtitleArtist • $durationLabel',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Palette.accentText,
                            fontSize: 12,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                  trailing ??
                      (selected
                          ? const SelectionCheckIndicator(size: 22, checkSize: 14)
                          : const SizedBox(width: 22, height: 22)),
                ],
              ),
            ),
          ),
        ),
        if (showDivider)
          const Divider(
            height: 1,
            indent: 90,
            endIndent: 16,
            color: Palette.background,
          ),
      ],
    );
  }
}

/// A music row whose cover/action behaves like the music message bubble:
/// artwork behind the animated download/play control and circular cancel/progress.
class ZenoraMusicTrackListTile extends StatefulWidget {
  const ZenoraMusicTrackListTile({
    super.key,
    required this.track,
    this.highlighted = false,
    this.onActivated,
  });

  final ZenoraMusicTrack track;
  final bool highlighted;
  final VoidCallback? onActivated;

  @override
  State<ZenoraMusicTrackListTile> createState() =>
      _ZenoraMusicTrackListTileState();
}

class _ZenoraMusicTrackListTileState extends State<ZenoraMusicTrackListTile> {
  final ZenoraMusicPlaybackService _playback =
      ZenoraMusicPlaybackService.instance;
  String? _localPath;
  bool _downloading = false;
  int _received = 0;
  int _total = 0;
  String? _error;
  int _restoreGeneration = 0;

  String get _cacheKey => widget.track.cacheKey;
  bool get _isCurrent => _playback.isCurrent(_cacheKey);
  bool get _isPlaying => _isCurrent && _playback.isPlaying;

  double? get _progress => _total > 0
      ? (_received / _total).clamp(0.0, 1.0).toDouble()
      : null;

  @override
  void initState() {
    super.initState();
    _localPath = widget.track.filePath;
    _playback.currentTrackNotifier.addListener(_handlePlaybackChanged);
    unawaited(_restoreCachedFile());
  }

  @override
  void didUpdateWidget(covariant ZenoraMusicTrackListTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.cacheKey != widget.track.cacheKey ||
        oldWidget.track.downloadUrl != widget.track.downloadUrl ||
        oldWidget.track.filePath != widget.track.filePath) {
      _localPath = widget.track.filePath;
      _error = null;
      unawaited(_restoreCachedFile());
    }
  }

  void _handlePlaybackChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _restoreCachedFile() async {
    final generation = ++_restoreGeneration;
    final supplied = (widget.track.filePath ?? '').trim();
    if (supplied.isNotEmpty) {
      final file = File(supplied);
      if (await file.exists() && await file.length() > 0) {
        if (!mounted || generation != _restoreGeneration) return;
        setState(() => _localPath = supplied);
        return;
      }
    }

    final url = widget.track.downloadUrl.trim();
    if (url.isEmpty) return;
    try {
      final cached = await ZenoraApiClient.instance.cachedProtectedMediaPath(
        url: url,
        cacheKey: _cacheKey,
        fileName: widget.track.fileName,
      );
      if (!mounted || generation != _restoreGeneration || cached == null) return;
      setState(() {
        _localPath = cached;
        _error = null;
      });
    } catch (error) {
      debugPrint('Zenora music row cache restore failed: $error');
    }
  }

  Future<void> _activate() async {
    if (_downloading) {
      ZenoraMediaTransferManager.instance.cancel(_cacheKey);
      return;
    }

    final path = (_localPath ?? '').trim();
    if (path.isNotEmpty) {
      final file = File(path);
      if (await file.exists() && await file.length() > 0) {
        try {
          if (_isCurrent) {
            await _playback.togglePlayback();
          } else {
            await _playback.playTrack(widget.track.copyWith(filePath: path), path);
          }
          if (mounted) setState(() => _error = null);
          widget.onActivated?.call();
          return;
        } catch (error) {
          debugPrint('Zenora music row playback failed: $error');
          if (mounted) setState(() => _error = 'Playback failed. Tap to retry.');
          return;
        }
      }
      if (mounted) setState(() => _localPath = null);
    }

    if (widget.track.downloadUrl.trim().isEmpty) {
      if (mounted) setState(() => _error = 'Music download is unavailable.');
      return;
    }
    await _downloadAndPlay();
  }

  Future<void> _downloadAndPlay() async {
    if (_downloading) return;
    setState(() {
      _downloading = true;
      _received = 0;
      _total = 0;
      _error = null;
    });
    try {
      final path = await _playback.downloadTrack(
        widget.track,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _received = received;
            _total = total;
          });
        },
      );
      if (!mounted) return;
      final file = File(path);
      if (!await file.exists() || await file.length() <= 0) {
        throw StateError('Downloaded music file is empty.');
      }
      setState(() => _localPath = path);
      await _playback.playTrack(widget.track.copyWith(filePath: path), path);
      widget.onActivated?.call();
    } catch (error) {
      if (mounted) {
        final cancelled = error.toString().toLowerCase().contains('cancel');
        setState(() {
          _error = cancelled ? null : 'Download failed. Tap to retry.';
        });
      }
      if (!error.toString().toLowerCase().contains('cancel')) {
        debugPrint('Zenora music row download failed: $error');
      }
    } finally {
      if (mounted) {
        setState(() {
          _downloading = false;
          _received = 0;
          _total = 0;
        });
      }
    }
  }

  Widget _artworkFallback() => Container(
        color: Palette.accent,
        alignment: Alignment.center,
        child: const Icon(Icons.music_note_rounded, color: Colors.white, size: 25),
      );

  Widget _artwork() {
    if (_downloading) return _artworkFallback();
    final localArtwork = (widget.track.artworkPath ?? '').trim();
    if (localArtwork.isNotEmpty && File(localArtwork).existsSync()) {
      return Image.file(
        File(localArtwork),
        width: 48,
        height: 48,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _artworkFallback(),
      );
    }
    final url = widget.track.artworkUrl.trim();
    if (url.isNotEmpty) {
      return Image.network(
        url,
        width: 48,
        height: 48,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _artworkFallback(),
      );
    }
    return _artworkFallback();
  }

  Widget _action() {
    final hasLocal = (_localPath ?? '').trim().isNotEmpty;
    final action = _downloading
        ? ZenoraTelegramMediaActionType.cancel
        : _error != null
            ? ZenoraTelegramMediaActionType.retry
            : hasLocal
                ? (_isPlaying
                    ? ZenoraTelegramMediaActionType.pause
                    : ZenoraTelegramMediaActionType.play)
                : ZenoraTelegramMediaActionType.download;
    return Material(
      color: Colors.transparent,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: _activate,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (!_downloading) Positioned.fill(child: _artworkOverlay()),
              ZenoraTelegramMediaActionIcon(
                icon: action,
                size: 40,
                glyphSize: 21,
                showProgress: _downloading,
                progress: _progress,
                strokeWidth: 2,
                trackColor: Colors.white.withOpacity(0.20),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _artworkOverlay() {
    final localArtwork = (widget.track.artworkPath ?? '').trim();
    final hasLocal = localArtwork.isNotEmpty && File(localArtwork).existsSync();
    final hasRemote = widget.track.artworkUrl.trim().isNotEmpty;
    if (!hasLocal && !hasRemote) return const SizedBox.expand();
    return Stack(
      fit: StackFit.expand,
      children: [
        _artwork(),
        const ColoredBox(color: Color(0x47000000)),
      ],
    );
  }

  @override
  void dispose() {
    _restoreGeneration++;
    _playback.currentTrackNotifier.removeListener(_handlePlaybackChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final duration = widget.track.durationSeconds;
    final durationLabel =
        '${duration ~/ 60}:${(duration % 60).toString().padLeft(2, '0')}';
    return ZenoraMusicLibraryTile(
      title: widget.track.title,
      artist: widget.track.artist,
      durationLabel: durationLabel,
      artwork: _artworkFallback(),
      leadingAction: _action(),
      onTap: _activate,
      highlighted: widget.highlighted || _isCurrent,
      trailing: const SizedBox(width: 22, height: 22),
    );
  }
}
