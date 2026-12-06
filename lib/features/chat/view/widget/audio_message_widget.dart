import 'dart:async';
import 'dart:io';

import 'package:audio_waveforms/audio_waveforms.dart';
import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/chat/view/widget/download_widget.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

import '../../utils/chat_utils.dart';

class AudioMessageWidget extends StatefulWidget {
  final String? filePath;
  final String? fileName;
  final String? url;
  final int? duration;
  final bool isMessage;
  final double borderRadius;
  final void Function(String?) onDownloadTap;

  const AudioMessageWidget({
    super.key,
    this.borderRadius = 30,
    this.duration,
    this.filePath,
    this.fileName,
    required this.onDownloadTap,
    this.url,
    this.isMessage = true,
  });

  @override
  AudioMessageWidgetState createState() => AudioMessageWidgetState();
}

class AudioMessageWidgetState extends State<AudioMessageWidget>
    with TickerProviderStateMixin {
  late final PlayerController playerController;
  late final AnimationController controller;

  bool isPlaying = false;
  bool _isPrepared = false;
  bool _playbackOperationInProgress = false;

  int durationCounter = -1;
  int currentDuration = 0;
  int _preparationGeneration = 0;

  Future<void>? _preparationFuture;
  StreamSubscription<int>? _durationSubscription;
  StreamSubscription<void>? _completionSubscription;

  @override
  void initState() {
    super.initState();
    playerController = PlayerController();
    controller = AnimationController(vsync: this);

    _durationSubscription =
        playerController.onCurrentDurationChanged.listen((durationMs) {
      if (!mounted) return;
      final seconds = durationMs ~/ 1000;
      final upperBound = currentDuration > 0 ? currentDuration : seconds;
      final boundedSeconds = seconds.clamp(0, upperBound).toInt();
      if (durationCounter != boundedSeconds) {
        setState(() => durationCounter = boundedSeconds);
      }
    });

    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        controller.stop();
      }
    });

    _completionSubscription = playerController.onCompletion.listen((_) async {
      try {
        await playerController.seekTo(0);
      } catch (error) {
        debugPrint('Voice playback reset failed: $error');
      }
      if (!mounted) return;
      setState(() {
        isPlaying = false;
        durationCounter = -1;
      });
      controller.reverse();
    });

    unawaited(loadAudioFile());
  }

  @override
  void dispose() {
    _preparationGeneration++;
    _durationSubscription?.cancel();
    _completionSubscription?.cancel();
    controller.dispose();
    playerController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(AudioMessageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath ||
        oldWidget.url != widget.url ||
        oldWidget.fileName != widget.fileName) {
      isPlaying = false;
      controller.reverse();
      unawaited(loadAudioFile());
    }
  }

  Future<void> loadAudioFile() {
    final path = widget.filePath?.trim();
    final generation = ++_preparationGeneration;

    _isPrepared = false;
    durationCounter = -1;
    currentDuration = widget.duration ?? 0;

    if (path == null || path.isEmpty || !doesFileExistSync(path)) {
      if (mounted) setState(() {});
      final completed = Future<void>.value();
      _preparationFuture = completed;
      return completed;
    }

    if (mounted) setState(() {});
    final preparation = _prepareAudioFile(path, generation);
    _preparationFuture = preparation;
    return preparation;
  }

  Future<void> _prepareAudioFile(String path, int generation) async {
    try {
      final file = File(path);
      if (!await file.exists() || await file.length() <= 0) {
        throw StateError('The downloaded voice file is missing or empty.');
      }

      await playerController.preparePlayer(
        path: path,
        shouldExtractWaveform: true,
        noOfSamples: 120,
        volume: 1.0,
      );

      final extractedDurationMs =
          await playerController.getDuration(DurationType.max);
      if (!mounted || generation != _preparationGeneration) return;

      if ((widget.duration ?? 0) > 0) {
        currentDuration = widget.duration!;
      } else if (extractedDurationMs > 0) {
        currentDuration = (extractedDurationMs / 1000).ceil();
      } else {
        currentDuration = 0;
      }

      durationCounter = -1;
      _isPrepared = true;
      setState(() {});
    } catch (error) {
      debugPrint('Audio preparation failed for $path: $error');
      if (mounted && generation == _preparationGeneration) {
        _isPrepared = false;
        durationCounter = -1;
        setState(() {});
      }
    } finally {
      if (mounted && generation == _preparationGeneration) {
        setState(() {});
      }
    }
  }

  Future<void> _startOrStopPlaying() async {
    if (_playbackOperationInProgress) return;
    _playbackOperationInProgress = true;

    try {
      if (!isPlaying && !_isPrepared) {
        final path = widget.filePath?.trim() ?? '';
        if (path.isEmpty || !await File(path).exists()) {
          showToastMessage('Download the voice message before playing it.');
          return;
        }

        final preparation = _preparationFuture ?? loadAudioFile();
        await preparation;
        if (!mounted || !_isPrepared) {
          showToastMessage('This audio file could not be prepared. Tap to retry.');
          return;
        }
      }

      if (isPlaying) {
        await playerController.pausePlayer();
        if (!mounted) return;
        setState(() => isPlaying = false);
        controller.reverse();
      } else {
        await playerController.setFinishMode(finishMode: FinishMode.pause);
        await playerController.startPlayer();
        if (!mounted) return;
        setState(() => isPlaying = true);
        controller.forward();
      }
    } catch (error) {
      debugPrint('Audio playback failed: $error');
      if (mounted) {
        setState(() => isPlaying = false);
        controller.reverse();
        showToastMessage('Could not play this voice message.');
      }
    } finally {
      _playbackOperationInProgress = false;
    }
  }

  BorderRadiusGeometry getBorderRadius(
      {topLeft = false,
      bottomLeft = false,
      topRight = false,
      bottomRight = false}) {
    return BorderRadius.only(
      topLeft: Radius.circular(topLeft ? widget.borderRadius : 0),
      bottomLeft: Radius.circular(bottomLeft ? widget.borderRadius : 0),
      topRight: Radius.circular(topRight ? widget.borderRadius : 0),
      bottomRight: Radius.circular(bottomRight ? widget.borderRadius : 0),
    );
  }

  Widget audioWaveform(BuildContext context) {
    return AudioFileWaveforms(
      key: GlobalKeyCategoryManager.addKey('audioWaveform'),
      size: Size(200.0, widget.isMessage ? 30 : 40.0),
      playerController: playerController,
      enableSeekGesture: true,
      continuousWaveform: false,
      waveformType: WaveformType.fitWidth,
      playerWaveStyle: PlayerWaveStyle(
        fixedWaveColor: Colors.white38,
        liveWaveColor: Colors.white,
        showSeekLine: false,
        spacing: 4,
        waveThickness: 2,
        scaleFactor: widget.isMessage ? 30 : 10,
      ),
      margin: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(0),
        color: widget.isMessage ? Colors.transparent : Palette.accent,
      ),
    );
  }

  Widget audioDuration(BuildContext context) {
    return Container(
      width: widget.isMessage ? null : 60,
      height: widget.isMessage ? null : 40,
      margin: EdgeInsets.only(
        bottom: widget.isMessage ? 15 : 0,
      ),
      decoration: BoxDecoration(
        color: widget.isMessage ? Colors.transparent : Palette.accent,
        borderRadius: getBorderRadius(
          topRight: true,
          topLeft: widget.isMessage,
          bottomLeft: widget.isMessage,
          bottomRight: true,
        ),
      ),
      child: Center(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              formatTime(durationCounter != -1 && widget.isMessage
                  ? durationCounter
                  : currentDuration),
              style: TextStyle(
                color: Palette.primaryText,
                fontSize: 13,
                fontWeight: FontWeight.w400,
              ),
            ),
            if (widget.isMessage) ...[
              const SizedBox(width: 2),
              Container(
                padding: const EdgeInsets.only(top: 2),
                child: const Icon(
                  Icons.circle,
                  color: Palette.primaryText,
                  size: 9,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final localFileAvailable = widget.filePath != null &&
        widget.filePath!.trim().isNotEmpty &&
        doesFileExistSync(widget.filePath!);

    return SizedBox(
      child: Row(
        children: [
          Container(
            width: 50,
            height: widget.isMessage ? 50 : 40,
            margin: EdgeInsets.only(
              right: widget.isMessage ? 10 : 0,
              left: widget.isMessage ? 10 : 0,
              bottom: widget.isMessage ? 10 : 0,
            ),
            decoration: BoxDecoration(
              color: widget.isMessage ? Colors.white : Palette.accent,
              borderRadius: getBorderRadius(
                topLeft: true,
                bottomLeft: true,
                topRight: widget.isMessage,
                bottomRight: widget.isMessage,
              ),
            ),
            child: !localFileAvailable
                ? DownloadWidget(
                    onTap: widget.onDownloadTap,
                    url: widget.url,
                    fileName: widget.fileName,
                    downloadWithProgress: (url, fileName, onProgress) {
                      final mediaUrl = (url ?? '').trim();
                      if (!mediaUrl.contains('/api/media_download.php')) {
                        return Future<String?>.value(null);
                      }
                      return ZenoraApiClient.instance.downloadProtectedMedia(
                        url: mediaUrl,
                        fileName: fileName,
                        onReceiveProgress: onProgress,
                      );
                    },
                  )
                : Align(
                    alignment: Alignment.center,
                    child: GestureDetector(
                      key:
                          GlobalKeyCategoryManager.addKey('audioMessageToggle'),
                      onTap: _startOrStopPlaying,
                      child: Lottie.asset(
                        "assets/json/play_pause${widget.isMessage ? '_message' : ''}.json",
                        controller: controller,
                        onLoaded: (composition) {
                          controller.duration = composition.duration;
                        },
                        width: widget.isMessage ? 23 : 20,
                        height: widget.isMessage ? 23 : 20,
                        decoder: LottieComposition.decodeGZip,
                      ),
                    ),
                  ),
          ),
          if (!widget.isMessage) ...[
            audioWaveform(context),
            audioDuration(context),
          ] else
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                audioWaveform(context),
                audioDuration(context),
              ],
            ),
        ],
      ),
    );
  }
}
