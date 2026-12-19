import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

/// Circular live camera viewfinder shown above the shared composer recording
/// row. The recording timer and slide/lock controls remain in the row below.
class VideoNoteCameraPreview extends StatelessWidget {
  const VideoNoteCameraPreview({
    super.key,
    required this.controller,
    required this.progress,
    required this.isStarting,
  });

  final CameraController? controller;
  final double progress;
  final bool isStarting;

  @override
  Widget build(BuildContext context) {
    final cameraReady = controller?.value.isInitialized == true;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 5),
      child: Center(
        child: SizedBox(
          key: const ValueKey<String>('video-note-camera-viewfinder'),
          width: 184,
          height: 184,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ClipOval(
                child: cameraReady
                    ? CameraPreview(controller!)
                    : const ColoredBox(color: Color(0xFF20242D)),
              ),
              IgnorePointer(
                child: CircularProgressIndicator(
                  value: progress.clamp(0.0, 1.0).toDouble(),
                  strokeWidth: 4,
                  color: Palette.accent,
                  backgroundColor: Colors.white24,
                ),
              ),
              if (!cameraReady)
                Center(
                  child: isStarting
                      ? const SizedBox(
                          width: 28,
                          height: 28,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(
                          Icons.videocam_rounded,
                          color: Colors.white70,
                          size: 32,
                        ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
