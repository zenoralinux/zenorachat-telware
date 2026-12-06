import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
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
    this.mime = 'audio/mpeg',
    this.sizeBytes = 0,
    this.duration = 0,
    this.filePath,
  });

  final String roomId;
  final String messageId;
  final String title;
  final String artist;
  final String album;
  final String fileName;
  final String downloadUrl;
  final String artworkUrl;
  final String mime;
  final int sizeBytes;
  final int duration;
  final String? filePath;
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

  @override
  void dispose() {
    _restoreGeneration++;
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
        position.inMilliseconds.clamp(0, duration.inMilliseconds > 0
            ? duration.inMilliseconds
            : 0) /
            1000;
    final hasLocalFile = (_localFilePath ?? '').trim().isNotEmpty;

    return Container(
      constraints: const BoxConstraints(maxWidth: 340),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: Palette.secondary.withOpacity(0.88),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: Palette.primaryText.withOpacity(0.09)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: widget.artworkUrl.trim().isNotEmpty
                      ? Image.network(
                          widget.artworkUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => _musicArtworkFallback(),
                        )
                      : _musicArtworkFallback(),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title.trim().isEmpty ? 'Music' : widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Palette.primaryText,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      widget.artist.trim().isNotEmpty
                          ? widget.artist
                          : widget.fileName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Palette.primaryText.withOpacity(0.7),
                        fontSize: 11,
                      ),
                    ),
                    if (widget.album.trim().isNotEmpty)
                      Text(
                        widget.album,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Palette.primaryText.withOpacity(0.55),
                          fontSize: 10,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 5),
              SizedBox(
                width: 44,
                height: 44,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (_isDownloading)
                      SizedBox(
                        width: 39,
                        height: 39,
                        child: CircularProgressIndicator(
                          value: _totalBytes > 0 ? _downloadProgress : null,
                          strokeWidth: 2.5,
                          backgroundColor: Palette.primaryText.withOpacity(0.12),
                          valueColor:
                              const AlwaysStoppedAnimation<Color>(Palette.accent),
                        ),
                      ),
                    IconButton(
                      tooltip: _isDownloading
                          ? 'لغو دانلود'
                          : (hasLocalFile
                              ? (_isPlaying ? 'توقف' : 'پخش')
                              : 'دانلود موسیقی'),
                      onPressed: _handleMainAction,
                      icon: Icon(
                        _isDownloading
                            ? Icons.close_rounded
                            : (hasLocalFile
                                ? (_isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded)
                                : (_errorMessage != null
                                    ? Icons.refresh_rounded
                                    : Icons.download_rounded)),
                        color: Palette.primaryText,
                        size: 25,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          if (_isDownloading)
            LinearProgressIndicator(
              value: _totalBytes > 0 ? _downloadProgress : null,
              minHeight: 3,
              backgroundColor: Palette.primaryText.withOpacity(0.12),
              valueColor:
                  const AlwaysStoppedAnimation<Color>(Palette.accent),
            )
          else if (duration.inMilliseconds > 0)
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2.5,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
                activeTrackColor: Palette.accent,
                inactiveTrackColor: Palette.primaryText.withOpacity(0.18),
                thumbColor: Palette.accent,
              ),
              child: Slider(
                min: 0,
                max: maxSeconds,
                value: currentSeconds.clamp(0.0, maxSeconds).toDouble(),
                onChanged: active ? _seekTo : null,
              ),
            )
          else
            Container(
              height: 3,
              decoration: BoxDecoration(
                color: Palette.primaryText.withOpacity(0.12),
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                active ? _formatTime(position) : '00:00',
                style: TextStyle(
                    color: Palette.primaryText.withOpacity(0.7), fontSize: 10),
              ),
              Text(
                _formatTime(duration),
                style: TextStyle(
                    color: Palette.primaryText.withOpacity(0.7), fontSize: 10),
              ),
            ],
          ),
          if (_errorMessage != null)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  _errorMessage!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 10),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _musicArtworkFallback() {
    return Container(
      color: Palette.primaryText.withOpacity(0.08),
      alignment: Alignment.center,
      child: Icon(Icons.music_note_rounded,
          color: Palette.primaryText.withOpacity(0.65), size: 25),
    );
  }
}

