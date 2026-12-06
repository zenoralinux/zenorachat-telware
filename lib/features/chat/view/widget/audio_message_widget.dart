import 'dart:async';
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
  late PlayerController playerController;
  bool isPlaying = false;
  late AnimationController controller;
  final progressStep = 0.15;
  int durationCounter = -1;
  int currentDuration = 0;
  StreamSubscription<int>? _durationSubscription;
  StreamSubscription<void>? _completionSubscription;
  bool _isPrepared = false;
  bool _isPreparing = false;
  String? _prepareError;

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
    _completionSubscription = playerController.onCompletion.listen((_) async {
      await playerController.seekTo(0);
      if (mounted) {
        durationCounter = -1;
        setState(() {
          isPlaying = false;
          controller.animateTo(controller.value - progressStep,
              duration: const Duration(milliseconds: 300));
        });
      }
    });
    loadAudioFile();
  }

  @override
  void dispose() {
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
      loadAudioFile();
    }
  }

  Future<void> loadAudioFile() async {
    final path = widget.filePath;
    if (path == null || !doesFileExistSync(path)) {
      _isPrepared = false;
      currentDuration = widget.duration ?? 0;
      durationCounter = -1;
      if (mounted) setState(() {});
      return;
    }
    try {
      _isPreparing = true;
      _isPrepared = false;
      _prepareError = null;
      if (mounted) setState(() {});
      await playerController.preparePlayer(
        path: path,
        shouldExtractWaveform: true,
        noOfSamples: 500,
        volume: 1.0,
      );
      final extractedDurationMs =
          await playerController.getDuration(DurationType.max);
      currentDuration = widget.duration != null && widget.duration! > 0
          ? widget.duration!
          : (extractedDurationMs > 0 ? extractedDurationMs ~/ 1000 : 0);
      durationCounter = -1;
      _isPrepared = true;
      _prepareError = null;
      if (mounted) setState(() {});
    } catch (error) {
      _isPrepared = false;
      _prepareError = error.toString();
      debugPrint('Audio preparation failed: $error');
      if (mounted) setState(() {});
    } finally {
      _isPreparing = false;
      if (mounted) setState(() {});
    }
  }

  void _startOrStopPlaying() async {
    try {
      if (isPlaying) {
        await playerController.pausePlayer();
        controller.animateTo(controller.value - progressStep,
            duration: const Duration(milliseconds: 300));
        isPlaying = false;
      } else {
        if (!_isPrepared) {
          if (!_isPreparing) await loadAudioFile();
          if (!_isPrepared) {
            showToastMessage('Audio could not be prepared. Tap the retry icon.');
            return;
          }
        }
        if (durationCounter < 0) durationCounter = 0;
        await playerController.setFinishMode(finishMode: FinishMode.pause);
        await playerController.startPlayer();
        controller.animateTo(controller.value + progressStep,
            duration: const Duration(milliseconds: 300));
        isPlaying = true;
      }
      setState(() {});
    } catch (e) {
      debugPrint(e.toString());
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
                fontSize: widget.isMessage ? 13 : 13,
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
              // Set the background color
              borderRadius: getBorderRadius(
                topLeft: true,
                bottomLeft: true,
                topRight: widget.isMessage,
                bottomRight: widget.isMessage,
              ), // Set border radius
            ),
            child: widget.filePath == null ||
                    !doesFileExistSync(widget.filePath!)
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
                    child: _isPrepared
                        ? GestureDetector(
                            key: GlobalKeyCategoryManager.addKey('audioMessageToggle'),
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
                          )
                        : IconButton(
                            tooltip: _isPreparing ? 'Preparing audio' : 'Retry audio preparation',
                            onPressed: _isPreparing ? null : loadAudioFile,
                            icon: _isPreparing
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.refresh, color: Colors.black87),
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
