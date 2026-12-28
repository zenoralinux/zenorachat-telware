import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:video_player/video_player.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_telegram_media_action.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_cached_media_preview.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:telware_cross_platform/core/routes/zenora_route_observer.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_video_note_playback_service.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_voice_playback_service.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_playback_service.dart';
import 'package:telware_cross_platform/core/services/zenora_auto_download_coordinator.dart';

/// Native circular playback surface for Zenora Video Notes only.
/// Regular videos, GIFs and stickers deliberately keep their own widgets.
class VideoNotePlayerWidget extends StatefulWidget {
  final String? filePath;
  final String? fileName;
  final String? downloadUrl;
  final String? thumbnailUrl;
  final int? duration;
  final String? caption;
  final String messageKey;
  final String roomId;
  final String messageId;
  final int uploadId;
  final int sizeBytes;
  final bool autoDownloadEligible;
  final bool isUploading;
  final double uploadProgress;
  final bool uploadFailed;
  final String? uploadError;
  final double diameter;
  final bool expandWhilePlaying;
  final VoidCallback? onCancelUpload;
  final VoidCallback? onRetryUpload;
  final void Function(String?) onDownloadTap;

  const VideoNotePlayerWidget({
    super.key,
    this.filePath,
    this.fileName,
    this.downloadUrl,
    this.thumbnailUrl,
    this.duration,
    this.caption,
    this.messageKey = '',
    this.roomId = '',
    this.messageId = '',
    this.uploadId = 0,
    this.sizeBytes = 0,
    this.autoDownloadEligible = false,
    this.isUploading = false,
    this.uploadProgress = 0,
    this.uploadFailed = false,
    this.uploadError,
    this.diameter = 192,
    this.expandWhilePlaying = true,
    this.onCancelUpload,
    this.onRetryUpload,
    required this.onDownloadTap,
  });

  @override
  State<VideoNotePlayerWidget> createState() => _VideoNotePlayerWidgetState();
}

