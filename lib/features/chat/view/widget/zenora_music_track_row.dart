import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:just_audio/just_audio.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_playback_service.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_telegram_media_action.dart';

/// The exact circular artwork/action surface used by a music message bubble.
/// The artwork and Download/Cancel/Play/Pause control are one tap target.
class ZenoraMusicArtworkActionButton extends StatelessWidget {
  const ZenoraMusicArtworkActionButton({
    super.key,
    required this.action,
    required this.onPressed,
    this.artworkUrl = '',
    this.artworkPath,
    this.artworkBytes,
    this.size = 40,
    this.showProgress = false,
    this.progress,
    this.tooltip = 'Play music',
  });

  final ZenoraTelegramMediaActionType action;
  final VoidCallback onPressed;
  final String artworkUrl;
  final String? artworkPath;
  final Uint8List? artworkBytes;
  final double size;
  final bool showProgress;
  final double? progress;
  final String tooltip;

  bool get _hasArtwork {
    final path = (artworkPath ?? '').trim();
    return (path.isNotEmpty && File(path).existsSync()) ||
        (artworkBytes != null && artworkBytes!.isNotEmpty) ||
        artworkUrl.trim().isNotEmpty;
  }

  Widget _artwork() {
    final path = (artworkPath ?? '').trim();
    if (path.isNotEmpty && File(path).existsSync()) {
      return Image.file(
        File(path),
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => const SizedBox.expand(),
      );
    }
    final bytes = artworkBytes;
    if (bytes != null && bytes.isNotEmpty) {
      return Image.memory(
        bytes,
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => const SizedBox.expand(),
      );
    }
    final url = artworkUrl.trim();
    if (url.isNotEmpty) {
      return Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => const SizedBox.expand(),
      );
    }
    return const SizedBox.expand();
  }

  @override
  Widget build(BuildContext context) {
    final themeColors = ZenoraThemeColors.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: themeColors.primaryAccent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: size,
            height: size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (!showProgress && _hasArtwork)
                  Positioned.fill(child: ClipOval(child: _artwork())),
                if (!showProgress && _hasArtwork)
                  const Positioned.fill(
                    child: ClipOval(
                      child: ColoredBox(color: Color(0x47000000)),
                    ),
                  ),
                ZenoraTelegramMediaActionIcon(
                  icon: showProgress
                      ? ZenoraTelegramMediaActionType.cancel
                      : action,
                  size: size,
                  glyphSize: size == 40 ? 21 : size * .525,
                  showProgress: showProgress,
                  progress: progress,
                  strokeWidth: size == 40 ? 2 : size * .05,
                  trackColor: Colors.white.withOpacity(.20),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One shared row for the profile Music tab and the player playlist.
/// Dimensions, typography and separators mirror Attach File > Music.
class ZenoraMusicTrackRow extends StatefulWidget {
  const ZenoraMusicTrackRow({
    super.key,
    required this.track,
    this.highlighted = false,
    this.showOverflowMenu = false,
    this.onOverflowAction,
  });

  final ZenoraMusicTrack track;
  final bool highlighted;
  final bool showOverflowMenu;
  final ValueChanged<String>? onOverflowAction;

  @override
  State<ZenoraMusicTrackRow> createState() => _ZenoraMusicTrackRowState();
}

class _ZenoraMusicTrackRowState extends State<ZenoraMusicTrackRow> {
  final ZenoraMusicPlaybackService _playback =
      ZenoraMusicPlaybackService.instance;
  final ZenoraMediaTransferManager _transfers =
      ZenoraMediaTransferManager.instance;
  StreamSubscription<PlayerState>? _playerStateSubscription;

  String? _localFilePath;
  bool _pendingAction = false;
  bool _cancelRequested = false;
  bool _wasTransferring = false;
  String? _errorMessage;

  String get _cacheKey => widget.track.cacheKey;
  bool get _isCurrent => _playback.isCurrent(_cacheKey);
  bool get _isPlaying => _isCurrent && _playback.isPlaying;
  bool get _isTransferring =>
      _pendingAction || _transfers.isDownloading(_cacheKey);
  double? get _transferProgress => _transfers.progressFor(_cacheKey);

  @override
  void initState() {
    super.initState();
    _localFilePath = widget.track.filePath;
    _wasTransferring = _transfers.isDownloading(_cacheKey);
    _playback.currentTrackNotifier.addListener(_refresh);
    _transfers.revisionNotifier.addListener(_refresh);
    _playerStateSubscription = _playback.playerStateStream.listen((_) {
      if (mounted && _isCurrent) setState(() {});
    });
    unawaited(_restoreCachedFile());
  }

  @override
  void didUpdateWidget(covariant ZenoraMusicTrackRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track.cacheKey != widget.track.cacheKey ||
        oldWidget.track.downloadUrl != widget.track.downloadUrl ||
        oldWidget.track.filePath != widget.track.filePath) {
      _localFilePath = widget.track.filePath;
      _wasTransferring = _transfers.isDownloading(_cacheKey);
      _errorMessage = null;
      unawaited(_restoreCachedFile());
    }
  }

  void _refresh() {
    final isTransferring = _transfers.isDownloading(_cacheKey);
    final completedExternalTransfer = _wasTransferring && !isTransferring;
    _wasTransferring = isTransferring;
    if (completedExternalTransfer &&
        (_localFilePath ?? '').trim().isEmpty) {
      unawaited(_restoreCachedFile());
    }
    if (mounted) setState(() {});
  }

  Future<void> _restoreCachedFile() async {
    final suppliedPath = (widget.track.filePath ?? '').trim();
    if (suppliedPath.isNotEmpty) {
      final supplied = File(suppliedPath);
      if (await supplied.exists() && await supplied.length() > 0) {
        if (mounted) setState(() => _localFilePath = suppliedPath);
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
      if (!mounted || cached == null) return;
      setState(() {
        _localFilePath = cached;
        _errorMessage = null;
      });
    } catch (error) {
      debugPrint('Music row cache restore failed: $error');
    }
  }

  Future<void> _handleAction() async {
    if (_transfers.isDownloading(_cacheKey)) {
      _cancelRequested = true;
      _transfers.cancel(_cacheKey);
      if (mounted) setState(() {});
      return;
    }
    if (_pendingAction) return;

    final path = (_localFilePath ?? '').trim();
    if (path.isNotEmpty) {
      final file = File(path);
      if (await file.exists() && await file.length() > 0) {
        try {
          if (_isPlaying) {
            await _playback.togglePlayback();
          } else {
            await _playback.playTrack(widget.track.copyWith(filePath: path), path);
          }
          if (mounted) setState(() => _errorMessage = null);
          return;
        } catch (error) {
          debugPrint('Music row playback failed: $error');
          if (mounted) setState(() => _errorMessage = 'Playback failed. Tap to retry.');
          return;
        }
      }
      if (mounted) setState(() => _localFilePath = null);
    }

    if (widget.track.downloadUrl.trim().isEmpty) {
      setState(() => _errorMessage = 'Music download URL is unavailable.');
      return;
    }

    setState(() {
      _pendingAction = true;
      _cancelRequested = false;
      _errorMessage = null;
    });
    try {
      final downloadedPath = await _playback.downloadTrack(
        widget.track.copyWith(filePath: _localFilePath),
      );
      final file = File(downloadedPath);
      if (!await file.exists() || await file.length() <= 0) {
        throw StateError('Downloaded music file is empty.');
      }
      if (!mounted) return;
      setState(() => _localFilePath = downloadedPath);
      await _playback.playTrack(
        widget.track.copyWith(filePath: downloadedPath),
        downloadedPath,
      );
    } catch (error) {
      final wasCancelled = error is DioException &&
          error.type == DioExceptionType.cancel;
      if (!_cancelRequested && !wasCancelled && mounted) {
        debugPrint('Music row download failed: $error');
        setState(() => _errorMessage = 'Download failed. Tap to retry.');
      }
    } finally {
      _cancelRequested = false;
      if (mounted) setState(() => _pendingAction = false);
    }
  }

  String _durationLabel(int seconds) {
    final safe = seconds.clamp(0, 86400);
    final minutes = safe ~/ 60;
    final remainder = safe % 60;
    return '$minutes:${remainder.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _playback.currentTrackNotifier.removeListener(_refresh);
    _transfers.revisionNotifier.removeListener(_refresh);
    _playerStateSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeColors = ZenoraThemeColors.of(context);
    final hasLocalFile = (_localFilePath ?? '').trim().isNotEmpty &&
        File(_localFilePath!).existsSync();
    final downloading = _isTransferring;
    final action = _errorMessage != null
        ? ZenoraTelegramMediaActionType.retry
        : hasLocalFile
            ? (_isPlaying
                ? ZenoraTelegramMediaActionType.pause
                : ZenoraTelegramMediaActionType.play)
            : ZenoraTelegramMediaActionType.download;
    final artist = widget.track.artist.trim().isEmpty
        ? 'Unknown artist'
        : widget.track.artist.trim();

    return Material(
      color: (widget.highlighted || _isCurrent)
          ? themeColors.selectionSurface
          : Colors.transparent,
      child: InkWell(
        onTap: _handleAction,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
          child: Row(
            children: [
              SizedBox(
                width: 48,
                height: 48,
                child: ZenoraMusicArtworkActionButton(
                    artworkUrl: widget.track.artworkUrl,
                    artworkPath: widget.track.artworkPath,
                    action: action,
                    showProgress: downloading,
                    progress: _transferProgress,
                    size: 48,
                    tooltip: downloading
                        ? 'Cancel download'
                        : _errorMessage ?? (hasLocalFile
                            ? (_isPlaying ? 'Pause' : 'Play')
                            : 'Download music'),
                    onPressed: _handleAction,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      widget.track.title.trim().isEmpty
                          ? 'Music'
                          : widget.track.title.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: themeColors.primaryText,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$artist • ${_durationLabel(widget.track.durationSeconds)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: themeColors.primaryAccentText,
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.showOverflowMenu)
                PopupMenuButton<String>(
                  tooltip: 'More options',
                  color: themeColors.elevatedSurface,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 188),
                  icon: Icon(
                    Icons.more_vert_rounded,
                    color: themeColors.primaryAccentText,
                    size: 20,
                  ),
                  onSelected: widget.onOverflowAction,
                  itemBuilder: (context) => const <PopupMenuEntry<String>>[
                    PopupMenuItem<String>(
                      value: 'save',
                      child: ListTile(
                        dense: true,
                        leading: Icon(Icons.save_alt_rounded),
                        title: Text('Save to Music'),
                      ),
                    ),
                    PopupMenuItem<String>(
                      value: 'forward',
                      child: ListTile(
                        dense: true,
                        leading: Icon(Icons.forward_rounded),
                        title: Text('Forward'),
                      ),
                    ),
                    PopupMenuItem<String>(
                      value: 'show_in_chat',
                      child: ListTile(
                        dense: true,
                        leading: Icon(Icons.chat_bubble_outline_rounded),
                        title: Text('Show in Chat'),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
