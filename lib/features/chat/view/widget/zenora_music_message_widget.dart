import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/core/services/zenora_local_media_variant_service.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_playback_service.dart';

class ZenoraMusicMessageWidget extends StatefulWidget {
  const ZenoraMusicMessageWidget({
    super.key,
    required this.roomId,
    required this.messageId,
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
    this.isUploading = false,
    this.uploadProgress = 0,
    this.uploadFailed = false,
    this.uploadError,
    this.onCancelUpload,
    this.onRetryUpload,
  });

  final String roomId;
  final String messageId;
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
  String? _artworkVariantPath;
  int _artworkGeneration = 0;
  int _restoreGeneration = 0;

  ZenoraMusicTrack get _track => ZenoraMusicTrack(
        id: 'music-${widget.messageId}',
        roomId: widget.roomId,
        messageId: widget.messageId,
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
    _playback.currentTrackNotifier.addListener(_handlePlaybackChanged);
    _positionSubscription = _playback.positionStream.listen((_) {
      if (mounted && _isCurrent) setState(() {});
    });
    _durationSubscription = _playback.durationStream.listen((_) {
      if (mounted && _isCurrent) setState(() {});
    });
    _playerStateSubscription = _playback.playerStateStream.listen((_) {
      if (mounted && _isCurrent) setState(() {});
    });
    unawaited(_restoreCachedFile());
    unawaited(_restoreArtworkVariant());
  }

