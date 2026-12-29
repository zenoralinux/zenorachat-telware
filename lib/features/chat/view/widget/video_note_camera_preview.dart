import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';

/// Mirrors CameraPreview's orientation priority: recording orientation,
/// paused-preview orientation, locked capture orientation, then device UI
/// orientation. Keeping the same source prevents the outer crop from fighting
/// CameraPreview's own rotation/aspect-ratio calculation.
DeviceOrientation videoNoteApplicablePreviewOrientation({
  required bool isRecordingVideo,
  required DeviceOrientation deviceOrientation,
  DeviceOrientation? recordingOrientation,
  DeviceOrientation? previewPauseOrientation,
  DeviceOrientation? lockedCaptureOrientation,
}) {
  if (isRecordingVideo && recordingOrientation != null) {
    return recordingOrientation;
  }
  return previewPauseOrientation ??
      lockedCaptureOrientation ??
      deviceOrientation;
}

/// Returns the display aspect ratio used by CameraPreview after its
/// orientation-aware quarter-turn. Portrait presentation inverts the sensor
/// ratio before the circular viewport applies a BoxFit.cover crop.
double videoNoteOrientedPreviewAspectRatio({
  required double cameraAspectRatio,
  required DeviceOrientation deviceOrientation,
}) {
  if (!cameraAspectRatio.isFinite || cameraAspectRatio <= 0) return 1.0;
  final isLandscape =
      deviceOrientation == DeviceOrientation.landscapeLeft ||
      deviceOrientation == DeviceOrientation.landscapeRight;
  return isLandscape ? cameraAspectRatio : 1 / cameraAspectRatio;
}


/// A true floating circular media viewport. No card, fill, backdrop or
/// rectangular decoration is painted behind the circular image.
class VideoNoteCircularPreview extends StatelessWidget {
  const VideoNoteCircularPreview({
    super.key,
    required this.child,
    this.size = 184,
    this.progress,
    this.isStarting = false,
    this.placeholderIcon = Icons.videocam_rounded,
  });

  final Widget? child;
  final double size;
  final double? progress;
  final bool isStarting;
  final IconData placeholderIcon;

  @override
  Widget build(BuildContext context) {
    final themeColors = ZenoraThemeColors.of(context);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipOval(child: child ?? const SizedBox.expand()),
          if (progress != null)
            IgnorePointer(
              child: CircularProgressIndicator(
                value: progress!.clamp(0.0, 1.0).toDouble(),
                strokeWidth: 4,
                color: themeColors.primaryAccent,
                backgroundColor: Colors.white24,
              ),
            ),
          if (child == null)
            Center(
              child: isStarting
                  ? const SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: themeColors.primaryAccent,
                      ),
                    )
                  : Icon(placeholderIcon, color: themeColors.primaryAccent, size: 32),
            ),
        ],
      ),
    );
  }
}


/// Places the camera/video preview and the composer controls in independent
/// sibling layers. The controls background can never fill the preview area.
class VideoNoteFloatingPreviewLayout extends StatelessWidget {
  const VideoNoteFloatingPreviewLayout({
    super.key,
    required this.preview,
    required this.controls,
  });

  final Widget preview;
  final Widget controls;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey<String>('video-note-floating-preview-layout'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KeyedSubtree(
          key: const ValueKey<String>('video-note-floating-preview-layer'),
          child: preview,
        ),
        KeyedSubtree(
          key: const ValueKey<String>('video-note-floating-controls-layer'),
          child: controls,
        ),
      ],
    );
  }
}

/// Circular live camera viewfinder above the shared composer recording row.
/// The switch control is detached from the image and never covers the video.
class VideoNoteCameraPreview extends StatelessWidget {
  const VideoNoteCameraPreview({
    super.key,
    required this.controller,
    required this.progress,
    required this.isStarting,
    this.canSwitchCamera = false,
    this.isSwitchingCamera = false,
    this.onSwitchCamera,
  });

  final CameraController? controller;
  final double progress;
  final bool isStarting;
  final bool canSwitchCamera;
  final bool isSwitchingCamera;
  final VoidCallback? onSwitchCamera;

  @override
  Widget build(BuildContext context) {
    final cameraReady = controller?.value.isInitialized == true;
    final cameraValue = cameraReady ? controller!.value : null;
    final previewOrientation = cameraValue == null
        ? DeviceOrientation.portraitUp
        : videoNoteApplicablePreviewOrientation(
            isRecordingVideo: cameraValue.isRecordingVideo,
            recordingOrientation: cameraValue.recordingOrientation,
            previewPauseOrientation: cameraValue.previewPauseOrientation,
            lockedCaptureOrientation: cameraValue.lockedCaptureOrientation,
            deviceOrientation: cameraValue.deviceOrientation,
          );
    final displayAspectRatio = cameraValue == null
        ? 1.0
        : videoNoteOrientedPreviewAspectRatio(
            cameraAspectRatio: cameraValue.aspectRatio,
            deviceOrientation: previewOrientation,
          );
    final previewWidth = displayAspectRatio >= 1.0
        ? displayAspectRatio * 1000
        : 1000.0;
    final previewHeight = displayAspectRatio >= 1.0
        ? 1000.0
        : 1000 / displayAspectRatio;
    final livePreview = cameraReady
        ? FittedBox(
            fit: BoxFit.cover,
            child: SizedBox(
              width: previewWidth,
              height: previewHeight,
              child: CameraPreview(controller!),
            ),
          )
        : null;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 5),
      child: Center(
        child: SizedBox(
          width: 280,
          height: 194,
          child: Stack(
            children: [
              Align(
                alignment: Alignment.center,
                child: VideoNoteCircularPreview(
                  key: const ValueKey<String>('video-note-camera-viewfinder'),
                  child: livePreview,
                  progress: progress,
                  isStarting: isStarting,
                ),
              ),
              if (canSwitchCamera)
                Positioned(
                  right: 0,
                  top: 75,
                  child: IconButton(
                    tooltip: 'Switch camera',
                    onPressed: isSwitchingCamera ? null : onSwitchCamera,
                    icon: isSwitchingCamera
                        ? const SizedBox(
                            width: 21,
                            height: 21,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(
                            Icons.cameraswitch_rounded,
                            color: Colors.white,
                            size: 27,
                          ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}