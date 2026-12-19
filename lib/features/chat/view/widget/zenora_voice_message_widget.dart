import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_waveforms/audio_waveforms.dart' show PlayerController;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_voice_playback_service.dart';

/// Telegram-like voice bubble backed only by ZenoraChat's authenticated media API.
class ZenoraVoiceMessageWidget extends StatefulWidget {
  final String roomId;
  final String messageId;
  final String? filePath;
  final String? fileName;
  final String? url;
  final int? duration;
  final bool isUploading;
  final double uploadProgress;
  final bool uploadFailed;
  final VoidCallback? onCancelUpload;
  final VoidCallback? onRetryUpload;
  final void Function(String?) onDownloadTap;

  const ZenoraVoiceMessageWidget({
    super.key,
    required this.roomId,
    required this.messageId,
    required this.onDownloadTap,
    this.filePath,
    this.fileName,
    this.url,
    this.duration,
    this.isUploading = false,
    this.uploadProgress = 0,
    this.uploadFailed = false,
    this.onCancelUpload,
    this.onRetryUpload,
  });

  @override
  State<ZenoraVoiceMessageWidget> createState() =>
      _ZenoraVoiceMessageWidgetState();
}

class _ZenoraVoiceMessageWidgetState extends State<ZenoraVoiceMessageWidget> {
  static const List<double> _wavePattern = <double>[
    .35, .45, .60, .78, .58, .42, .66, .50, .32, .54,
    .74, .44, .62, .38, .82, .52, .31, .69, .47, .76,
    .40, .57, .88, .46, .64, .34, .72, .50, .81, .43,
    .60, .37, .70, .48, .84, .55, .33, .67, .45, .75,
  ];

  static final Map<String, List<double>> _waveformCache =
      <String, List<double>>{};

