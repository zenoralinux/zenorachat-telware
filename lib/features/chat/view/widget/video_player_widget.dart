import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/features/chat/view/widget/download_widget.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:video_player/video_player.dart';

class VideoPlayerWidget extends StatefulWidget {
  final String? filePath;
  final String? fileName;
  final String? url;
  final void Function(String?) onDownloadTap;

  const VideoPlayerWidget({
    super.key,
    this.filePath,
    this.fileName,
    this.url,
    required this.onDownloadTap,
  });

  @override
  State<VideoPlayerWidget> createState() => _VideoPlayerWidgetState();
}

class _VideoPlayerWidgetState extends State<VideoPlayerWidget> {
  VideoPlayerController? _controller;
  int durationCounter = 0;
  bool showTotalDuration = true;
  bool _isInitializing = false;
  bool _hasError = false;
  Timer? _timer;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    final path = (widget.filePath ?? '').trim();
    if (path.isNotEmpty && doesFileExistSync(path)) {
      unawaited(_initializeController(path));
    }
  }

  @override
  void didUpdateWidget(covariant VideoPlayerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      final path = (widget.filePath ?? '').trim();
      if (path.isNotEmpty && doesFileExistSync(path)) {
        unawaited(_initializeController(path));
      } else {
        unawaited(_initializeController(null));
      }
    }
  }

  Future<void> _initializeController(String? filePath) async {
    final generation = ++_generation;
    final previous = _controller;
    _controller = null;
    previous?.removeListener(_handleControllerChanged);
    if (previous != null) {
      try {
        await previous.dispose();
      } catch (_) {}
    }

    final normalizedPath = (filePath ?? '').trim();
    if (normalizedPath.isEmpty || !doesFileExistSync(normalizedPath)) {
      if (mounted && generation == _generation) {
        setState(() {
          _isInitializing = false;
          _hasError = false;
          durationCounter = 0;
          showTotalDuration = true;
        });
      }
      return;
    }

    if (mounted && generation == _generation) {
      setState(() {
        _isInitializing = true;
        _hasError = false;
      });
    }

    final next = VideoPlayerController.file(File(normalizedPath));
    _controller = next;
    try {
      await next.initialize();
      if (!mounted || generation != _generation ||
          !identical(_controller, next)) {
        await next.dispose();
        return;
      }
      await next.setLooping(false);
      next.addListener(_handleControllerChanged);
      setState(() {
        durationCounter = next.value.duration.inSeconds;
        showTotalDuration = true;
        _isInitializing = false;
        _hasError = false;
      });
    } catch (error) {
      debugPrint('Legacy video initialization failed: $error');
      if (identical(_controller, next)) {
        _controller = null;
      }
      try {
        await next.dispose();
      } catch (_) {}
      if (mounted && generation == _generation) {
        setState(() {
          _isInitializing = false;
          _hasError = true;
        });
      }
    }
  }

  void _handleControllerChanged() {
    final controller = _controller;
    if (!mounted || controller == null || !controller.value.isInitialized) {
      return;
    }
    if (controller.value.position >= controller.value.duration &&
        !showTotalDuration) {
      _timer?.cancel();
      setState(() => showTotalDuration = true);
    }
  }

  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    final controller = _controller;
    controller?.removeListener(_handleControllerChanged);
    if (controller != null) unawaited(controller.dispose());
    super.dispose();
  }

  void startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final controller = _controller;
      if (mounted && controller?.value.isPlaying == true) {
        setState(() {
          durationCounter = controller!.value.position.inSeconds;
          showTotalDuration = false;
        });
      } else {
        timer.cancel();
      }
    });
  }

  String formatDuration(int seconds) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final duration = Duration(seconds: seconds);
    final hours = twoDigits(duration.inHours);
    final minutes = twoDigits(duration.inMinutes.remainder(60));
    final secondsPart = twoDigits(duration.inSeconds.remainder(60));

    return hours != "00"
        ? "$hours:$minutes:$secondsPart"
        : "$minutes:$secondsPart";
  }

  @override
  Widget build(BuildContext context) {
    final path = (widget.filePath ?? '').trim();
    if (path.isEmpty || !doesFileExistSync(path)) {
      return SizedBox(
        width: 200,
        height: 200,
        child: Center(
          child: DownloadWidget(
            onTap: widget.onDownloadTap,
            url: widget.url,
            fileName: widget.fileName,
            color: Colors.white,
          ),
        ),
      );
    }

    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return SizedBox(
        width: 200,
        height: 200,
        child: Center(
          child: _isInitializing
              ? const CircularProgressIndicator(color: Palette.accent)
              : Icon(
                  _hasError
                      ? Icons.broken_image_outlined
                      : Icons.videocam_outlined,
                  color: Palette.accentText,
                ),
        ),
      );
    }

    return SizedBox(
      width: 200,
      height: 200,
      child: GestureDetector(
        key: GlobalKeyCategoryManager.addKey('toggleVideoMessageButton'),
        onTap: () {
          setState(() {
            if (controller.value.isPlaying) {
              controller.pause();
              _timer?.cancel();
            } else {
              controller.play();
              startTimer();
            }
          });
        },
        child: Stack(
          children: [
            SizedBox.expand(
              child: Center(
                child: AspectRatio(
                  aspectRatio: controller.value.aspectRatio,
                  child: VideoPlayer(controller),
                ),
              ),
            ),
            Positioned(
              bottom: 5,
              left: 5,
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.6),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  formatDuration(showTotalDuration
                      ? controller.value.duration.inSeconds
                      : durationCounter),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
