import 'dart:async';

import 'package:audio_waveforms/audio_waveforms.dart';
import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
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
  bool _isPreparing = false;
  bool _isStarting = false;
  bool _playWhenPrepared = false;
  bool _hasPreparationError = false;

  final double progressStep = 0.15;
  int durationCounter = -1;
  int currentDuration = 0;
  int _loadGeneration = 0;

  Future<void> _preparationQueue = Future<void>.value();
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
      final seconds = (durationMs ~/ 1000).clamp(0, currentDuration).toInt();
      if (durationCounter != seconds) {
        setState(() => durationCounter = seconds);
      }
    });

    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        controller.stop();
      }
    });

    _completionSubscription = playerController.onCompletion.listen((_) {
      _handlePlaybackCompleted();
    });

    unawaited(loadAudioFile());
  }

  @override
  void dispose() {
    // Invalidate any outstanding preparation before releasing native resources.
    _loadGeneration++;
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
      unawaited(loadAudioFile());
    }
  }

  Future<void> loadAudioFile() {
    final generation = ++_loadGeneration;
    final path = (widget.filePath ?? '').trim();

    if (path.isEmpty || !doesFileExistSync(path)) {
      _isPrepared = false;
      _isPreparing = false;
      _isStarting = false;
      _playWhenPrepared = false;
      _hasPreparationError = false;
      isPlaying = false;
      currentDuration = widget.duration ?? 0;
      durationCounter = -1;
      if (mounted) setState(() {});
      return Future<void>.value();
    }

    _isPrepared = false;
    _isPreparing = true;
    _isStarting = false;
    _hasPreparationError = false;
    isPlaying = false;
    durationCounter = -1;
    if (mounted) setState(() {});

    // PlayerController is a single native player. Serialize preparations so a
    // stale path cannot finish after and overwrite a newer message's source.
    final preparation =
        _preparationQueue.then((_) => _prepareAudioFile(path, generation));
    _preparationQueue = preparation.catchError((Object error) {
      debugPrint('Queued audio preparation failed: $error');
    });
    return preparation;
  }

  Future<void> _prepareAudioFile(String path, int generation) async {
    if (generation != _loadGeneration) return;

    try {
      try {
        await playerController.preparePlayer(
          path: path,
          shouldExtractWaveform: true,
          noOfSamples: 500,
          volume: 1.0,
        );
      } catch (waveformError) {
        // Waveform extraction is optional. Retry player setup without it so a
        // decoder/extractor failure does not make an otherwise playable file
        // permanently silent.
        debugPrint('Audio waveform extraction failed; retrying playback setup: $waveformError');
        if (generation != _loadGeneration) return;
        await playerController.preparePlayer(
          path: path,
          shouldExtractWaveform: false,
          volume: 1.0,
        );
      }

      if (generation != _loadGeneration) return;

      var extractedDurationMs = -1;
      try {
        extractedDurationMs =
            await playerController.getDuration(DurationType.max);
      } catch (durationError) {
        debugPrint('Audio duration lookup failed: $durationError');
      }

      if (generation != _loadGeneration || !mounted) return;

      currentDuration = widget.duration != null && widget.duration! > 0
          ? widget.duration!
          : (extractedDurationMs > 0 ? extractedDurationMs ~/ 1000 : 0);
      durationCounter = -1;
      _isPrepared = true;
      _isPreparing = false;
      _hasPreparationError = false;

      final shouldStartAfterPreparation = _playWhenPrepared;
      _playWhenPrepared = false;
      setState(() {});

      // A tap received while the file was being prepared is not discarded.
      if (shouldStartAfterPreparation) {
        await _startOrStopPlaying();
      }
    } catch (error, stackTrace) {
      if (generation != _loadGeneration) return;
      _isPrepared = false;
      _isPreparing = false;
      _isStarting = false;
      _playWhenPrepared = false;
      _hasPreparationError = true;
      isPlaying = false;
      debugPrint('Audio preparation failed: $error');
      debugPrint(stackTrace.toString());
      if (mounted) {
        setState(() {});
        showToastMessage('Unable to prepare this audio. Tap to retry.');
      }
    }
  }

  Future<void> _handlePlaybackCompleted() async {
    try {
      await playerController.seekTo(0);
    } catch (error) {
      debugPrint('Audio rewind after completion failed: $error');
    }
    if (!mounted) return;

    durationCounter = -1;
    isPlaying = false;
    _isStarting = false;
    final target = (controller.value - progressStep).clamp(0.0, 1.0).toDouble();
    controller.animateTo(
      target,
      duration: const Duration(milliseconds: 300),
    );
    setState(() {});
  }

  Future<void> _startOrStopPlaying() async {
    if (!mounted || _isStarting) return;

    try {
      if (isPlaying) {
        await playerController.pausePlayer();
        if (!mounted) return;
        isPlaying = false;
        final target =
            (controller.value - progressStep).clamp(0.0, 1.0).toDouble();
        controller.animateTo(
          target,
          duration: const Duration(milliseconds: 300),
        );
        setState(() {});
        return;
      }

      if (_isPreparing) {
        _playWhenPrepared = true;
        return;
      }

      final path = (widget.filePath ?? '').trim();
      if (!_isPrepared || path.isEmpty || !doesFileExistSync(path)) {
        _playWhenPrepared = true;
        await loadAudioFile();
        return;
      }

      _isStarting = true;
      setState(() {});
      await playerController.setFinishMode(finishMode: FinishMode.pause);
      await playerController.startPlayer();

      if (!mounted) return;
      _isStarting = false;
      isPlaying = true;
      if (durationCounter < 0) durationCounter = 0;
      final target =
          (controller.value + progressStep).clamp(0.0, 1.0).toDouble();
      controller.animateTo(
        target,
        duration: const Duration(milliseconds: 300),
      );
      setState(() {});
    } catch (error, stackTrace) {
      debugPrint('Audio playback failed: $error');
      debugPrint(stackTrace.toString());
      if (!mounted) return;
      _isStarting = false;
      isPlaying = false;
      setState(() {});
      showToastMessage('Could not play this audio. Tap to retry.');
    }
  }

  BorderRadiusGeometry getBorderRadius(
      {topLeft, bottomLeft, topRight, bottomRight}) {
    return BorderRadius.only(
      topLeft: Radius.circular(topLeft ? widget.borderRadius : 0),
      bottomLeft: Radius.circular(bottomLeft ? widget.borderRadius : 0),
      topRight: Radius.circular(topRight ? widget.borderRadius : 0),
      bottomRight: Radius.circular(bottomRight ? widget.borderRadius : 0),
    );
  }

  Widget audioWaveform(BuildContext context) {
    return AudioFileWaveforms(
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
              style: const TextStyle(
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

  Widget _buildPlaybackAction() {
    if (_isPreparing || _isStarting) {
      return const SizedBox(
        width: 23,
        height: 23,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          valueColor: AlwaysStoppedAnimation<Color>(Palette.primary),
        ),
      );
    }

    if (_hasPreparationError) {
      return const Icon(
        Icons.refresh_rounded,
        size: 23,
        color: Palette.primary,
      );
    }

    return Lottie.asset(
      "assets/json/play_pause${widget.isMessage ? '_message' : ''}.json",
      controller: controller,
      onLoaded: (composition) {
        controller.duration = composition.duration;
      },
      width: widget.isMessage ? 23 : 20,
      height: widget.isMessage ? 23 : 20,
      decoder: LottieComposition.decodeGZip,
    );
  }

  @override
  Widget build(BuildContext context) {
    final filePath = (widget.filePath ?? '').trim();
    final hasLocalFile = filePath.isNotEmpty && doesFileExistSync(filePath);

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
            child: !hasLocalFile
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
                      onTap: _startOrStopPlaying,
                      child: _buildPlaybackAction(),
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