/// Compact persistent player displayed above the messages in the active chat.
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
        if (track == null || track.roomId != roomId) {
          // Keep the conversation music queue discoverable before the first
          // track is played. The full queue opens from this lightweight row.
          return Padding(
            padding: const EdgeInsets.fromLTRB(9, 5, 9, 6),
            child: Material(
              color: Palette.secondary,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _open(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                  child: Row(
                    children: [
                      Icon(
                        Icons.queue_music_rounded,
                        color: Palette.primaryText.withOpacity(0.75),
                        size: 20,
                      ),
                      const SizedBox(width: 9),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'موسیقی گفتگو',
                              style: TextStyle(
                                color: Palette.primaryText,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'مشاهده صف آهنگ‌ها و پخش موسیقی',
                              style: TextStyle(
                                color: Palette.icons,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: Palette.primaryText.withOpacity(0.55),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }
        return StreamBuilder<PlayerState>(
          stream: service.playerStateStream,
          initialData: service.player.playerState,
          builder: (context, state) {
            final playing = state.data?.playing ?? service.isPlaying;
            return Material(
              color: Palette.secondary,
              child: InkWell(
                onTap: () => _open(context),
                child: Container(
                  margin: const EdgeInsets.fromLTRB(9, 5, 9, 6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: Palette.primaryText.withOpacity(0.055),
                    border: Border.all(
                      color: Palette.primaryText.withOpacity(0.08),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(7),
                            child: SizedBox(
                              width: 36,
                              height: 36,
                              child: track.artworkUrl.isNotEmpty
                                  ? Image.network(
                                      track.artworkUrl,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) =>
                                          _miniArtworkFallback(),
                                    )
                                  : _miniArtworkFallback(),
                            ),
                          ),
                          const SizedBox(width: 9),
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
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  track.artist.isEmpty
                                      ? track.fileName
                                      : track.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color:
                                        Palette.primaryText.withOpacity(0.65),
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: playing ? 'توقف' : 'ادامه پخش',
                            onPressed: service.togglePlayback,
                            icon: Icon(
                              playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: Palette.primaryText,
                              size: 24,
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'بستن پخش‌کننده',
                            onPressed: service.stopPlayback,
                            icon: Icon(
                              Icons.close_rounded,
                              color: Palette.primaryText.withOpacity(0.7),
                              size: 20,
                            ),
                          ),
                        ],
                      ),
                      StreamBuilder<Duration>(
                        stream: service.positionStream,
                        initialData: service.player.position,
                        builder: (context, positionSnapshot) {
                          final duration = service.player.duration ??
                              Duration(seconds: track.durationSeconds);
                          final durationMs = duration.inMilliseconds;
                          final positionMs =
                              positionSnapshot.data?.inMilliseconds ?? 0;
                          final progress = durationMs > 0
                              ? (positionMs / durationMs)
                                  .clamp(0.0, 1.0)
                                  .toDouble()
                              : 0.0;
                          return LinearProgressIndicator(
                            value: durationMs > 0 ? progress : null,
                            minHeight: 2,
                            backgroundColor:
                                Palette.primaryText.withOpacity(0.10),
                            valueColor: const AlwaysStoppedAnimation<Color>(
                                Palette.accent),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _miniArtworkFallback() => Container(
        color: Palette.primaryText.withOpacity(0.08),
        alignment: Alignment.center,
        child: Icon(
          Icons.music_note_rounded,
          color: Palette.primaryText.withOpacity(0.65),
          size: 20,
        ),
      );
}

/// Telegram-inspired expanded music player presented as a modal bottom sheet,
/// not as a new route or page.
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

  @override
  void initState() {
    super.initState();
    unawaited(_loadQueue());
  }

  Future<void> _loadQueue() async {
    try {
      // Refresh each time the panel is opened so newly sent music and
      // older back-catalog tracks appear without restarting the chat.
      await _service.loadRoomQueue(widget.roomId, force: true);
    } catch (error) {
      debugPrint('Zenora music queue fetch failed: $error');
    } finally {
      if (mounted) setState(() => _queueLoading = false);
    }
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
      debugPrint('Zenora music queue track failed: $error');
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
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.of(context).size.height;
    return Container(
      height: screenHeight * 0.92,
      margin: const EdgeInsets.only(top: 42),
      decoration: BoxDecoration(
        color: Palette.secondary,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(25)),
        border: Border.all(color: Palette.primaryText.withOpacity(0.12)),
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
                color: Palette.primaryText.withOpacity(0.35),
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
                          'در حال پخش و صف آهنگ‌ها',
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
                    icon: const Icon(Icons.keyboard_arrow_down_rounded,
                        color: Palette.primaryText, size: 28),
                  ),
                ],
              ),
            ),
            ValueListenableBuilder<ZenoraMusicTrack?>(
              valueListenable: _service.currentTrackNotifier,
              builder: (context, track, _) {
                if (track == null) {
                  return const Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('آهنگی در حال پخش نیست',
                        style: TextStyle(color: Palette.primaryText)),
                  );
                }
                return _buildNowPlaying(track);
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 5, 16, 7),
              child: Row(
                children: [
                  const Icon(Icons.queue_music_rounded,
                      color: Palette.primaryText, size: 19),
                  const SizedBox(width: 7),
                  const Expanded(
                    child: Text(
                      'صف پخش همین گفتگو',
                      style: TextStyle(
                          color: Palette.primaryText,
                          fontWeight: FontWeight.w700,
                          fontSize: 13),
                    ),
                  ),
                  if (_queueLoading)
                    const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  IconButton(
                    tooltip: 'بارگذاری دوباره صف',
                    visualDensity: VisualDensity.compact,
                    onPressed: _queueLoading
                        ? null
                        : () {
                            setState(() => _queueLoading = true);
                            unawaited(() async {
                              try {
                                await _service.loadRoomQueue(
                                  widget.roomId,
                                  force: true,
                                );
                              } finally {
                                if (mounted) {
                                  setState(() => _queueLoading = false);
                                }
                              }
                            }());
                          },
                    icon: const Icon(Icons.refresh_rounded,
                        color: Palette.accentText, size: 19),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ValueListenableBuilder<List<ZenoraMusicTrack>>(
                valueListenable: _service.queueNotifier,
                builder: (context, tracks, _) {
                  if (tracks.isEmpty) {
                    return Center(
                      child: Text(
                        _queueLoading
                            ? 'در حال دریافت فهرست موسیقی…'
                            : 'در این گفتگو آهنگی پیدا نشد',
                        style: TextStyle(
                            color: Palette.primaryText.withOpacity(0.65),
                            fontSize: 12),
                      ),
                    );
                  }
                  return ListView.builder(
                    itemCount: tracks.length,
                    itemBuilder: (context, index) {
                      final track = tracks[index];
                      final current =
                          _service.currentTrackNotifier.value?.cacheKey ==
                              track.cacheKey;
                      final isLoading = _loadingTrackId == track.id;
                      return ListTile(
                        dense: true,
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 16),
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(7),
                          child: SizedBox(
                            width: 38,
                            height: 38,
                            child: track.artworkUrl.isNotEmpty
                                ? Image.network(
                                    track.artworkUrl,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) =>
                                        _queueArtworkFallback(),
                                  )
                                : _queueArtworkFallback(),
                          ),
                        ),
                        title: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Palette.primaryText,
                            fontSize: 12,
                            fontWeight:
                                current ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                        subtitle: Text(
                          track.artist.isEmpty
                              ? track.fileName
                              : track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Palette.primaryText.withOpacity(0.62),
                            fontSize: 10,
                          ),
                        ),
                        trailing: isLoading
                            ? SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  value: _downloadProgress,
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                current
                                    ? Icons.equalizer_rounded
                                    : Icons.play_arrow_rounded,
                                color: current
                                    ? Palette.accent
                                    : Palette.primaryText.withOpacity(0.7),
                              ),
                        onTap: () => _playQueueTrack(track),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNowPlaying(ZenoraMusicTrack track) {
    final durationFallback = Duration(seconds: track.durationSeconds);
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 6, 22, 9),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: AspectRatio(
              aspectRatio: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 250, maxHeight: 250),
                child: track.artworkUrl.isNotEmpty
                    ? Image.network(
                        track.artworkUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _heroArtworkFallback(),
                      )
                    : _heroArtworkFallback(),
              ),
            ),
          ),
          const SizedBox(height: 13),
          Text(
            track.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Palette.primaryText,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            track.artist.isEmpty ? track.album : track.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Palette.primaryText.withOpacity(0.65),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
          StreamBuilder<Duration>(
            stream: _service.positionStream,
            initialData: _service.player.position,
            builder: (context, positionSnapshot) {
              return StreamBuilder<Duration?>(
                stream: _service.durationStream,
                initialData: _service.player.duration,
                builder: (context, durationSnapshot) {
                  final duration = durationSnapshot.data ?? durationFallback;
                  final position = positionSnapshot.data ?? Duration.zero;
                  final maximum = duration.inMilliseconds > 0
                      ? duration.inMilliseconds.toDouble()
                      : 1.0;
                  final value = position.inMilliseconds
                      .clamp(0, duration.inMilliseconds > 0
                          ? duration.inMilliseconds
                          : 0)
                      .toDouble();
                  return Column(
                    children: [
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          thumbShape:
                              const RoundSliderThumbShape(enabledThumbRadius: 6),
                          activeTrackColor: Palette.accent,
                          inactiveTrackColor:
                              Palette.primaryText.withOpacity(0.18),
                          thumbColor: Palette.accent,
                        ),
                        child: Slider(
                          min: 0,
                          max: maximum,
                          value: value.clamp(0.0, maximum).toDouble(),
                          onChanged: (next) => unawaited(
                            _service.seekTo(
                                Duration(milliseconds: next.round())),
                          ),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(_formatTime(position),
                              style: const TextStyle(
                                  color: Palette.accentText, fontSize: 10)),
                          Text(_formatTime(duration),
                              style: const TextStyle(
                                  color: Palette.accentText, fontSize: 10)),
                        ],
                      ),
                    ],
                  );
                },
              );
            },
          ),
          const SizedBox(height: 5),
          StreamBuilder<PlayerState>(
            stream: _service.playerStateStream,
            initialData: _service.player.playerState,
            builder: (context, snapshot) {
              final playing = snapshot.data?.playing ?? _service.isPlaying;
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    tooltip: 'پخش تصادفی',
                    onPressed: () => setState(() => _service.toggleShuffle()),
                    icon: Icon(
                      Icons.shuffle_rounded,
                      color: _service.shuffleEnabled
                          ? Palette.accent
                          : Palette.primaryText.withOpacity(0.65),
                    ),
                  ),
                  IconButton(
                    tooltip: 'آهنگ قبلی',
                    onPressed: _service.previousTrack,
                    icon: const Icon(Icons.skip_previous_rounded,
                        color: Palette.primaryText, size: 32),
                  ),
                  Container(
                    width: 58,
                    height: 58,
                    decoration: const BoxDecoration(
                      color: Palette.accent,
                      shape: BoxShape.circle,
                    ),
                    child: IconButton(
                      tooltip: playing ? 'توقف' : 'پخش',
                      onPressed: _service.togglePlayback,
                      icon: Icon(
                        playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 32,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'آهنگ بعدی',
                    onPressed: () => unawaited(_service.nextTrack()),
                    icon: const Icon(Icons.skip_next_rounded,
                        color: Palette.primaryText, size: 32),
                  ),
                  IconButton(
                    tooltip: 'تکرار',
                    onPressed: () => setState(() => _service.cycleRepeatMode()),
                    icon: Icon(
                      Icons.repeat_rounded,
                      color: _service.repeatMode == 'off'
                          ? Palette.primaryText.withOpacity(0.65)
                          : Palette.accent,
                    ),
                  ),
                ],
              );
            },
          ),
          if (_service.repeatMode == 'one')
            const Text('تکرار همین آهنگ',
                style: TextStyle(color: Palette.accentText, fontSize: 10))
          else if (_service.repeatMode == 'all')
            const Text('تکرار کل صف',
                style: TextStyle(color: Palette.accentText, fontSize: 10)),
        ],
      ),
    );
  }

  Widget _queueArtworkFallback() => Container(
        color: Palette.primaryText.withOpacity(0.07),
        alignment: Alignment.center,
        child: Icon(Icons.music_note_rounded,
            color: Palette.primaryText.withOpacity(0.65), size: 20),
      );

  Widget _heroArtworkFallback() => Container(
        color: Palette.primaryText.withOpacity(0.07),
        alignment: Alignment.center,
        child: Icon(Icons.album_rounded,
            color: Palette.primaryText.withOpacity(0.55), size: 86),
      );
}