  @override
  void didUpdateWidget(covariant ZenoraMusicMessageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath ||
        oldWidget.downloadUrl != widget.downloadUrl ||
        oldWidget.messageId != widget.messageId ||
        oldWidget.roomId != widget.roomId) {
      _localFilePath = widget.filePath;
      _errorMessage = null;
      unawaited(_restoreCachedFile());
    }
    if (oldWidget.artworkPath != widget.artworkPath ||
        oldWidget.artworkUrl != widget.artworkUrl ||
        oldWidget.messageId != widget.messageId ||
        oldWidget.roomId != widget.roomId) {
      _artworkVariantPath = null;
      unawaited(_restoreArtworkVariant());
    }
  }

  Future<void> _restoreArtworkVariant() async {
    final generation = ++_artworkGeneration;
    final localPath = (widget.artworkPath ?? '').trim();
    final service = ZenoraLocalMediaVariantService.instance;
    File? variant;

    if (localPath.isNotEmpty && await File(localPath).exists()) {
      variant = await service.createVariantFromFile(
        sourcePath: localPath,
        cacheKey: 'music-artwork-local-${widget.roomId}-${widget.messageId}',
        maxWidth: 256,
        maxHeight: 256,
        fit: 'cover',
        quality: 82,
      );
    } else if (widget.artworkUrl.trim().isNotEmpty) {
      variant = await service.createProtectedImageVariantFromPublicUrl(
        publicUrl: widget.artworkUrl,
        cacheKey: 'music-artwork-remote-${widget.roomId}-${widget.messageId}',
        maxWidth: 256,
        maxHeight: 256,
        fit: 'cover',
        quality: 82,
      );
    }

    if (!mounted || generation != _artworkGeneration) return;
    final nextPath = variant != null && variant.existsSync() ? variant.path : null;
    if (_artworkVariantPath != nextPath) {
      setState(() => _artworkVariantPath = nextPath);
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
    if (_isDownloading) {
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
                'پخش موسیقی ناموفق بود؛ دوباره تلاش کنید');
          }
          return;
        }
      }
      if (mounted) setState(() => _localFilePath = null);
    }
    await _downloadMusic();
  }

  Future<void> _downloadMusic() async {
    final url = widget.downloadUrl.trim();
    if (url.isEmpty) {
      setState(() => _errorMessage = 'مسیر دانلود موسیقی دریافت نشد');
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

      // The first tap should both download and start playback. Keep the
      // downloaded file cached even if the decoder/player rejects the media.
      try {
        await _playback.playTrack(_track, path);
        if (mounted) setState(() => _errorMessage = null);
      } catch (playbackError) {
        debugPrint('Zenora music playback after download failed: $playbackError');
        if (mounted) {
          setState(() => _errorMessage =
              'دانلود انجام شد، اما پخش موسیقی شروع نشد؛ دوباره تلاش کنید');
        }
      }
    } catch (error) {
      if (mounted) {
        debugPrint('Zenora music download failed: $error');
        setState(() => _errorMessage =
            'دانلود ناموفق بود؛ برای تلاش مجدد بزنید');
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
    return '$minutes:${remainder.toString().padLeft(2, '0')}';
  }

  Widget _buildArtworkLayer() {
    final variantPath = (_artworkVariantPath ?? '').trim();
    if (variantPath.isNotEmpty && File(variantPath).existsSync()) {
      return Positioned.fill(
        child: Image.file(
          File(variantPath),
          fit: BoxFit.cover,
          cacheWidth: 256,
          cacheHeight: 256,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => const SizedBox.expand(),
        ),
      );
    }
    final localPath = (widget.artworkPath ?? '').trim();
    if (localPath.isNotEmpty && File(localPath).existsSync()) {
      return Positioned.fill(
        child: Image.file(
          File(localPath),
          fit: BoxFit.cover,
          cacheWidth: 256,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => const SizedBox.expand(),
        ),
      );
    }
    final artworkUrl = widget.artworkUrl.trim();
    if (artworkUrl.isNotEmpty) {
      return Positioned.fill(
        child: Image.network(
          artworkUrl,
          fit: BoxFit.cover,
          cacheWidth: 256,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => const SizedBox.expand(),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  @override
  void dispose() {
    _restoreGeneration++;
    _artworkGeneration++;
    _playback.currentTrackNotifier.removeListener(_handlePlaybackChanged);
    _positionSubscription?.cancel();
    _durationSubscription?.cancel();
    _playerStateSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
    final isTransferring = widget.isUploading || _isDownloading;
    final transferProgress = widget.isUploading
        ? widget.uploadProgress.clamp(0.0, 1.0).toDouble()
        : _downloadProgress;

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 310),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          // Outgoing music cards get a subtle dark-glass tint so white metadata
          // remains legible over the existing purple sent-message gradient.
          color: widget.isSentByMe
              ? const Color(0x5521163B)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: Palette.primaryText.withOpacity(0.10),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Tooltip(
                  message: widget.isUploading
                      ? 'Cancel upload'
                      : (_isDownloading
                          ? 'Cancel download'
                          : (widget.uploadFailed
                              ? 'Retry upload'
                              : (hasLocalFile
                                  ? (_isPlaying ? 'Pause' : 'Play')
                                  : 'Download music'))),
                  child: Material(
                    color: Palette.accent,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _handleMainAction,
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            if (!isTransferring) _buildArtworkLayer(),
                            if (!isTransferring &&
                                ((widget.artworkPath ?? '').trim().isNotEmpty ||
                                    widget.artworkUrl.trim().isNotEmpty))
                              Positioned.fill(
                                child: ColoredBox(
                                  color: Colors.black.withOpacity(0.28),
                                ),
                              ),
                            if (isTransferring)
                              SizedBox(
                                width: 36,
                                height: 36,
                                child: CircularProgressIndicator(
                                  value: (widget.isUploading && transferProgress <= 0) ||
                                          (_isDownloading && _totalBytes <= 0)
                                      ? null
                                      : transferProgress,
                                  strokeWidth: 2,
                                  backgroundColor:
                                      Colors.white.withOpacity(0.20),
                                  valueColor:
                                      const AlwaysStoppedAnimation<Color>(
                                    Colors.white,
                                  ),
                                ),
                              ),
                            Icon(
                              isTransferring
                                  ? Icons.close_rounded
                                  : (widget.uploadFailed
                                      ? Icons.refresh_rounded
                                      : (hasLocalFile
                                          ? (_isPlaying
                                              ? Icons.pause_rounded
                                              : Icons.play_arrow_rounded)
                                          : (_errorMessage != null
                                              ? Icons.refresh_rounded
                                              : Icons.download_rounded))),
                              color: Colors.white,
                              size: 21,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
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
                          color: widget.isSentByMe
                              ? Colors.white
                              : Palette.primaryText,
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
                          color: widget.isSentByMe
                              ? const Color(0xFFE9E2FF)
                              : Palette.accentText,
                          fontSize: 10,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_isDownloading && !widget.isUploading) ...[
              const SizedBox(height: 7),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: _totalBytes > 0 ? _downloadProgress : null,
                  minHeight: 3,
                  backgroundColor:
                      Palette.primaryText.withOpacity(0.10),
                  valueColor:
                      const AlwaysStoppedAnimation<Color>(Palette.accent),
                ),
              ),
            ] else if (active && duration.inMilliseconds > 0) ...[
              const SizedBox(height: 5),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 5),
                  overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 9),
                  activeTrackColor: Palette.accent,
                  inactiveTrackColor:
                      Palette.primaryText.withOpacity(0.16),
                  thumbColor: Palette.accent,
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
                    style: const TextStyle(
                      color: Palette.accentText,
                      fontSize: 9,
                    ),
                  ),
                  Text(
                    _formatTime(duration),
                    style: const TextStyle(
                      color: Palette.accentText,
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
                  style: const TextStyle(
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
              color: Palette.secondary,
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: Palette.primaryText.withOpacity(0.10),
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
                                        _miniArtworkFallback(),
                                  )
                                : (activeTrack.artworkUrl.isNotEmpty
                                    ? Image.network(
                                        activeTrack.artworkUrl,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) =>
                                            _miniArtworkFallback(),
                                      )
                                    : _miniArtworkFallback()),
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
                                style: const TextStyle(
                                  color: Palette.primaryText,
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
                                style: const TextStyle(
                                  color: Palette.accentText,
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
                      tooltip: playing ? 'توقف' : 'ادامه پخش',
                      onPressed: () => unawaited(service.togglePlayback()),
                      icon: Icon(
                        playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: Palette.primaryText,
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
                  tooltip: 'توقف کامل',
                  onPressed: () => unawaited(service.stopPlayback()),
                  icon: Icon(
                    Icons.close_rounded,
                    color: Palette.primaryText.withOpacity(0.72),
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

  Widget _miniArtworkFallback() => Container(
        color: Palette.trinary,
        alignment: Alignment.center,
        child: const Icon(
          Icons.music_note_rounded,
          color: Palette.accent,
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
  String? _loadingTrackId;
  double? _downloadProgress;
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
            _queueErrorMessage = 'دسترسی به موسیقی این گفتگو تأیید نشد.';
          } else if (errorText.contains('MEDIA_SCHEMA_UNAVAILABLE')) {
            _queueErrorMessage = 'ساختار رسانه در سرور آماده نیست.';
          } else if (errorText.contains('MUSIC_LIST_BAD_JSON') ||
              errorText.contains('MUSIC_LIST_INVALID_RESPONSE')) {
            _queueErrorMessage = 'پاسخ سرور برای فهرست موسیقی معتبر نیست.';
          } else if (errorText.contains('PAGINATION')) {
            _queueErrorMessage = 'دریافت کامل صف موسیقی از سرور ناموفق بود.';
          } else {
            _queueErrorMessage =
                'دریافت صف موسیقی ناموفق بود؛ اتصال و دسترسی گفتگو را بررسی کنید.';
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

  Future<void> _playQueueTrack(ZenoraMusicTrack track) async {
    if (_loadingTrackId != null) return;
    setState(() {
      _loadingTrackId = track.id;
      _downloadProgress = null;
    });
    try {
      final path = await _service.downloadTrack(
        track,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _downloadProgress = total > 0
                ? (received / total).clamp(0.0, 1.0).toDouble()
                : null;
          });
        },
      );
      if (!mounted) return;
      await _service.playTrack(track.copyWith(filePath: path), path);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('پخش این آهنگ امکان‌پذیر نشد')),
        );
      }
      debugPrint('Zenora queued music track failed: $error');
    } finally {
      if (mounted) {
        setState(() {
          _loadingTrackId = null;
          _downloadProgress = null;
        });
      }
    }
  }

  String _formatTime(Duration value) {
    final seconds = value.inSeconds < 0 ? 0 : value.inSeconds;
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    return '$minutes:${remainder.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.of(context).size.height;
    return Container(
      height: screenHeight * 0.94,
      margin: const EdgeInsets.only(top: 38),
      decoration: BoxDecoration(
        color: Palette.secondary,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(25),
        ),
        border: Border.all(
          color: Palette.primaryText.withOpacity(0.12),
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
                color: Palette.primaryText.withOpacity(0.30),
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 8, 4),
              child: Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'موسیقی گفتگو',
                          style: TextStyle(
                            color: Palette.primaryText,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'صف پخش و آهنگ فعلی',
                          style: TextStyle(
                            color: Palette.accentText,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'بستن پلیر',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: Palette.primaryText,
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
                            const Icon(
                              Icons.queue_music_rounded,
                              color: Palette.primaryText,
                              size: 19,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                'صف پخش همین گفتگو · ${tracks.length}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Palette.primaryText,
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
                              tooltip: 'بارگذاری دوباره صف',
                              visualDensity: VisualDensity.compact,
                              onPressed: _queueLoading
                                  ? null
                                  : () => unawaited(_refreshQueue()),
                              icon: const Icon(
                                Icons.refresh_rounded,
                                color: Palette.accent,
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
                              const Icon(
                                Icons.warning_amber_rounded,
                                color: Palette.error,
                                size: 15,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  _queueErrorMessage!,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Palette.error,
                                    fontSize: 10,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: _queueLoading
                                    ? null
                                    : () => unawaited(_refreshQueue()),
                                child: const Text('تلاش مجدد'),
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
                                        const Icon(
                                          Icons.cloud_off_rounded,
                                          color: Palette.error,
                                          size: 28,
                                        )
                                      else
                                        const Icon(
                                          Icons.queue_music_rounded,
                                          color: Palette.accentText,
                                          size: 28,
                                        ),
                                      const SizedBox(height: 10),
                                      Text(
                                        _queueLoading
                                            ? 'در حال دریافت فهرست موسیقی…'
                                            : (_queueErrorMessage ??
                                                'در این گفتگو آهنگی پیدا نشد'),
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: _queueErrorMessage != null
                                              ? Palette.error
                                              : Palette.primaryText.withOpacity(0.65),
                                          fontSize: 12,
                                        ),
                                      ),
                                      if (!_queueLoading &&
                                          _queueErrorMessage != null) ...[
                                        const SizedBox(height: 8),
                                        TextButton.icon(
                                          onPressed: () =>
                                              unawaited(_refreshQueue()),
                                          icon: const Icon(
                                            Icons.refresh_rounded,
                                            size: 16,
                                          ),
                                          label: const Text('تلاش مجدد'),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              )
                            : ListView.separated(
                                padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
                                itemCount: tracks.length,
                                separatorBuilder: (_, __) => Divider(
                                  height: 1,
                                  indent: 58,
                                  color: Palette.primaryText.withOpacity(0.06),
                                ),
                                itemBuilder: (context, index) {
                                  final item = tracks[index];
                                  final active = _service.currentTrackNotifier.value;
                                  final current =
                                      active?.cacheKey == item.cacheKey &&
                                      active?.roomId == widget.roomId;
                                  final isLoading = _loadingTrackId == item.id;

                                  return Material(
                                    color: current
                                        ? Palette.accent.withOpacity(0.10)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(12),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(12),
                                      onTap: () => _playQueueTrack(item),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 8,
                                        ),
                                        child: Row(
                                          children: [
                                            ClipRRect(
                                              borderRadius: BorderRadius.circular(9),
                                              child: SizedBox(
                                                width: 44,
                                                height: 44,
                                                child: item.artworkUrl.isNotEmpty
                                                    ? Image.network(
                                                        item.artworkUrl,
                                                        fit: BoxFit.cover,
                                                        errorBuilder: (_, __, ___) =>
                                                            _queueArtworkFallback(),
                                                      )
                                                    : _queueArtworkFallback(),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    item.title,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: Palette.primaryText,
                                                      fontSize: 13,
                                                      fontWeight: current
                                                          ? FontWeight.w700
                                                          : FontWeight.w600,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    item.artist.isEmpty
                                                        ? item.fileName
                                                        : item.artist,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      color: Palette.accentText,
                                                      fontSize: 11,
                                                    ),
                                                  ),
                                                  if (current)
                                                    const Padding(
                                                      padding: EdgeInsets.only(top: 3),
                                                      child: Text(
                                                        'در حال پخش',
                                                        style: TextStyle(
                                                          color: Palette.accent,
                                                          fontSize: 9,
                                                          fontWeight: FontWeight.w600,
                                                        ),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            if (isLoading)
                                              SizedBox(
                                                width: 23,
                                                height: 23,
                                                child: CircularProgressIndicator(
                                                  value: _downloadProgress,
                                                  strokeWidth: 2,
                                                ),
                                              )
                                            else
                                              Icon(
                                                current
                                                    ? Icons.equalizer_rounded
                                                    : Icons.play_arrow_rounded,
                                                color: current
                                                    ? Palette.accent
                                                    : Palette.primaryText.withOpacity(0.65),
                                                size: 22,
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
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
        if (track == null || track.roomId != widget.roomId) {
          return Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
            decoration: BoxDecoration(
              color: Palette.trinary,
              border: Border(
                top: BorderSide(color: Palette.primaryText.withOpacity(0.08)),
              ),
            ),
            child: const Text(
              'آهنگی از این گفتگو در حال پخش نیست',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Palette.accentText,
                fontSize: 11,
              ),
            ),
          );
        }
        return _buildDockForTrack(track);
      },
    );
  }

  Widget _buildDockForTrack(ZenoraMusicTrack track) {
    final fallbackDuration = Duration(seconds: track.durationSeconds);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(15, 11, 15, 8),
      decoration: BoxDecoration(
        color: Palette.trinary,
        border: Border(
          top: BorderSide(color: Palette.primaryText.withOpacity(0.08)),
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
                          errorBuilder: (_, __, ___) => _dockArtworkFallback(),
                        )
                      : (track.artworkUrl.isNotEmpty
                          ? Image.network(
                              track.artworkUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => _dockArtworkFallback(),
                            )
                          : _dockArtworkFallback()),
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
                      style: const TextStyle(
                        color: Palette.primaryText,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      track.artist.isEmpty ? track.album : track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Palette.accentText,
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
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          thumbShape:
                              const RoundSliderThumbShape(enabledThumbRadius: 5),
                          overlayShape:
                              const RoundSliderOverlayShape(overlayRadius: 9),
                          activeTrackColor: Palette.accent,
                          inactiveTrackColor:
                              Palette.primaryText.withOpacity(0.17),
                          thumbColor: Palette.accent,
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
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _formatTime(position),
                            style: const TextStyle(
                              color: Palette.accentText,
                              fontSize: 9,
                            ),
                          ),
                          Text(
                            _formatTime(duration),
                            style: const TextStyle(
                              color: Palette.accentText,
                              fontSize: 9,
                            ),
                          ),
                        ],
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
                    tooltip: 'پخش تصادفی',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _service.toggleShuffle()),
                    icon: Icon(
                      Icons.shuffle_rounded,
                      color: _service.shuffleEnabled
                          ? Palette.accent
                          : Palette.accentText,
                      size: 20,
                    ),
                  ),
                  IconButton(
                    tooltip: 'آهنگ قبلی',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => unawaited(_service.previousTrack()),
                    icon: const Icon(
                      Icons.skip_previous_rounded,
                      color: Palette.primaryText,
                      size: 29,
                    ),
                  ),
                  Container(
                    width: 48,
                    height: 48,
                    clipBehavior: Clip.antiAlias,
                    decoration: const BoxDecoration(
                      color: Palette.accent,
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
                              errorBuilder: (_, __, ___) => _dockArtworkFallback(),
                            ),
                          )
                        else if (track.artworkUrl.isNotEmpty)
                          Positioned.fill(
                            child: Image.network(
                              track.artworkUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => _dockArtworkFallback(),
                            ),
                          ),
                        if (((track.artworkPath ?? '').trim().isNotEmpty &&
                                File(track.artworkPath!).existsSync()) ||
                            track.artworkUrl.isNotEmpty)
                          const Positioned.fill(
                            child: ColoredBox(color: Color(0x66000000)),
                          ),
                        IconButton(
                          tooltip: playing ? 'توقف' : 'پخش',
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
                    tooltip: 'آهنگ بعدی',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => unawaited(_service.nextTrack()),
                    icon: const Icon(
                      Icons.skip_next_rounded,
                      color: Palette.primaryText,
                      size: 29,
                    ),
                  ),
                  IconButton(
                    tooltip: 'تکرار',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _service.cycleRepeatMode()),
                    icon: Icon(
                      Icons.repeat_rounded,
                      color: _service.repeatMode == 'off'
                          ? Palette.accentText
                          : Palette.accent,
                      size: 20,
                    ),
                  ),
                ],
              );
            },
          ),
          Row(
            children: [
              const Icon(
                Icons.volume_down_rounded,
                color: Palette.accentText,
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
                    activeTrackColor: Palette.accent,
                    inactiveTrackColor:
                        Palette.primaryText.withOpacity(0.14),
                    thumbColor: Palette.accent,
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
              const Icon(
                Icons.volume_up_rounded,
                color: Palette.accentText,
                size: 17,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _queueArtworkFallback() => Container(
        color: Palette.trinary,
        alignment: Alignment.center,
        child: const Icon(
          Icons.music_note_rounded,
          color: Palette.accent,
          size: 21,
        ),
      );

  Widget _dockArtworkFallback() => Container(
        color: Palette.trinary,
        alignment: Alignment.center,
        child: Icon(
          Icons.album_rounded,
          color: Palette.primaryText.withOpacity(0.55),
          size: 27,
        ),
      );
}