class _VideoNotePlayerWidgetState extends State<VideoNotePlayerWidget>
    with RouteAware {
  static const double _defaultDiameter = 192;
  double get _diameter => widget.diameter;
  static const Duration _seekStep = Duration(seconds: 5);

  VideoPlayerController? _controller;
  CancelToken? _downloadCancelToken;
  bool _isDownloading = false;
  bool _isInitializing = false;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _errorMessage;
  String? _loadedFilePath;
  int _initializationGeneration = 0;
  bool _handledEnd = false;
  Offset? _lastDoubleTapPosition;
  double _renderedDiameter = _defaultDiameter;
  bool _isBorrowedController = false;
  ModalRoute<dynamic>? _observedRoute;

  final ZenoraVideoNotePlaybackService _playback =
      ZenoraVideoNotePlaybackService.instance;
  final ZenoraVoicePlaybackService _voicePlayback =
      ZenoraVoicePlaybackService.instance;
  final ZenoraMusicPlaybackService _musicPlayback =
      ZenoraMusicPlaybackService.instance;

  bool get _hasDownloadedFile {
    final candidates = <String?>[widget.filePath, _loadedFilePath];
    for (final candidate in candidates) {
      final path = (candidate ?? '').trim();
      if (path.isEmpty) continue;
      try {
        final file = File(path);
        if (file.existsSync() && file.lengthSync() > 0) return true;
      } catch (_) {
        // A stale local path must not be treated as a completed download.
      }
    }
    return false;
  }

  String get _resolvedMessageKey {
    final supplied = widget.messageKey.trim();
    if (supplied.isNotEmpty) return supplied;
    final room = widget.roomId.trim();
    final message = widget.messageId.trim();
    if (room.isNotEmpty && message.isNotEmpty) return '$room:$message';
    final fallback = (widget.filePath ?? widget.fileName ?? 'pending').trim();
    return 'video-note:$fallback';
  }

  @override
  void initState() {
    super.initState();
    _playback.revisionNotifier.addListener(_handlePlayerChanged);
    final sharedController = _playback.controllerFor(_resolvedMessageKey);
    if (sharedController != null &&
        ((widget.filePath ?? '').trim().isEmpty ||
            _playback.activeFilePath == widget.filePath)) {
      _controller = sharedController;
      _loadedFilePath = _playback.activeFilePath;
      _isBorrowedController = true;
      _controller!.addListener(_handlePlayerChanged);
      _playback.attachOwner(_resolvedMessageKey);
    } else {
      unawaited(_restoreOrInitializeLocalVideoNote().then((_) => _scheduleAutoDownload()));
    }
  }

  void _scheduleAutoDownload() {
    if (!widget.autoDownloadEligible || widget.isUploading || widget.uploadFailed ||
        _hasDownloadedFile || (widget.downloadUrl ?? '').trim().isEmpty) return;
    var downloadStarted = false;
    unawaited(ZenoraAutoDownloadCoordinator.instance.schedule(
      cacheKey: 'video-note:' + _resolvedMessageKey,
      mediaType: 'videoNote',
      sizeBytes: widget.sizeBytes,
      isMounted: () => downloadStarted || (mounted && widget.autoDownloadEligible),
      // The central scanner and this bubble share one transfer key. Do not
      // attach a second downloader to the same in-flight queue item.
      attachToExisting: false,
      download: () async {
        downloadStarted = true;
        await _downloadAutomatically();
      },
      cancel: _cancelDownload,
    ));
  }

  Future<void> _downloadAutomatically() async {
    if (_hasDownloadedFile) return;
    await _downloadVideoNote(playAfterDownload: false);
    if (!_hasDownloadedFile) {
      throw StateError('Automatic video message download did not complete.');
    }
  }

  Future<void> _restoreOrInitializeLocalVideoNote() async {
    final suppliedPath = (widget.filePath ?? '').trim();
    if (suppliedPath.isNotEmpty && await File(suppliedPath).exists()) {
      if (await _initializeLocalFile(suppliedPath)) return;
    }
    final url = (widget.downloadUrl ?? '').trim();
    if (url.isEmpty) return;
    try {
      final cachedPath = await cachedVideoNotePath(
        url: url,
        originalFileName: widget.fileName,
      );
      if (!mounted || cachedPath == null) return;
      if (await _initializeLocalFile(cachedPath)) {
        widget.onDownloadTap(cachedPath);
      }
    } catch (error) {
      debugPrint('Video Note cache restore failed: $error');
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route == _observedRoute) return;
    if (_observedRoute != null) {
      zenoraRouteObserver.unsubscribe(this);
    }
    _observedRoute = route;
    if (route != null) {
      zenoraRouteObserver.subscribe(this, route);
    }
    if (route != null && !route.isCurrent) {
      _playback.setRouteCurrent(_resolvedMessageKey, false);
    } else {
      _playback.setRouteCurrent(_resolvedMessageKey, true);
    }
  }

  @override
  void didPushNext() {
    _playback.setRouteCurrent(_resolvedMessageKey, false);
  }

  @override
  void didPopNext() {
    _playback.setRouteCurrent(_resolvedMessageKey, true);
  }

  @override
  void didUpdateWidget(covariant VideoNotePlayerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath &&
        widget.filePath != _loadedFilePath) {
      unawaited(_initializeLocalFile(widget.filePath));
    }
    if (!oldWidget.autoDownloadEligible && widget.autoDownloadEligible) {
      _scheduleAutoDownload();
    }
  }

  Future<bool> _initializeLocalFile(
    String? filePath, {
    bool autoPlay = false,
  }) async {
    final generation = ++_initializationGeneration;
    final previous = _controller;
    _controller = null;
    _loadedFilePath = null;
    previous?.removeListener(_handlePlayerChanged);
    if (previous != null) {
      if (_playback.isActiveController(previous)) {
        await _playback.stop();
      } else {
        await previous.dispose();
      }
    }

    final normalizedPath = (filePath ?? '').trim();
    if (normalizedPath.isEmpty) {
      if (mounted && generation == _initializationGeneration) {
        setState(() {
          _isInitializing = false;
          _errorMessage = null;
        });
      }
      return false;
    }

    final file = File(normalizedPath);
    if (!await file.exists() || await file.length() <= 0) {
      if (mounted && generation == _initializationGeneration) {
        setState(() {
          _isInitializing = false;
          _errorMessage = null;
        });
      }
      return false;
    }

    if (mounted) {
      setState(() {
        _isInitializing = true;
        _errorMessage = null;
      });
    }

    final controller = VideoPlayerController.file(file);
    try {
      await controller.initialize();
      await controller.setLooping(false);
      await controller.setVolume(1);

      if (!mounted || generation != _initializationGeneration) {
        await controller.dispose();
        return false;
      }

      _controller = controller;
      _loadedFilePath = file.path;
      controller.addListener(_handlePlayerChanged);
      setState(() {
        _isInitializing = false;
        _errorMessage = null;
        _handledEnd = false;
      });

      if (autoPlay) {
        await _activateForPlayback(controller);
        await controller.play();
      }
      return true;
    } catch (error) {
      await controller.dispose();
      if (!mounted || generation != _initializationGeneration) return false;
      setState(() {
        _isInitializing = false;
        _errorMessage = 'Video cannot be played';
      });
      return false;
    }
  }

  Future<void> _activateForPlayback(VideoPlayerController controller) async {
    await _voicePlayback.pauseForVideoNote();
    await _musicPlayback.pauseForVideoNote();
    _isBorrowedController = true;
    await _playback.activate(
      controller: controller,
      messageKey: _resolvedMessageKey,
      roomId: widget.roomId,
      messageId: widget.messageId,
      filePath: _loadedFilePath ?? widget.filePath ?? '',
      thumbnailUrl: widget.thumbnailUrl,
      caption: widget.caption,
      durationSeconds: widget.duration,
    );
  }

  void _handlePlayerChanged() {
    if (!mounted) return;

    final activeSession = _playback.sessionNotifier.value;
    if (activeSession?.messageKey == _resolvedMessageKey) {
      final shared = _playback.controllerFor(_resolvedMessageKey);
      if (shared != null && !identical(shared, _controller)) {
        final previous = _controller;
        previous?.removeListener(_handlePlayerChanged);
        _controller = shared;
        _loadedFilePath = _playback.activeFilePath;
        _isBorrowedController = true;
        shared.addListener(_handlePlayerChanged);
        if (previous != null) unawaited(previous.dispose());
      }
    } else if (_isBorrowedController) {
      final previous = _controller;
      final serviceAlreadyDisposed = activeSession == null;
      _controller = null;
      _loadedFilePath = null;
      _isBorrowedController = false;
      previous?.removeListener(_handlePlayerChanged);
      // stop() owns disposal when the shared session is cleared. When another
      // Video Note replaces this one, the old message bubble releases its
      // borrowed controller because the service has transferred ownership.
      if (previous != null && !serviceAlreadyDisposed) {
        unawaited(previous.dispose());
      }
      setState(() {});
      return;
    }

    final controller = _controller;
    if (controller == null) {
      setState(() {});
      return;
    }

    final value = controller.value;
    if (value.hasError) {
      setState(() => _errorMessage = 'Video playback failed');
      return;
    }

    // Completion/auto-next is owned by ZenoraVideoNotePlaybackService so it
    // also works when the active message row is no longer mounted.
    _handledEnd = value.isCompleted;
    setState(() {});
  }

  Future<void> _downloadVideoNote({bool playAfterDownload = true}) async {
    final url = (widget.downloadUrl ?? '').trim();
    if (url.isEmpty) {
      if (mounted) {
        setState(() => _errorMessage = 'Video download link is unavailable');
      }
      return;
    }
    if (_isDownloading || _isInitializing) return;

    final token = CancelToken();
    _downloadCancelToken = token;
    setState(() {
      _isDownloading = true;
      _receivedBytes = 0;
      _totalBytes = 0;
      _errorMessage = null;
    });

    try {
      final savedPath = await downloadAndCacheVideoNote(
        url: url,
        originalFileName: widget.fileName,
        cancelToken: token,
        onReceiveProgress: (received, total) {
          if (!mounted || token.isCancelled) return;
          setState(() {
            _receivedBytes = received;
            _totalBytes = total;
          });
        },
      );

      if (!mounted || token.isCancelled) return;
      if (savedPath == null || savedPath.isEmpty) {
        throw StateError('The video message was not saved.');
      }

      // Download and playback are one user action: start playback as soon as
      // the verified file has been initialized, without requiring a second tap.
      final initialized = await _initializeLocalFile(
        savedPath,
        autoPlay: playAfterDownload,
      );
      if (!initialized) {
        throw StateError('The downloaded video could not be initialized.');
      }
      widget.onDownloadTap(savedPath);
    } on DioException catch (error) {
      if (!token.isCancelled && mounted) {
        setState(() {
          _errorMessage = error.response?.statusCode == 404
              ? 'Video file not found'
              : 'Download failed. Tap to retry.';
        });
      }
    } catch (_) {
      if (!token.isCancelled && mounted) {
        setState(() => _errorMessage = 'Download failed. Tap to retry.');
      }
    } finally {
      if (mounted && identical(_downloadCancelToken, token)) {
        setState(() {
          _isDownloading = false;
          _downloadCancelToken = null;
          _receivedBytes = 0;
          _totalBytes = 0;
        });
      }
    }
  }

  void _cancelDownload() {
    _downloadCancelToken?.cancel('Video Note download cancelled by user.');
  }

  Future<void> _handleSurfaceTap() async {
    if (widget.isUploading) {
      widget.onCancelUpload?.call();
      return;
    }
    if (widget.uploadFailed) {
      widget.onRetryUpload?.call();
      return;
    }
    if (_isDownloading) {
      _cancelDownload();
      return;
    }
    if (_isInitializing) return;

    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      final localPath = (widget.filePath ?? _loadedFilePath ?? '').trim();
      if (localPath.isNotEmpty) {
        final initialized = await _initializeLocalFile(
          localPath,
          autoPlay: true,
        );
        if (!initialized && mounted) {
          await _downloadVideoNote();
        }
      } else {
        await _downloadVideoNote();
      }
      return;
    }

    if (controller.value.isPlaying) {
      await controller.pause();
    } else {
      if (controller.value.isCompleted) {
        await controller.seekTo(Duration.zero);
      }
      _handledEnd = false;
      await _activateForPlayback(controller);
      await controller.play();
    }
  }

  void _handleDoubleTapDown(TapDownDetails details) {
    _lastDoubleTapPosition = details.localPosition;
  }

  Future<void> _handleDoubleTap() async {
    final controller = _controller;
    final position = _lastDoubleTapPosition;
    if (controller == null ||
        !controller.value.isInitialized ||
        position == null ||
        _isDownloading) {
      return;
    }

    final direction = position.dx < _renderedDiameter / 2 ? -1 : 1;
    final target = controller.value.position + _seekStep * direction;
    final duration = controller.value.duration;
    final clamped = target < Duration.zero
        ? Duration.zero
        : target > duration
            ? duration
            : target;
    await controller.seekTo(clamped);
  }


  Future<void> _handleScrubUpdate(DragUpdateDetails details) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized ||
        _isDownloading || widget.isUploading || widget.uploadFailed) return;
    final center = Offset(_renderedDiameter / 2, _renderedDiameter / 2);
    final vector = details.localPosition - center;
    var angle = math.atan2(vector.dy, vector.dx) + math.pi / 2;
    if (angle < 0) angle += math.pi * 2;
    final fraction = (angle / (math.pi * 2)).clamp(0.0, 1.0).toDouble();
    final targetMs = (controller.value.duration.inMilliseconds * fraction).round();
    await controller.seekTo(Duration(milliseconds: targetMs));
  }

  String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds =
        duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) {
      return hours.toString().padLeft(2, '0') + ':' + minutes + ':' + seconds;
    }
    return minutes + ':' + seconds;
  }

  double get _downloadProgress {
    if (_totalBytes <= 0) return 0;
    return (_receivedBytes / _totalBytes).clamp(0.0, 1.0).toDouble();
  }

  double get _playbackProgress {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return 0;
    final total = controller.value.duration.inMilliseconds;
    if (total <= 0) return 0;
    return (controller.value.position.inMilliseconds / total)
        .clamp(0.0, 1.0)
        .toDouble();
  }

  Duration get _visibleDuration {
    final controller = _controller;
    if (controller != null && controller.value.isInitialized) {
      final position = controller.value.position;
      return position > Duration.zero ? position : controller.value.duration;
    }
    return Duration(seconds: widget.duration ?? 0);
  }

  @override
  void dispose() {
    _initializationGeneration++;
    zenoraRouteObserver.unsubscribe(this);
    _observedRoute = null;
    _downloadCancelToken?.cancel('Video Note widget disposed.');
    _playback.revisionNotifier.removeListener(_handlePlayerChanged);
    _controller?.removeListener(_handlePlayerChanged);
    _playback.release(_controller, _resolvedMessageKey);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final isReady = controller != null && controller.value.isInitialized;
    final hasDownloadedFile = _hasDownloadedFile;
    final isPlaying = isReady && controller.value.isPlaying;
    final isBuffering = isReady && controller.value.isBuffering;
    final activeSession = _playback.sessionNotifier.value;
    final isDetachedToPip = activeSession?.messageKey == _resolvedMessageKey &&
        (!activeSession!.inlineVisible || !activeSession.routeCurrent);
    final durationText = _formatDuration(_visibleDuration);
    final diameter = isPlaying && widget.expandWhilePlaying
        ? (MediaQuery.sizeOf(context).width * .72).clamp(240.0, 320.0).toDouble()
        : widget.diameter;
    final centerActionSize = diameter >= 88
        ? 56.0
        : (diameter * .58).clamp(22.0, 56.0).toDouble();
    _renderedDiameter = diameter;

    final IconData centerIcon = _errorMessage != null
        ? Icons.refresh_rounded
        : isReady
            ? Icons.play_arrow_rounded
            : Icons.download_rounded;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        VisibilityDetector(
          key: Key('video-note-visibility-$_resolvedMessageKey'),
          onVisibilityChanged: (info) => _playback.setInlineVisible(
            _resolvedMessageKey,
            info.visibleFraction >= 0.60,
          ),
          child: GestureDetector(
          key: const ValueKey<String>('video-note-surface'),
          behavior: HitTestBehavior.opaque,
          // Upload and failed states are controlled exclusively by the centre
          // action. Disable parent playback/seek recognizers so they cannot
          // compete with the cancel/retry button in the gesture arena.
          onTap: widget.isUploading || widget.uploadFailed ? null : _handleSurfaceTap,
          onPanUpdate: widget.isUploading || widget.uploadFailed ? null : _handleScrubUpdate,
          onDoubleTapDown: widget.isUploading || widget.uploadFailed ? null : _handleDoubleTapDown,
          onDoubleTap: widget.isUploading || widget.uploadFailed ? null : _handleDoubleTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            width: diameter,
            height: diameter,
            child: ClipOval(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (isReady && !isDetachedToPip)
                    FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(
                        width: controller.value.size.width,
                        height: controller.value.size.height,
                        child: VideoPlayer(controller),
                      ),
                    )
                  else if ((widget.thumbnailUrl ?? '').isNotEmpty)
                    ZenoraCachedMediaPreview(
                      url: widget.thumbnailUrl!,
                      cacheKey:
                          'video_${widget.messageId}_${widget.uploadId}-viewer-poster',
                      fit: BoxFit.cover,
                      errorPlaceholder: const _VideoNoteBackdrop(),
                    )
                  else
                    const _VideoNoteBackdrop(),
                  if (_isDownloading || _isInitializing || isBuffering || widget.isUploading)
                    Container(color: Colors.black.withOpacity(0.24)),
                  if (widget.isUploading)
                    _CenterActionIcon(
                      icon: Icons.close_rounded,
                      showDownloadProgress: true,
                      progress: widget.uploadProgress,
                      controlSize: centerActionSize,
                      onTap: widget.onCancelUpload,
                    )
                  else if (widget.uploadFailed)
                    _CenterActionIcon(
                      icon: Icons.refresh_rounded,
                      controlSize: centerActionSize,
                      onTap: widget.onRetryUpload,
                    )
                  else if (_isDownloading)
                    _CenterActionIcon(
                      icon: Icons.close_rounded,
                      showDownloadProgress: true,
                      progress: _downloadProgress,
                      indeterminate: _totalBytes <= 0,
                      controlSize: centerActionSize,
                      onTap: _cancelDownload,
                    )
                  else if (_isInitializing || isBuffering)
                    _CenterActionIcon(
                      icon: Icons.play_arrow_rounded,
                      showBusyIndicator: true,
                      controlSize: centerActionSize,
                    )
                  else if (!isReady && !hasDownloadedFile)
                    _CenterActionIcon(icon: centerIcon, controlSize: centerActionSize),
                  if (diameter >= 88 &&
                      ((widget.uploadFailed && !widget.isUploading) ||
                          (_errorMessage != null && !_isDownloading)))
                    Positioned(
                      top: 0,
                      left: 12,
                      right: 12,
                      child: Text(
                        widget.uploadFailed ? (widget.uploadError ?? 'Upload failed. Tap to retry.') : _errorMessage!,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          shadows: [Shadow(blurRadius: 5, color: Colors.black)],
                        ),
                      ),
                    ),
                  if (isReady && !_isDownloading && !widget.isUploading)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: _VideoNoteRingPainter(
                            progress: _playbackProgress,
                          ),
                        ),
                      ),
                    ),
                  if (diameter >= 80)
                    Positioned(
                    left: 12,
                    right: 12,
                    bottom: 11,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.58),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          child: Text(
                            durationText,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          ),
        ),
        if (diameter >= 80 && (widget.caption ?? '').trim().isNotEmpty) ...[
          const SizedBox(height: 7),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: diameter),
            child: Text(
              widget.caption!,
              style: const TextStyle(fontSize: 13, color: Colors.white),
            ),
          ),
        ],
      ],
    );
  }
}


