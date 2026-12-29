import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_auto_download_coordinator.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_telegram_media_action.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_voice_playback_service.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_voice_waveform_service.dart';

/// Telegram-like voice bubble backed only by ZenoraChat's authenticated media API.
class ZenoraVoiceMessageWidget extends StatefulWidget {
  final String roomId;
  final String messageId;
  final String? messageTimestamp;
  final bool isPinned;
  final bool isSentByMe;
  final bool autoDownloadEligible;
  final IconData? messageState;
  final bool hasReadReceipt;
  final bool showMessageStatus;
  final String? filePath;
  final String? fileName;
  final String? url;
  final int? duration;
  final int sizeBytes;
  final bool isUploading;
  final double uploadProgress;
  final bool uploadFailed;
  final String? uploadError;
  final VoidCallback? onCancelUpload;
  final VoidCallback? onRetryUpload;
  final void Function(String?) onDownloadTap;

  const ZenoraVoiceMessageWidget({
    super.key,
    required this.roomId,
    required this.messageId,
    required this.onDownloadTap,
    this.messageTimestamp,
    this.isPinned = false,
    this.isSentByMe = false,
    this.autoDownloadEligible = false,
    this.messageState,
    this.hasReadReceipt = false,
    this.showMessageStatus = false,
    this.filePath,
    this.fileName,
    this.url,
    this.duration,
    this.sizeBytes = 0,
    this.isUploading = false,
    this.uploadProgress = 0,
    this.uploadFailed = false,
    this.uploadError,
    this.onCancelUpload,
    this.onRetryUpload,
  });

  @override
  State<ZenoraVoiceMessageWidget> createState() =>
      _ZenoraVoiceMessageWidgetState();
}

class _ZenoraVoiceMessageWidgetState extends State<ZenoraVoiceMessageWidget> {
  final ZenoraVoicePlaybackService _playback =
      ZenoraVoicePlaybackService.instance;
  // Empty until the local PCM decoder produces real samples. Never render a
  // fabricated pattern as if it represented the voice recording.
  List<double> _waveform = <double>[];
  List<double> _placeholderWaveform = <double>[];
  int _waveformGeneration = 0;

  void _refreshPlaceholderWaveform() {
    _placeholderWaveform = ZenoraVoiceWaveformService.placeholder(
      seed: '${widget.roomId}:${widget.messageId}:${widget.duration ?? 0}',
      sampleCount: 52,
    );
  }

  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<Duration?>? _durationSubscription;
  StreamSubscription<PlayerState>? _playerStateSubscription;
  String? _localFilePath;
  bool _localFileReady = false;
  bool _isDownloading = false;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _errorMessage;
  double? _seekPreview;
  int _restoreGeneration = 0;

  String get _messageKey => widget.roomId + ':' + widget.messageId;
  String get _cacheKey => 'voice-' + widget.roomId + '-' + widget.messageId;
  bool get _isActive => _playback.isActive(_messageKey);
  bool get _isPlaying => _isActive && _playback.player.playing;

  Duration get _duration {
    if (_isActive) {
      final playerDuration = _playback.player.duration;
      if (playerDuration != null && playerDuration > Duration.zero) {
        return playerDuration;
      }
    }
    final seconds = widget.duration ?? 0;
    return Duration(seconds: seconds > 0 ? seconds : 0);
  }

  Duration get _position {
    if (!_isActive) return Duration.zero;
    if (_playback.player.processingState == ProcessingState.completed) {
      return Duration.zero;
    }
    return _playback.player.position;
  }

  double get _playbackProgress {
    final totalMs = _duration.inMilliseconds;
    if (totalMs <= 0) return 0;
    final value = _seekPreview ??
        (_position.inMilliseconds / totalMs).clamp(0.0, 1.0).toDouble();
    return value.clamp(0.0, 1.0).toDouble();
  }

  double get _downloadProgress {
    if (_totalBytes <= 0) return 0;
    return (_receivedBytes / _totalBytes).clamp(0.0, 1.0).toDouble();
  }

