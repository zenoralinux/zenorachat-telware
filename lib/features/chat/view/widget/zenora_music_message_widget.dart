import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:just_audio/just_audio.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/core/services/zenora_auto_download_coordinator.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_playback_service.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_telegram_media_action.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_music_track_row.dart';
import 'package:telware_cross_platform/features/chat/utils/forward_message_navigation.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_export_service.dart';

class ZenoraMusicMessageWidget extends StatefulWidget {
  const ZenoraMusicMessageWidget({
    super.key,
    required this.roomId,
    required this.messageId,
    this.uploadId = 0,
    this.highlightSelection = false,
    required this.title,
    required this.fileName,
    required this.downloadUrl,
    required this.onDownloadTap,
    this.artist = '',
    this.album = '',
    this.artworkUrl = '',
    this.artworkPath,
    this.mime = 'audio/mpeg',
    this.sizeBytes = 0,
    this.duration = 0,
    this.filePath,
    this.isSentByMe = false,
    this.autoDownloadEligible = false,
    this.isUploading = false,
    this.uploadProgress = 0,
    this.uploadFailed = false,
    this.uploadError,
    this.onCancelUpload,
    this.onRetryUpload,
  });

  final String roomId;
  final String messageId;
  final int uploadId;
  final bool highlightSelection;
  final String title;
  final String artist;
  final String album;
  final String fileName;
  final String downloadUrl;
  final String artworkUrl;
  final String? artworkPath;
  final String mime;
  final int sizeBytes;
  final int duration;
  final String? filePath;
  final bool isSentByMe;
  final bool autoDownloadEligible;
  final bool isUploading;
  final double uploadProgress;
  final bool uploadFailed;
  final String? uploadError;
  final VoidCallback? onCancelUpload;
  final VoidCallback? onRetryUpload;
  final void Function(String?) onDownloadTap;

  @override
  State<ZenoraMusicMessageWidget> createState() =>
      _ZenoraMusicMessageWidgetState();
}

class _ZenoraMusicMessageWidgetState extends State<ZenoraMusicMessageWidget> {
  final ZenoraMusicPlaybackService _playback =
      ZenoraMusicPlaybackService.instance;
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<PlayerState>? _playerStateSubscription;
  StreamSubscription<Duration?>? _durationSubscription;

  String? _localFilePath;
  bool _isDownloading = false;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _errorMessage;
  int _restoreGeneration = 0;
  Timer? _selectionHighlightTimer;
  bool _selectionHighlightActive = false;

  ZenoraMusicTrack get _track => ZenoraMusicTrack(
        id: 'music-${widget.messageId}${widget.uploadId > 0 ? '-${widget.uploadId}' : ''}',
        roomId: widget.roomId,
        messageId: widget.messageId,
        uploadId: widget.uploadId,
        title: widget.title.trim().isEmpty ? 'Music' : widget.title,
        artist: widget.artist,
        album: widget.album,
        fileName: widget.fileName.trim().isEmpty
            ? 'music.audio'
            : widget.fileName,
        downloadUrl: widget.downloadUrl,
        artworkUrl: widget.artworkUrl,
        artworkPath: widget.artworkPath,
        mime: widget.mime,
        sizeBytes: widget.sizeBytes,
        durationSeconds: widget.duration,
        filePath: _localFilePath,
      );

  String get _cacheKey => _track.cacheKey;
  bool get _isCurrent => _playback.isCurrent(_cacheKey);
  bool get _isPlaying => _isCurrent && _playback.player.playing;

  Duration get _duration {
    if (_isCurrent) {
      final value = _playback.player.duration;
      if (value != null && value > Duration.zero) return value;
    }
    return Duration(seconds: widget.duration > 0 ? widget.duration : 0);
  }

  Duration get _position {
    if (!_isCurrent) return Duration.zero;
    if (_playback.player.processingState == ProcessingState.completed) {
      return Duration.zero;
    }
    return _playback.player.position;
  }

  double get _downloadProgress => _totalBytes > 0
      ? (_receivedBytes / _totalBytes).clamp(0.0, 1.0).toDouble()
      : 0;