/// Compatibility facade retained for the existing Video Note release checks.
/// The actual controller ownership now lives in the app-wide playback service.
class VideoNotePlaybackCoordinator {
  static VideoPlayerController? get activeController =>
      ZenoraVideoNotePlaybackService.instance.controller;

  static void play(VideoPlayerController controller) {
    unawaited(
      ZenoraVideoNotePlaybackService.instance.activate(
        controller: controller,
        messageKey: 'legacy-video-note',
        roomId: '',
        messageId: '',
        filePath: '',
      ),
    );
  }

  static void release(VideoPlayerController? controller) {
    ZenoraVideoNotePlaybackService.instance.release(
      controller,
      'legacy-video-note',
    );
  }
}

class _CenterActionIcon extends StatelessWidget {
  const _CenterActionIcon({
    required this.icon,
    this.showDownloadProgress = false,
    this.progress = 0,
    this.indeterminate = false,
    this.showBusyIndicator = false,
    this.controlSize,
    this.onTap,
  });

  final IconData icon;
  final double? controlSize;
  final bool showDownloadProgress;
  final double progress;
  final bool indeterminate;
  final bool showBusyIndicator;
  final VoidCallback? onTap;

  ZenoraTelegramMediaActionType get _actionType {
    if (icon == Icons.close_rounded) return ZenoraTelegramMediaActionType.cancel;
    if (icon == Icons.refresh_rounded) return ZenoraTelegramMediaActionType.retry;
    if (icon == Icons.pause_rounded) return ZenoraTelegramMediaActionType.pause;
    if (icon == Icons.play_arrow_rounded) return ZenoraTelegramMediaActionType.play;
    if (icon == Icons.download_rounded || icon == Icons.arrow_downward_rounded) {
      return ZenoraTelegramMediaActionType.download;
    }
    return ZenoraTelegramMediaActionType.play;
  }