  @override
  void initState() {
    super.initState();
    _refreshPlaceholderWaveform();
    _localFilePath = widget.filePath;
    _playback.activeMessageKey.addListener(_handlePlaybackChanged);
    _positionSubscription = _playback.positionStream.listen((_) {
      if (mounted && _isActive) setState(() {});
    });
    _durationSubscription = _playback.durationStream.listen((_) {
      if (mounted && _isActive) setState(() {});
    });
    _playerStateSubscription = _playback.playerStateStream.listen((_) {
      if (mounted && _isActive) setState(() {});
    });
    unawaited(_restoreCachedFile().then((_) => _scheduleAutoDownload()));
  }

  void _scheduleAutoDownload() {
    if (!widget.autoDownloadEligible || widget.isUploading || widget.uploadFailed ||
        _localFileReady || (widget.url ?? '').trim().isEmpty) return;
    var downloadStarted = false;
    unawaited(ZenoraAutoDownloadCoordinator.instance.schedule(
      cacheKey: _cacheKey,
      mediaType: 'voice',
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
    if (_localFileReady && existing.isNotEmpty && await File(existing).exists()) {
      return;
    }
    await _downloadVoice();
    final path = (_localFilePath ?? '').trim();
    if (!_localFileReady || path.isEmpty || !await File(path).exists()) {
      throw StateError('Automatic voice download did not complete.');
    }
  }

  @override
  void didUpdateWidget(covariant ZenoraVoiceMessageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.roomId != widget.roomId ||
        oldWidget.messageId != widget.messageId ||
        oldWidget.duration != widget.duration) {
      _refreshPlaceholderWaveform();
    }
    if (oldWidget.roomId != widget.roomId ||
        oldWidget.messageId != widget.messageId ||
        oldWidget.filePath != widget.filePath) {
      _localFilePath = widget.filePath;
      _localFileReady = false;
      _waveformGeneration++;
      _waveform = <double>[];
      _errorMessage = null;
      unawaited(_restoreCachedFile().then((_) => _scheduleAutoDownload()));
    }
    if (!oldWidget.autoDownloadEligible && widget.autoDownloadEligible) {
      _scheduleAutoDownload();
    }
  }

  Future<void> _restoreCachedFile() async {
    final generation = ++_restoreGeneration;
    _waveformGeneration++;
    _waveform = <double>[];
    final suppliedPath = (widget.filePath ?? '').trim();
    if (suppliedPath.isNotEmpty) {
      final suppliedFile = File(suppliedPath);
      if (await suppliedFile.exists() && await suppliedFile.length() > 0) {
        if (!mounted || generation != _restoreGeneration) return;
        setState(() {
          _localFilePath = suppliedPath;
          _localFileReady = true;
        });
        unawaited(_extractVoiceWaveform(suppliedPath));
        return;
      }
    }

    if (mounted && generation == _restoreGeneration) {
      setState(() {
        _localFilePath = null;
        _localFileReady = false;
      });
    }
    final url = (widget.url ?? '').trim();
    if (url.isEmpty) return;
    try {
      final cachedPath =
          await ZenoraApiClient.instance.cachedProtectedMediaPath(
        url: url,
        cacheKey: _cacheKey,
        fileName: widget.fileName,
      );
      if (!mounted || generation != _restoreGeneration || cachedPath == null) {
        return;
      }
      setState(() {
        _localFilePath = cachedPath;
        _localFileReady = true;
        _errorMessage = null;
      });
      // Persist cache recovery through the existing chat message update callback.
      widget.onDownloadTap(cachedPath);
      unawaited(_extractVoiceWaveform(cachedPath));
    } catch (error) {
      debugPrint('Zenora voice cache restore failed: ' + error.toString());
    }
  }

  Future<void> _extractVoiceWaveform(String path) async {
    final normalizedPath = path.trim();
    if (normalizedPath.isEmpty) return;
    final generation = ++_waveformGeneration;
    try {
      final values = await ZenoraVoiceWaveformService.extract(
        filePath: normalizedPath,
        sampleCount: 52,
      );
      if (!mounted ||
          generation != _waveformGeneration ||
          _localFilePath != normalizedPath) {
        return;
      }
      setState(() => _waveform = values);
    } catch (error) {
      if (mounted &&
          generation == _waveformGeneration &&
          _localFilePath == normalizedPath) {
        // Leave the waveform empty on decode failure instead of displaying
        // a flat or fabricated line.
        setState(() => _waveform = <double>[]);
      }
      debugPrint('Zenora local voice waveform extraction failed: $error');
    }
  }

  Future<void> _handleAction() async {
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
          if (mounted && !_localFileReady) {
            setState(() => _localFileReady = true);
          }
          await _playback.togglePlay(messageKey: _messageKey, filePath: path);
          if (mounted) setState(() => _errorMessage = null);
          return;
        } catch (error) {
          debugPrint('Zenora voice could not start: ' + error.toString());
          if (mounted) {
            setState(() => _errorMessage = 'Voice playback failed. Tap to retry.');
          }
          return;
        }
      }
      if (mounted) {
        setState(() {
          _localFilePath = null;
          _localFileReady = false;
        });
      }
    }

    await _downloadVoice();
  }

  Future<void> _downloadVoice() async {
    final url = (widget.url ?? '').trim();
    if (url.isEmpty) {
      setState(() => _errorMessage = 'The voice download URL is unavailable.');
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
      // Manual taps and centrally queued auto-downloads share one transfer.
      // The manager attaches this widget's progress callback to an existing
      // request instead of issuing a second network download.
      final savedPath = await ZenoraMediaTransferManager.instance.download(
        url: url,
        fileName: widget.fileName ?? 'voice.m4a',
        cacheKey: _cacheKey,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _receivedBytes = received;
            _totalBytes = total;
          });
        },
      );

      final savedFile = File(savedPath);
      if (!await savedFile.exists() || await savedFile.length() <= 0) {
        throw StateError('The downloaded voice file is missing or empty.');
      }

      if (!mounted) return;
      setState(() {
        _localFilePath = savedPath;
        _localFileReady = true;
        _errorMessage = null;
      });
      widget.onDownloadTap(savedPath);
      unawaited(_extractVoiceWaveform(savedPath));
    } on DioException catch (error) {
      final cancelled = error.type == DioExceptionType.cancel;
      if (!cancelled && mounted) {
        setState(() {
          _errorMessage = error.response?.statusCode == 404
              ? 'Voice file not found on the server.'
              : 'Download failed. Tap to retry.';
        });
      }
    } catch (error) {
      if (mounted) {
        debugPrint('Zenora voice download failed: ' + error.toString());
        setState(() => _errorMessage = 'Download failed. Tap to retry.');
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

  double _progressFromX(double dx, double width) {
    if (width <= 0) return 0;
    return (dx / width).clamp(0.0, 1.0).toDouble();
  }

  Future<void> _seekTo(double progress) async {
    final path = (_localFilePath ?? '').trim();
    if (path.isEmpty || !await File(path).exists()) return;
    final durationMs = _duration.inMilliseconds;
    if (durationMs <= 0) return;
    final targetMs = (durationMs * progress).round().clamp(0, durationMs).toInt();
    try {
      await _playback.seekTo(
        messageKey: _messageKey,
        filePath: path,
        position: Duration(milliseconds: targetMs),
      );
    } catch (error) {
      debugPrint('Zenora voice seek failed: ' + error.toString());
    }
  }

  String _formatTime(Duration duration) {
    final totalSeconds = duration.inSeconds > 0 ? duration.inSeconds : 0;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds ~/ 60) % 60;
    final seconds = totalSeconds % 60;
    if (hours > 0) {
      return hours.toString().padLeft(2, '0') + ':' +
          minutes.toString().padLeft(2, '0') + ':' +
          seconds.toString().padLeft(2, '0');
    }
    return (totalSeconds ~/ 60).toString().padLeft(2, '0') + ':' +
        seconds.toString().padLeft(2, '0');
  }

  @override
  void dispose() {
    _restoreGeneration++;
    // Downloads continue into the stable cache if a message row is recycled.
    _playback.activeMessageKey.removeListener(_handlePlaybackChanged);
    _positionSubscription?.cancel();
    _durationSubscription?.cancel();
    _playerStateSubscription?.cancel();
    // Keep the singleton player alive when a message row is recycled.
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
    final waveformColor = widget.isSentByMe
        ? themeColors.outgoingWaveform
        : themeColors.incomingWaveform;
    final hasLocalFile =
        _localFileReady && (_localFilePath ?? '').trim().isNotEmpty;
    final hasRealWaveform = _waveform.isNotEmpty;
    final isBuffering = _isActive &&
        (_playback.player.processingState == ProcessingState.loading ||
            _playback.player.processingState == ProcessingState.buffering);
    final progress = _playbackProgress;
    final totalDuration = _duration;
    final currentDuration = _isActive ? _position : Duration.zero;
    final isTransferring = _isDownloading || widget.isUploading;
    final transferProgress = widget.isUploading
        ? widget.uploadProgress.clamp(0.0, 1.0).toDouble()
        : _downloadProgress;
    final remainingMilliseconds =
        (totalDuration.inMilliseconds - currentDuration.inMilliseconds)
            .clamp(0, totalDuration.inMilliseconds);
    final displayDuration = progress > 0
        ? Duration(milliseconds: remainingMilliseconds)
        : totalDuration;

    final ZenoraTelegramMediaActionType actionIcon =
        widget.isUploading || _isDownloading
            ? ZenoraTelegramMediaActionType.cancel
            : widget.uploadFailed || (_errorMessage != null && !hasLocalFile)
                ? ZenoraTelegramMediaActionType.retry
                : _isPlaying
                    ? ZenoraTelegramMediaActionType.pause
                    : hasLocalFile
                        ? ZenoraTelegramMediaActionType.play
                        : ZenoraTelegramMediaActionType.download;

    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 210, maxWidth: 286),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
          Material(
            color: Colors.transparent,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _handleAction,
              child: SizedBox(
                width: 56,
                height: 56,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      width: 51,
                      height: 51,
                      decoration: BoxDecoration(
                        color: widget.isSentByMe
                            ? themeColors.outgoingMediaButtonSurface
                            : themeColors.incomingMediaButtonSurface,
                        shape: BoxShape.circle,
                      ),
                    ),
                    if (isBuffering)
                      SizedBox(
                        width: 19,
                        height: 19,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            widget.isSentByMe
                                ? themeColors.outgoingMediaButtonIcon
                                : themeColors.incomingMediaButtonIcon,
                          ),
                        ),
                      )
                    else
                      ZenoraTelegramMediaActionIcon(
                        icon: actionIcon,
                        size: 56,
                        glyphSize: isTransferring ? 22 : 27,
                        showProgress: isTransferring,
                        progress: widget.isUploading
                            ? (transferProgress > 0 ? transferProgress : null)
                            : (_totalBytes > 0 ? transferProgress : null),
                        strokeWidth: 2.2,
                        iconColor: widget.isSentByMe
                            ? themeColors.outgoingMediaButtonIcon
                            : themeColors.incomingMediaButtonIcon,
                        ringColor: widget.isSentByMe
                            ? themeColors.outgoingMediaButtonSurface
                            : themeColors.incomingMediaButtonSurface,
                        trackColor: widget.isSentByMe
                            ? themeColors.outgoingMetadata.withOpacity(.28)
                            : themeColors.mediaProgressTrack,
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 9),
                  child: SizedBox(
                    height: 29,
                    width: double.infinity,
                    child: LayoutBuilder(
                    builder: (context, constraints) {
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (details) {
                          if (!hasLocalFile || isTransferring) return;
                          final next = _progressFromX(
                            details.localPosition.dx,
                            constraints.maxWidth,
                          );
                          unawaited(_seekTo(next));
                        },
                        onHorizontalDragStart: (details) {
                          if (!hasLocalFile || isTransferring) return;
                          setState(() {
                            _seekPreview = _progressFromX(
                              details.localPosition.dx,
                              constraints.maxWidth,
                            );
                          });
                        },
                        onHorizontalDragUpdate: (details) {
                          if (!hasLocalFile || isTransferring) return;
                          setState(() {
                            _seekPreview = _progressFromX(
                              details.localPosition.dx,
                              constraints.maxWidth,
                            );
                          });
                        },
                        onHorizontalDragEnd: (_) {
                          final next = _seekPreview;
                          setState(() => _seekPreview = null);
                          if (next != null) unawaited(_seekTo(next));
                        },
                        onHorizontalDragCancel: () {
                          if (mounted) setState(() => _seekPreview = null);
                        },
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          child: CustomPaint(
                            key: ValueKey<bool>(hasRealWaveform),
                            size: Size(constraints.maxWidth, 29),
                            painter: _ZenoraVoiceWavePainter(
                              amplitudes: hasRealWaveform
                                  ? _waveform
                                  : _placeholderWaveform,
                              progress: hasRealWaveform ? progress : 0,
                              baseColor: waveformColor.withOpacity(
                                hasRealWaveform ? .38 : .22,
                              ),
                              playedColor: waveformColor.withOpacity(
                                hasRealWaveform ? .96 : .22,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                    ),
                  ),
                ),
                const SizedBox(height: 1),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _formatTime(displayDuration),
                      style: TextStyle(
                        color: foregroundColor,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (widget.showMessageStatus)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.isPinned) ...[
                            Transform.rotate(
                              angle: 45 * (math.pi / 180),
                              child: Icon(
                                Icons.push_pin_rounded,
                                size: 11,
                                color: metadataColor,
                              ),
                            ),
                            const SizedBox(width: 3),
                          ],
                          if ((widget.messageTimestamp ?? '').isNotEmpty)
                            Text(
                              widget.messageTimestamp!,
                              style: TextStyle(color: metadataColor, fontSize: 10),
                            ),
                          if (widget.isSentByMe && widget.messageState != null) ...[
                            const SizedBox(width: 4),
                            Icon(
                              widget.messageState!,
                              size: 12,
                              color: widget.hasReadReceipt ? const Color(0xFF4DA3FF) : metadataColor,
                            ),
                          ],
                        ],
                      ),
                  ],
                ),
                if (widget.uploadFailed &&
                    (widget.uploadError ?? '').trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      widget.uploadError!.trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.red.shade100,
                        fontSize: 9,
                      ),
                    ),
                  ),
                if (_errorMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      _errorMessage!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: foregroundColor,
                        fontSize: 9,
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
    );
  }
}