  @override
  void initState() {
    super.initState();
    _localFilePath = widget.filePath;
    _selectionHighlightActive = widget.highlightSelection;
    if (_selectionHighlightActive) {
      _selectionHighlightTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _selectionHighlightActive = false);
      });
    }
    _playback.currentTrackNotifier.addListener(_handlePlaybackChanged);
    ZenoraMediaTransferManager.instance.revisionNotifier.addListener(_handlePlaybackChanged);
    _positionSubscription = _playback.positionStream.listen((_) {
      if (mounted && _isCurrent) setState(() {});
    });
    _durationSubscription = _playback.durationStream.listen((_) {
      if (mounted && _isCurrent) setState(() {});
    });
    _playerStateSubscription = _playback.playerStateStream.listen((_) {
      if (mounted && _isCurrent) setState(() {});
    });
    unawaited(_restoreCachedFile().then((_) => _scheduleAutoDownload()));
  }

  void _scheduleAutoDownload() {
    if (!widget.autoDownloadEligible || widget.isUploading ||
        widget.uploadFailed || (_localFilePath ?? '').trim().isNotEmpty ||
        widget.downloadUrl.trim().isEmpty) return;
    var downloadStarted = false;
    unawaited(ZenoraAutoDownloadCoordinator.instance.schedule(
      cacheKey: _cacheKey,
      mediaType: 'music',
      sizeBytes: widget.sizeBytes,
      isMounted: () => downloadStarted || (mounted && widget.autoDownloadEligible),
      // The central scanner and this bubble share one transfer key. Do not
      // attach a second downloader to the same in-flight queue item.
      attachToExisting: false,
      download: () async {
        downloadStarted = true;
        await _downloadAutomatically();
      },
      cancel: () => ZenoraMediaTransferManager.instance.cancel(_cacheKey),
    ));
  }

  Future<void> _downloadAutomatically() async {
    final existing = (_localFilePath ?? '').trim();
    if (existing.isNotEmpty && await File(existing).exists()) return;
    await _downloadMusic(autoPlayAfterDownload: false);
    final path = (_localFilePath ?? '').trim();
    if (path.isEmpty || !await File(path).exists()) {
      throw StateError('Automatic music download did not complete.');
    }
  }

  @override
  void didUpdateWidget(covariant ZenoraMusicMessageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath ||
        oldWidget.downloadUrl != widget.downloadUrl ||
        oldWidget.messageId != widget.messageId ||
        oldWidget.uploadId != widget.uploadId ||
        oldWidget.roomId != widget.roomId) {
      _localFilePath = widget.filePath;
      _errorMessage = null;
      unawaited(_restoreCachedFile().then((_) => _scheduleAutoDownload()));
    }
    if (oldWidget.highlightSelection != widget.highlightSelection) {
      _selectionHighlightTimer?.cancel();
      _selectionHighlightActive = widget.highlightSelection;
      if (_selectionHighlightActive) {
        _selectionHighlightTimer = Timer(const Duration(seconds: 3), () {
          if (mounted) setState(() => _selectionHighlightActive = false);
        });
      }
    }
    if (!oldWidget.autoDownloadEligible && widget.autoDownloadEligible) {
      _scheduleAutoDownload();
    }
  }

  Future<void> _restoreCachedFile() async {
    final generation = ++_restoreGeneration;
    final suppliedPath = (widget.filePath ?? '').trim();
    if (suppliedPath.isNotEmpty) {
      final file = File(suppliedPath);
      if (await file.exists() && await file.length() > 0) {
        if (!mounted || generation != _restoreGeneration) return;
        setState(() => _localFilePath = suppliedPath);
        return;
      }
    }

    if (mounted && generation == _restoreGeneration) {
      setState(() => _localFilePath = null);
    }
    final url = widget.downloadUrl.trim();
    if (url.isEmpty) return;

    try {
      final cached = await ZenoraApiClient.instance.cachedProtectedMediaPath(
        url: url,
        cacheKey: _cacheKey,
        fileName: widget.fileName,
      );
      if (!mounted || generation != _restoreGeneration || cached == null) {
        return;
      }
      setState(() {
        _localFilePath = cached;
        _errorMessage = null;
      });
      widget.onDownloadTap(cached);
    } catch (error) {
      debugPrint('Zenora music cache restore failed: $error');
    }
  }

  Future<void> _handleMainAction() async {
    if (widget.isUploading) {
      widget.onCancelUpload?.call();
      return;
    }
    if (widget.uploadFailed) {
      widget.onRetryUpload?.call();
      return;
    }
    if (_isDownloading || ZenoraMediaTransferManager.instance.isDownloading(_cacheKey)) {
      ZenoraMediaTransferManager.instance.cancel(_cacheKey);
      return;
    }

    final path = (_localFilePath ?? '').trim();
    if (path.isNotEmpty) {
      final file = File(path);
      if (await file.exists() && await file.length() > 0) {
        try {
          await _playback.playTrack(_track, path);
          if (mounted) setState(() => _errorMessage = null);
          return;
        } catch (error) {
          debugPrint('Zenora music playback could not start: $error');
          if (mounted) {
            setState(() => _errorMessage =
                'Music playback failed. Tap to retry.');
          }
          return;
        }
      }
      if (mounted) setState(() => _localFilePath = null);
    }
    await _downloadMusic();
  }

  Future<void> _downloadMusic({bool autoPlayAfterDownload = true}) async {
    final url = widget.downloadUrl.trim();
    if (url.isEmpty) {
      setState(() => _errorMessage = 'The music download URL is unavailable.');
      return;
    }
    if (_isDownloading) return;

    setState(() {
      _isDownloading = true;
      _receivedBytes = 0;
      _totalBytes = 0;
      _errorMessage = null;
    });

    try {
      final path = await ZenoraMediaTransferManager.instance.download(
        url: url,
        fileName: widget.fileName,
        cacheKey: _cacheKey,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _receivedBytes = received;
            _totalBytes = total;
          });
        },
      );
      if (!mounted) return;
      final file = File(path);
      if (!await file.exists() || await file.length() <= 0) {
        throw StateError('Downloaded music file is empty.');
      }
      setState(() {
        _localFilePath = path;
        _errorMessage = null;
      });
      widget.onDownloadTap(path);

      // Manual play downloads and starts playback in one action. Automatic
      // downloads only populate the local cache and never start audio.
      if (autoPlayAfterDownload) {
        try {
          await _playback.playTrack(_track, path);
          if (mounted) setState(() => _errorMessage = null);
        } catch (playbackError) {
          debugPrint('Zenora music playback after download failed: $playbackError');
          if (mounted) {
            setState(() => _errorMessage =
                'Music was downloaded, but playback could not start. Tap to retry.');
          }
        }
      }
    } catch (error) {
      final wasCancelled = error is DioException &&
          error.type == DioExceptionType.cancel;
      if (!wasCancelled && mounted) {
        debugPrint('Zenora music download failed: $error');
        setState(() => _errorMessage =
            'Download failed. Tap to retry.');
      }
    } finally {
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _receivedBytes = 0;
          _totalBytes = 0;
        });
      }
    }
  }

  void _handlePlaybackChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _seekTo(double seconds) async {
    if (!_isCurrent) return;
    await _playback.seekTo(Duration(milliseconds: (seconds * 1000).round()));
  }

  String _formatTime(Duration value) {
    final seconds = value.inSeconds < 0 ? 0 : value.inSeconds;
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${remainder.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _restoreGeneration++;
    _selectionHighlightTimer?.cancel();
    _playback.currentTrackNotifier.removeListener(_handlePlaybackChanged);
    ZenoraMediaTransferManager.instance.revisionNotifier.removeListener(_handlePlaybackChanged);
    _positionSubscription?.cancel();
    _durationSubscription?.cancel();
    _playerStateSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeColors = ZenoraThemeColors.of(context);
    final foregroundColor = widget.isSentByMe
        ? themeColors.outgoingBubbleText
        : themeColors.incomingText;
    final metadataColor = widget.isSentByMe
        ? themeColors.outgoingMetadata
        : themeColors.incomingMetadata;
    final active = _isCurrent;
    final duration = _duration;
    final position = _position;
    final maxSeconds = duration.inMilliseconds > 0
        ? duration.inMilliseconds / 1000
        : 1.0;
    final currentSeconds =
        position.inMilliseconds.clamp(
              0,
              duration.inMilliseconds > 0 ? duration.inMilliseconds : 0,
            ) /
            1000;
    final hasLocalFile = (_localFilePath ?? '').trim().isNotEmpty;
    final sharedTransfer = ZenoraMediaTransferManager.instance.isDownloading(_cacheKey);
    final isTransferring = widget.isUploading || _isDownloading || sharedTransfer;
    final transferProgress = widget.isUploading
        ? widget.uploadProgress.clamp(0.0, 1.0).toDouble()
        : (_totalBytes > 0
            ? _downloadProgress
            : ZenoraMediaTransferManager.instance.progressFor(_cacheKey));

    return Directionality(
      textDirection: TextDirection.ltr,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        constraints: const BoxConstraints(maxWidth: 310),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          // Keep the outgoing music card translucent over the selected
          // bubble gradient while using a neutral incoming surface in Light.
          color: widget.isSentByMe
              ? themeColors.outgoingMediaSurface
              : themeColors.incomingMediaSurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _selectionHighlightActive
                ? themeColors.mediaProgressFill
                : metadataColor.withOpacity(0.18),
            width: _selectionHighlightActive ? 2 : 1,
          ),
          boxShadow: _selectionHighlightActive
              ? <BoxShadow>[
                  BoxShadow(
                    color: themeColors.mediaProgressFill.withOpacity(0.22),
                    blurRadius: 16,
                    spreadRadius: 1,
                  ),
                ]
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ZenoraMusicArtworkActionButton(
                  action: widget.uploadFailed || _errorMessage != null
                      ? ZenoraTelegramMediaActionType.retry
                      : hasLocalFile
                          ? (_isPlaying
                              ? ZenoraTelegramMediaActionType.pause
                              : ZenoraTelegramMediaActionType.play)
                          : ZenoraTelegramMediaActionType.download,
                  artworkUrl: widget.artworkUrl,
                  artworkPath: widget.artworkPath,
                  size: 40,
                  showProgress: isTransferring,
                  progress: widget.isUploading
                      ? (transferProgress != null && transferProgress > 0 ? transferProgress : null)
                      : transferProgress,
                  tooltip: widget.isUploading
                      ? 'Cancel upload'
                      : ((_isDownloading || sharedTransfer)
                          ? 'Cancel download'
                          : (widget.uploadFailed
                              ? 'Retry upload'
                              : (hasLocalFile
                                  ? (_isPlaying ? 'Pause' : 'Play')
                                  : 'Download music'))),
                  onPressed: _handleMainAction,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title.trim().isEmpty ? 'Music' : widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: foregroundColor,
                          fontSize: 12,
                          height: 1.35,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.artist.trim().isNotEmpty
                            ? widget.artist
                            : widget.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: metadataColor,
                          fontSize: 10,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (active && duration.inMilliseconds > 0) ...[
              const SizedBox(height: 5),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 5),
                  overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 9),
                  activeTrackColor: themeColors.mediaProgressFill,
                  inactiveTrackColor: widget.isSentByMe
                      ? themeColors.outgoingMetadata.withOpacity(0.28)
                      : themeColors.mediaProgressTrack,
                  thumbColor: themeColors.mediaProgressFill,
                ),
                child: SizedBox(
                  height: 18,
                  child: Slider(
                    min: 0,
                    max: maxSeconds,
                    value: currentSeconds.clamp(0.0, maxSeconds).toDouble(),
                    onChanged: _seekTo,
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _formatTime(position),
                    style: TextStyle(
                      color: metadataColor,
                      fontSize: 9,
                    ),
                  ),
                  Text(
                    _formatTime(duration),
                    style: TextStyle(
                      color: metadataColor,
                      fontSize: 9,
                    ),
                  ),
                ],
              ),
            ],
            if (widget.uploadFailed || _errorMessage != null)
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  widget.uploadFailed
                      ? (widget.uploadError ?? 'Music upload failed. Tap to retry.')
                      : _errorMessage!,
                  textAlign: TextAlign.left,
                  style: TextStyle(
                    color: Colors.redAccent,
                    fontSize: 10,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Compact persistent player displayed above the messages in the active chat.
/// It stays hidden until this conversation owns an active track.
class ZenoraMusicMiniPlayer extends StatelessWidget {
  const ZenoraMusicMiniPlayer({
    super.key,
    required this.roomId,
  });

  final String roomId;

  Future<void> _open(BuildContext context) async {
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

  @override
  Widget build(BuildContext context) {
    final service = ZenoraMusicPlaybackService.instance;
    return ValueListenableBuilder<ZenoraMusicTrack?>(
      valueListenable: service.currentTrackNotifier,
      builder: (context, track, _) {
        final themeColors = ZenoraThemeColors.of(context);
        if (!zenoraMusicMiniPlayerShouldShow(roomId, track)) {
          return const SizedBox.shrink();
        }
        final activeTrack = track!;

        return Padding(
          padding: const EdgeInsets.fromLTRB(9, 4, 9, 5),
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            decoration: BoxDecoration(
              color: themeColors.composerSurface,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: ZenoraThemeColors.of(context).drawerSecondaryText.withOpacity(0.18),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.12),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(9),
                    onTap: () => _open(context),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            width: 36,
                            height: 36,
                            child: (activeTrack.artworkPath ?? '').trim().isNotEmpty &&
                                    File(activeTrack.artworkPath!).existsSync()
                                ? Image.file(
                                    File(activeTrack.artworkPath!),
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) =>
                                        _miniArtworkFallback(context),
                                  )
                                : (activeTrack.artworkUrl.isNotEmpty
                                    ? Image.network(
                                        activeTrack.artworkUrl,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) =>
                                            _miniArtworkFallback(context),
                                      )
                                    : _miniArtworkFallback(context)),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                activeTrack.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: themeColors.composerText,
                                  fontSize: 12,
                                  height: 1.25,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                activeTrack.artist.isEmpty
                                    ? activeTrack.fileName
                                    : activeTrack.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: themeColors.composerSecondaryText,
                                  fontSize: 10,
                                  height: 1.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                StreamBuilder<PlayerState>(
                  stream: service.playerStateStream,
                  initialData: service.player.playerState,
                  builder: (context, snapshot) {
                    final playing = snapshot.data?.playing ?? service.isPlaying;
                    return IconButton(
                      constraints: const BoxConstraints.tightFor(
                        width: 32,
                        height: 32,
                      ),
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                      tooltip: playing ? 'Pause' : 'Resume playback',
                      onPressed: () => unawaited(service.togglePlayback()),
                      icon: Icon(
                        playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: themeColors.composerText,
                        size: 19,
                      ),
                    );
                  },
                ),
                IconButton(
                  constraints: const BoxConstraints.tightFor(
                    width: 32,
                    height: 32,
                  ),
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Stop playback',
                  onPressed: () => unawaited(service.stopPlayback()),
                  icon: Icon(
                    Icons.close_rounded,
                    color: themeColors.composerSecondaryText.withOpacity(0.72),
                    size: 17,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _miniArtworkFallback(BuildContext context) => Container(
        color: ZenoraThemeColors.of(context).composerSurface,
        alignment: Alignment.center,
        child: Icon(
          Icons.music_note_rounded,
          color: Theme.of(context).colorScheme.primary,
          size: 20,
        ),
      );
}

/// Expanded music player inside the existing modal bottom sheet.
/// The conversation queue scrolls independently while the now-playing dock
/// remains anchored at the bottom, following the ZenoraChat web composition.
class ZenoraMusicPlayerSheet extends StatefulWidget {
  const ZenoraMusicPlayerSheet({
    super.key,
    required this.roomId,
  });

  final String roomId;

  @override
  State<ZenoraMusicPlayerSheet> createState() =>
      _ZenoraMusicPlayerSheetState();
}

class _ZenoraMusicPlayerSheetState extends State<ZenoraMusicPlayerSheet> {
  final ZenoraMusicPlaybackService _service =
      ZenoraMusicPlaybackService.instance;
  bool _queueLoading = true;
  String? _queueErrorMessage;

  late final ValueListenable<List<ZenoraMusicTrack>> _roomQueueListenable;

  @override
  void initState() {
    super.initState();
    _roomQueueListenable = _service.queueListenableForRoom(widget.roomId);
    unawaited(_loadQueue());
  }

  Future<void> _loadQueue() async {
    if (mounted) {
      setState(() {
        _queueLoading = true;
        _queueErrorMessage = null;
      });
    }
    try {
      await _service.loadRoomQueue(widget.roomId, force: true);
    } catch (error) {
      debugPrint('Zenora music queue fetch failed: $error');
      if (mounted) {
        final errorText = error.toString();
        setState(() {
          if (errorText.contains('ROOM_NOT_FOUND') ||
              errorText.contains('FORBIDDEN') ||
              errorText.contains('ROOM_BLOCKED')) {
            _queueErrorMessage = 'Access to this chat’s music could not be verified.';
          } else if (errorText.contains('MEDIA_SCHEMA_UNAVAILABLE')) {
            _queueErrorMessage = 'The server media schema is not available yet.';
          } else if (errorText.contains('MUSIC_LIST_BAD_JSON') ||
              errorText.contains('MUSIC_LIST_INVALID_RESPONSE')) {
            _queueErrorMessage = 'The server returned an invalid music list.';
          } else if (errorText.contains('PAGINATION')) {
            _queueErrorMessage = 'The full music queue could not be loaded.';
          } else {
            _queueErrorMessage =
                'Could not load the music queue. Check your connection and chat access.';
          }
        });
      }
    } finally {
      if (mounted) setState(() => _queueLoading = false);
    }
  }

  Future<void> _refreshQueue() async {
    if (_queueLoading) return;
    await _loadQueue();
  }


  void _showTrackActionNotice(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? ZenoraThemeColors.of(context).error : ZenoraThemeColors.of(context).surface,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
  }

  Future<void> _handleTrackMenuAction(
    String action,
    ZenoraMusicTrack track,
  ) async {
    if (action == 'show_in_chat') {
      await openMusicTrackInChat(
        context: context,
        roomId: track.roomId,
        messageId: track.messageId,
        uploadId: track.uploadId,
      );
      return;
    }
    if (action == 'forward') {
      await openForwardMusicTrackDestination(
        context: context,
        sourceRoomId: track.roomId,
        messageId: int.tryParse(track.messageId) ?? 0,
        uploadId: track.uploadId,
      );
      return;
    }
    if (action != 'save') return;

    _showTrackActionNotice('Saving to Music…');
    try {
      await ZenoraMusicExportService.instance.saveTrack(track);
      if (mounted) _showTrackActionNotice('Saved to Music.');
    } catch (error) {
      debugPrint('Zenora music export failed: $error');
      if (mounted) {
        _showTrackActionNotice('Could not save this track: $error', isError: true);
      }
    }
  }

  String _formatTime(Duration value) {
    final seconds = value.inSeconds < 0 ? 0 : value.inSeconds;
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${remainder.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final themeColors = ZenoraThemeColors.of(context);
    final screenHeight = MediaQuery.of(context).size.height;
    return Container(
      height: screenHeight * 0.94,
      margin: const EdgeInsets.only(top: 38),
      decoration: BoxDecoration(
        color: themeColors.surfaceSecondary,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(25),
        ),
        border: Border.all(
          color: themeColors.primaryText.withOpacity(0.12),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            const SizedBox(height: 9),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: themeColors.primaryText.withOpacity(0.30),
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Chat music',
                          style: TextStyle(
                            color: themeColors.primaryText,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Queue and now playing',
                          style: TextStyle(
                            color: themeColors.secondaryText,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close player',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: themeColors.primaryText,
                      size: 28,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ValueListenableBuilder<List<ZenoraMusicTrack>>(
                valueListenable: _roomQueueListenable,
                builder: (context, tracks, _) {
                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 5, 12, 7),
                        child: Row(
                          children: [
                            Icon(
                              Icons.queue_music_rounded,
                              color: themeColors.primaryText,
                              size: 19,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                'This chat’s queue · ${tracks.length}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: themeColors.primaryText,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            if (_queueLoading)
                              const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            IconButton(
                              tooltip: 'Refresh queue',
                              visualDensity: VisualDensity.compact,
                              onPressed: _queueLoading
                                  ? null
                                  : () => unawaited(_refreshQueue()),
                              icon: Icon(
                                Icons.refresh_rounded,
                                color: themeColors.primaryAccent,
                                size: 19,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_queueErrorMessage != null && tracks.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 7),
                          child: Row(
                            children: [
                              Icon(
                                Icons.warning_amber_rounded,
                                color: themeColors.error,
                                size: 15,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  _queueErrorMessage!,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: themeColors.error,
                                    fontSize: 10,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: _queueLoading
                                    ? null
                                    : () => unawaited(_refreshQueue()),
                                child: Text('Retry'),
                              ),
                            ],
                          ),
                        ),
                      Expanded(
                        child: tracks.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(22),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (_queueLoading)
                                        const SizedBox(
                                          width: 22,
                                          height: 22,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      else if (_queueErrorMessage != null)
                                        Icon(
                                          Icons.cloud_off_rounded,
                                          color: themeColors.error,
                                          size: 28,
                                        )
                                      else
                                        Icon(
                                          Icons.queue_music_rounded,
                                          color: themeColors.secondaryText,
                                          size: 28,
                                        ),
                                      const SizedBox(height: 10),
                                      Text(
                                        _queueLoading
                                            ? 'Loading music…'
                                            : (_queueErrorMessage ??
                                                'No music found in this chat.'),
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: _queueErrorMessage != null
                                              ? themeColors.error
                                              : themeColors.primaryText.withOpacity(0.65),
                                          fontSize: 12,
                                        ),
                                      ),
                                      if (!_queueLoading &&
                                          _queueErrorMessage != null) ...[
                                        const SizedBox(height: 8),
                                        TextButton.icon(
                                          onPressed: () =>
                                              unawaited(_refreshQueue()),
                                          icon: Icon(
                                            Icons.refresh_rounded,
                                            size: 16,
                                          ),
                                          label: Text('Retry'),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              )
                            : ListView.separated(
                                padding: EdgeInsets.zero,
                                itemCount: tracks.length,
                                separatorBuilder: (_, __) => Divider(
                                  height: 1,
                                  indent: 90,
                                  endIndent: 16,
                                  color: themeColors.divider,
                                ),
                                itemBuilder: (context, index) {
                                  final item = tracks[index];
                                  final active = _service.currentTrackNotifier.value;
                                  final current =
                                      active?.cacheKey == item.cacheKey &&
                                      active?.roomId == widget.roomId;

                                  return ZenoraMusicTrackRow(
                                    track: item,
                                    highlighted: current,
                                    showOverflowMenu: true,
                                    onOverflowAction: (action) =>
                                        unawaited(_handleTrackMenuAction(action, item)),
                                  );
                                },
                              ),
                      ),
                    ],
                  );
                },
              ),
            ),
            _buildPlayerDock(),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }

  Widget _buildPlayerDock() {
    return ValueListenableBuilder<ZenoraMusicTrack?>(
      valueListenable: _service.currentTrackNotifier,
      builder: (context, track, _) {
        final themeColors = ZenoraThemeColors.of(context);
        if (track == null || track.roomId != widget.roomId) {
          return Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
            decoration: BoxDecoration(
              color: themeColors.surface,
              border: Border(
                top: BorderSide(color: themeColors.primaryText.withOpacity(0.08)),
              ),
            ),
            child: Text(
              'No track from this chat is currently playing.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: themeColors.secondaryText,
                fontSize: 11,
              ),
            ),
          );
        }
        return _buildDockForTrack(context, track);
      },
    );
  }

  Widget _buildDockForTrack(BuildContext context, ZenoraMusicTrack track) {
    final themeColors = ZenoraThemeColors.of(context);
    final fallbackDuration = Duration(seconds: track.durationSeconds);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(15, 11, 15, 8),
      decoration: BoxDecoration(
        color: themeColors.surface,
        border: Border(
          top: BorderSide(color: themeColors.primaryText.withOpacity(0.08)),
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
                  width: 50,
                  height: 50,
                  child: (track.artworkPath ?? '').trim().isNotEmpty &&
                          File(track.artworkPath!).existsSync()
                      ? Image.file(
                          File(track.artworkPath!),
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => _dockArtworkFallback(context),
                        )
                      : (track.artworkUrl.isNotEmpty
                          ? Image.network(
                              track.artworkUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => _dockArtworkFallback(context),
                            )
                          : _dockArtworkFallback(context)),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: themeColors.primaryText,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      track.artist.isEmpty ? track.album : track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: themeColors.secondaryText,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          StreamBuilder<Duration>(
            stream: _service.positionStream,
            initialData: _service.player.position,
            builder: (context, positionSnapshot) {
              return StreamBuilder<Duration?>(
                stream: _service.durationStream,
                initialData: _service.player.duration,
                builder: (context, durationSnapshot) {
                  final duration = durationSnapshot.data ?? fallbackDuration;
                  final position = positionSnapshot.data ?? Duration.zero;
                  final maxMs = duration.inMilliseconds > 0
                      ? duration.inMilliseconds.toDouble()
                      : 1.0;
                  final currentMs = position.inMilliseconds
                      .clamp(
                        0,
                        duration.inMilliseconds > 0
                            ? duration.inMilliseconds
                            : 0,
                      )
                      .toDouble();
                  return Column(
                    children: [
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 5,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 9,
                            ),
                            activeTrackColor: themeColors.primaryAccent,
                            inactiveTrackColor:
                                themeColors.primaryText.withOpacity(0.17),
                            thumbColor: themeColors.primaryAccent,
                          ),
                          child: SizedBox(
                            height: 24,
                            child: Slider(
                              min: 0,
                              max: maxMs,
                              value: currentMs.clamp(0.0, maxMs).toDouble(),
                              onChanged: duration.inMilliseconds > 0
                                  ? (value) => unawaited(
                                        _service.seekTo(
                                          Duration(milliseconds: value.round()),
                                        ),
                                      )
                                  : null,
                            ),
                          ),
                        ),
                      ),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _formatTime(position),
                              textAlign: TextAlign.left,
                              style: TextStyle(
                                color: themeColors.secondaryText,
                                fontSize: 9,
                              ),
                            ),
                            Text(
                              _formatTime(duration),
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                color: themeColors.secondaryText,
                                fontSize: 9,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
          const SizedBox(height: 3),
          StreamBuilder<PlayerState>(
            stream: _service.playerStateStream,
            initialData: _service.player.playerState,
            builder: (context, snapshot) {
              final playing = snapshot.data?.playing ?? _service.isPlaying;
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    tooltip: 'Shuffle',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _service.toggleShuffle()),
                    icon: Icon(
                      Icons.shuffle_rounded,
                      color: _service.shuffleEnabled
                          ? themeColors.primaryAccent
                          : themeColors.secondaryText,
                      size: 20,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Previous track',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => unawaited(_service.previousTrack()),
                    icon: Icon(
                      Icons.skip_previous_rounded,
                      color: themeColors.primaryText,
                      size: 29,
                    ),
                  ),
                  Container(
                    width: 48,
                    height: 48,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: themeColors.primaryAccent,
                      shape: BoxShape.circle,
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        if ((track.artworkPath ?? '').trim().isNotEmpty &&
                            File(track.artworkPath!).existsSync())
                          Positioned.fill(
                            child: Image.file(
                              File(track.artworkPath!),
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => _dockArtworkFallback(context),
                            ),
                          )
                        else if (track.artworkUrl.isNotEmpty)
                          Positioned.fill(
                            child: Image.network(
                              track.artworkUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => _dockArtworkFallback(context),
                            ),
                          ),
                        if (((track.artworkPath ?? '').trim().isNotEmpty &&
                                File(track.artworkPath!).existsSync()) ||
                            track.artworkUrl.isNotEmpty)
                          const Positioned.fill(
                            child: ColoredBox(color: Color(0x66000000)),
                          ),
                        IconButton(
                          tooltip: playing ? 'Pause' : 'Play',
                          onPressed: () => unawaited(_service.togglePlayback()),
                          icon: Icon(
                            playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 28,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next track',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => unawaited(_service.nextTrack()),
                    icon: Icon(
                      Icons.skip_next_rounded,
                      color: themeColors.primaryText,
                      size: 29,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Repeat',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _service.cycleRepeatMode()),
                    icon: Icon(
                      Icons.repeat_rounded,
                      color: _service.repeatMode == 'off'
                          ? themeColors.secondaryText
                          : themeColors.primaryAccent,
                      size: 20,
                    ),
                  ),
                ],
              );
            },
          ),
          Row(
            children: [
              Icon(
                Icons.volume_down_rounded,
                color: themeColors.secondaryText,
                size: 17,
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2,
                    thumbShape:
                        const RoundSliderThumbShape(enabledThumbRadius: 4),
                    overlayShape:
                        const RoundSliderOverlayShape(overlayRadius: 7),
                    activeTrackColor: themeColors.primaryAccent,
                    inactiveTrackColor:
                        themeColors.primaryText.withOpacity(0.14),
                    thumbColor: themeColors.primaryAccent,
                  ),
                  child: SizedBox(
                    height: 22,
                    child: Slider(
                      min: 0,
                      max: 1,
                      value: _service.volume.clamp(0.0, 1.0).toDouble(),
                      onChanged: (value) {
                        setState(() {});
                        unawaited(_service.setVolume(value));
                      },
                    ),
                  ),
                ),
              ),
              Icon(
                Icons.volume_up_rounded,
                color: themeColors.secondaryText,
                size: 17,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dockArtworkFallback(BuildContext context) => Container(
        color: ZenoraThemeColors.of(context).surface,
        alignment: Alignment.center,
        child: Icon(
          Icons.album_rounded,
          color: ZenoraThemeColors.of(context).primaryText.withOpacity(0.55),
          size: 27,
        ),
      );
}