  @override
  Widget build(BuildContext context) {
    final resolvedControlSize =
        this.controlSize ?? (showDownloadProgress ? 64.0 : 56.0);
    return Center(
      child: SizedBox(
        width: resolvedControlSize,
        height: resolvedControlSize,
        child: Material(
          color: Colors.black.withOpacity(0.48),
          shape: const CircleBorder(
            side: BorderSide(color: Colors.white54, width: 1),
          ),
          child: IconButton(
            key: const ValueKey<String>('video-note-center-action'),
            onPressed: onTap,
            padding: EdgeInsets.zero,
            constraints: BoxConstraints.tightFor(
              width: resolvedControlSize,
              height: resolvedControlSize,
            ),
            splashRadius: resolvedControlSize / 2,
            icon: showBusyIndicator
                ? SizedBox(
                    width: resolvedControlSize * .44,
                    height: resolvedControlSize * .44,
                    child: CircularProgressIndicator(
                      strokeWidth: resolvedControlSize * .045,
                      color: Colors.white,
                    ),
                  )
                : ZenoraTelegramMediaActionIcon(
                    icon: _actionType,
                    size: resolvedControlSize,
                    glyphSize: resolvedControlSize * .55,
                    showProgress: showDownloadProgress,
                    progress: indeterminate ? null : progress,
                    strokeWidth: resolvedControlSize * .05,
                    trackColor: Colors.white24,
                  ),
          ),
        ),
      ),
    );
  }
}

class _VideoNoteBackdrop extends StatelessWidget {
  const _VideoNoteBackdrop();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          colors: [Color(0xFF465365), Color(0xFF171B22)],
          radius: 1.1,
        ),
      ),
    );
  }
}

class _VideoNoteRingPainter extends CustomPainter {
  const _VideoNoteRingPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2 - 3;
    final bounds = Rect.fromCircle(center: center, radius: radius);
    final track = Paint()
      ..color = Colors.white.withOpacity(0.32)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8;
    final foreground = Paint()
      ..color = const Color(0xFF9BE2FF)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.2;


    canvas.drawCircle(center, radius, track);
    final normalized = progress.clamp(0.0, 1.0).toDouble();
    final sweep = 6.28318530718 * normalized;
    canvas.drawArc(bounds, -1.57079632679, sweep, false, foreground);
    final angle = -math.pi / 2 + sweep;
    final knob = Offset(
      center.dx + math.cos(angle) * radius,
      center.dy + math.sin(angle) * radius,
    );
    canvas.drawCircle(knob, 4.2, Paint()..color = const Color(0xFF9BE2FF));
    canvas.drawCircle(knob, 2.0, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _VideoNoteRingPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