  final ZenoraVoicePlaybackService _playback =
      ZenoraVoicePlaybackService.instance;
  List<double> _waveform = List<double>.generate(
    44,
    (index) => _wavePattern[index % _wavePattern.length],
    growable: false,
  );

  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<Duration?>? _durationSubscription;
  StreamSubscription<PlayerState>? _playerStateSubscription;
  CancelToken? _downloadToken;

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
    unawaited(_restoreCachedFile());
  }

  @override
  void didUpdateWidget(covariant ZenoraVoiceMessageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.roomId != widget.roomId ||
        oldWidget.messageId != widget.messageId ||
        oldWidget.filePath != widget.filePath) {
      _localFilePath = widget.filePath;
      _localFileReady = false;
      _errorMessage = null;
      unawaited(_restoreCachedFile());
    }
  }

  Future<void> _restoreCachedFile() async {
    final generation = ++_restoreGeneration;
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
    final cached = _waveformCache[normalizedPath];
    if (cached != null) {
      if (mounted) setState(() => _waveform = cached);
      return;
    }

    final file = File(normalizedPath);
    if (!await file.exists() || await file.length() <= 0) return;
    final extractor = PlayerController();
    try {
      final values = await extractor.extractWaveformData(
        path: normalizedPath,
        noOfSamples: 44,
      );
      if (values.isEmpty) return;
      final normalized = List<double>.unmodifiable(
        values.map((value) => value.abs().clamp(.05, 1.0).toDouble()),
      );
      _waveformCache[normalizedPath] = normalized;
      if (mounted) setState(() => _waveform = normalized);
    } catch (error) {
      debugPrint('Zenora voice waveform extraction skipped: $error');
    } finally {
      extractor.dispose();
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
      _downloadToken?.cancel('Voice download cancelled by user.');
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

    final token = CancelToken();
    _downloadToken = token;
    setState(() {
      _isDownloading = true;
      _receivedBytes = 0;
      _totalBytes = 0;
      _errorMessage = null;
    });

    try {
      final savedPath = await ZenoraApiClient.instance.downloadProtectedMedia(
        url: url,
        fileName: widget.fileName,
        cacheKey: _cacheKey,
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

      final savedFile = File(savedPath);
      if (!await savedFile.exists() || await savedFile.length() <= 0) {
        throw StateError('The downloaded voice file is missing or empty.');
      }

      setState(() {
        _localFilePath = savedPath;
        _localFileReady = true;
        _errorMessage = null;
      });
      widget.onDownloadTap(savedPath);
      unawaited(_extractVoiceWaveform(savedPath));
    } on DioException catch (error) {
      if (!token.isCancelled && mounted) {
        setState(() {
          _errorMessage = error.response?.statusCode == 404
              ? 'Voice file not found on the server.'
              : 'Download failed. Tap to retry.';
        });
      }
    } catch (error) {
      if (!token.isCancelled && mounted) {
        debugPrint('Zenora voice download failed: ' + error.toString());
        setState(() => _errorMessage = 'Download failed. Tap to retry.');
      }
    } finally {
      if (mounted && identical(_downloadToken, token)) {
        setState(() {
          _isDownloading = false;
          _downloadToken = null;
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
    final hasLocalFile =
        _localFileReady && (_localFilePath ?? '').trim().isNotEmpty;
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
    final IconData icon = widget.isUploading || _isDownloading
        ? Icons.close_rounded
        : widget.uploadFailed || (_errorMessage != null && !hasLocalFile)
            ? Icons.refresh_rounded
            : _isPlaying
                ? Icons.pause_rounded
                : hasLocalFile
                    ? Icons.play_arrow_rounded
                    : Icons.arrow_downward_rounded;

    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 210, maxWidth: 286),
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
                width: 46,
                height: 46,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (isTransferring)
                      SizedBox(
                        width: 44,
                        height: 44,
                        child: CircularProgressIndicator(
                          value: (widget.isUploading && transferProgress <= 0) ||
                                  (_isDownloading && _totalBytes <= 0)
                              ? null
                              : transferProgress,
                          strokeWidth: 2.5,
                          backgroundColor:
                              Palette.primaryText.withOpacity(.18),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            Palette.accent,
                          ),
                        ),
                      ),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      width: 36,
                      height: 36,
                      decoration: const BoxDecoration(
                        color: Palette.accent,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: isBuffering
                            ? const SizedBox(
                                width: 17,
                                height: 17,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Colors.white,
                                  ),
                                ),
                              )
                            : Icon(
                                icon,
                                size: widget.isUploading || _isDownloading
                                    ? 20
                                    : 22,
                                color: Colors.white,
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 34,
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
                        child: CustomPaint(
                          size: Size(constraints.maxWidth, 34),
                          painter: _ZenoraVoiceWavePainter(
                            amplitudes: _waveform,
                            progress: progress,
                            baseColor:
                                Palette.primaryText.withOpacity(.34),
                            playedColor: Palette.accent,
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _formatTime(currentDuration),
                      style: TextStyle(
                        color: Palette.primaryText,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      _formatTime(totalDuration),
                      style: TextStyle(
                        color: Palette.primaryText.withOpacity(.76),
                        fontSize: 11,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                if (_errorMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      _errorMessage!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.redAccent,
                        fontSize: 9,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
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
    const gap = 2.0;
    final count = amplitudes.length;
    final double barWidth = math.max(
      1.25,
      (size.width - gap * (count - 1)) / count,
    ).toDouble();
    final double totalWidth = barWidth * count + gap * (count - 1);
    final double startX =
        math.max(0.0, (size.width - totalWidth) / 2).toDouble();
    final playedBars = progress.clamp(0.0, 1.0).toDouble() * count;
    final basePaint = Paint()..color = baseColor;
    final playedPaint = Paint()..color = playedColor;

    for (var index = 0; index < count; index++) {
      final amplitude = amplitudes[index].clamp(.12, 1.0).toDouble();
      final double height =
          math.max(4.0, size.height * amplitude * .86).toDouble();
      final top = (size.height - height) / 2;
      final left = startX + index * (barWidth + gap);
      final fullRect = Rect.fromLTWH(left, top, barWidth, height);
      final radius = Radius.circular(barWidth / 2);
      canvas.drawRRect(RRect.fromRectAndRadius(fullRect, radius), basePaint);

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
          playedPaint,
        );
      }
    }

    final playheadX = startX + playedBars * (barWidth + gap);
    final playheadPaint = Paint()
      ..color = playedColor
      ..strokeWidth = 1.2;
    if (progress > 0 && progress < 1) {
      canvas.drawLine(
        Offset(playheadX, 2),
        Offset(playheadX, size.height - 2),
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