class _ZenoraVoiceWavePainter extends CustomPainter {
  const _ZenoraVoiceWavePainter({
    required this.amplitudes,
    required this.progress,
    required this.baseColor,
    required this.playedColor,
  });

  final List<double> amplitudes;
  final double progress;
  final Color baseColor;
  final Color playedColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (amplitudes.isEmpty || size.width <= 0 || size.height <= 0) return;

    const gap = 1.25;
    final count = amplitudes.length;
    final barWidth = math.max(
      .85,
      (size.width - gap * (count - 1)) / count,
    ).toDouble();
    final totalWidth = barWidth * count + gap * (count - 1);
    final startX = math.max(0.0, (size.width - totalWidth) / 2);
    final playedBars = progress.clamp(0.0, 1.0).toDouble() * count;
    final playheadPaint = Paint()
      ..color = playedColor
      ..strokeWidth = 1.1;

    for (var index = 0; index < count; index++) {
      final amplitude = amplitudes[index].abs().clamp(0.0, 1.0).toDouble();
      final visibleAmplitude =
          ZenoraVoiceWaveformService.displayAmplitude(amplitude);
      final isQuiet = amplitude < .018;
      final height =
          math.max(2.0, size.height * visibleAmplitude * .88).toDouble();
      final top = (size.height - height) / 2;
      final left = startX + index * (barWidth + gap);
      final rect = Rect.fromLTWH(left, top, barWidth, height);
      final radius = Radius.circular(barWidth / 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, radius),
        Paint()..color = isQuiet ? baseColor.withOpacity(.22) : baseColor,
      );

      final playedPart = (playedBars - index).clamp(0.0, 1.0).toDouble();
      if (playedPart > 0) {
        final playedRect = Rect.fromLTWH(
          left,
          top,
          barWidth * playedPart,
          height,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(playedRect, radius),
          Paint()..color = isQuiet ? playedColor.withOpacity(.32) : playedColor,
        );
      }
    }

    if (progress > 0 && progress < 1) {
      final playheadX = startX + playedBars * (barWidth + gap);
      canvas.drawLine(
        Offset(playheadX, 4),
        Offset(playheadX, size.height - 4),
        playheadPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ZenoraVoiceWavePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.baseColor != baseColor ||
        oldDelegate.playedColor != playedColor ||
        oldDelegate.amplitudes != amplitudes;
  }
}
