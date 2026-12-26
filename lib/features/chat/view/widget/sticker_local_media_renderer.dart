import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:fvp/fvp.dart';
import 'package:lottie/lottie.dart';
import 'package:video_player/video_player.dart';
import 'package:telware_cross_platform/features/chat/utils/sticker_media_utils.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_alpha_skeleton.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_sticker_preview_service.dart';

/// Shared local renderer used by chat bubbles and the sticker-pack grid.
///
/// WEBP/GIF/PNG previews are decoded locally. WEBM frames are captured from
/// FVP's real transparent video texture; TGS/JSON frames are captured from
/// Lottie's Flutter renderer. Both animated formats therefore preserve alpha.
class StickerLocalMediaRenderer extends StatefulWidget {
  const StickerLocalMediaRenderer({
    super.key,
    required this.filePath,
    this.width = 200,
    this.height = 200,
    this.fit = BoxFit.contain,
  });

  final String filePath;
  final double width;
  final double height;
  final BoxFit fit;

  @override
  State<StickerLocalMediaRenderer> createState() =>
      _StickerLocalMediaRendererState();
}

class _StickerLocalMediaRendererState extends State<StickerLocalMediaRenderer> {
  final GlobalKey _captureKey = GlobalKey();

  String? _previewPath;
  VideoPlayerController? _videoController;
  int _generation = 0;
  bool _rasterPreviewResolved = false;
  bool _videoInitialized = false;
  bool _videoReady = false;
  bool _videoFailed = false;
  bool _compositionLoaded = false;
  bool _compositionReady = false;
  bool _compositionCapturePending = false;

  String? get _extension => stickerExtensionFromPath(widget.filePath);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant StickerLocalMediaRenderer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final previous = _videoController;
    _videoController = null;
    await previous?.dispose();
    if (!mounted || generation != _generation) return;

    setState(() {
      _previewPath = null;
      _rasterPreviewResolved = false;
      _videoInitialized = false;
      _videoReady = false;
      _videoFailed = false;
      _compositionLoaded = false;
      _compositionReady = false;
      _compositionCapturePending = false;
    });

    final source = File(widget.filePath);
    if (!await source.exists() || await source.length() <= 0) {
      if (mounted && generation == _generation) {
        setState(() => _videoFailed = true);
      }
      return;
    }

    final extension = _extension;
    if (extension == null) {
      if (mounted && generation == _generation) {
        setState(() => _videoFailed = true);
      }
      return;
    }

    final cached = await ZenoraStickerPreviewService.cachedPreviewPath(
      widget.filePath,
    );
    if (!mounted || generation != _generation) return;
    if (cached != null) {
      setState(() => _previewPath = cached);
    }

    if (extension == 'webm') {
      await _initializeVideo(generation);
      return;
    }

    if (extension == 'tgs' || extension == 'json') {
      return; // Lottie invokes _onCompositionLoaded after its local decode.
    }

    final generated = await ZenoraStickerPreviewService.ensureRasterPreview(
      widget.filePath,
    );
    if (!mounted || generation != _generation) return;
    setState(() {
      _previewPath = generated ?? _previewPath;
      _rasterPreviewResolved = true;
    });
  }

  Future<void> _initializeVideo(int generation) async {
    VideoPlayerController? next;
    try {
      next = VideoPlayerController.file(File(widget.filePath));
      _videoController = next;
      await next.initialize();
      if (!mounted || generation != _generation ||
          !identical(_videoController, next)) {
        await next.dispose();
        return;
      }

      await next.setLooping(true);
      await next.setVolume(0);
      setState(() => _videoInitialized = true);
      await next.play();

      // Scene.toImage() omits TextureLayer pixels; capture FVP's decoded RGBA frame.
      await WidgetsBinding.instance.endOfFrame;
      if (_previewPath == null) {
        String? captured;
        for (var attempt = 0; attempt < 5 && captured == null; attempt++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          if (!mounted || generation != _generation) return;
          captured = await _captureVideoSnapshot(next);
        }
        if (!mounted || generation != _generation) return;
        if (captured != null) {
          setState(() => _previewPath = captured);
          // Keep the alpha-mask visible briefly before revealing the animation.
          await Future<void>.delayed(const Duration(milliseconds: 120));
        }
      }

      if (!mounted || generation != _generation ||
          !identical(_videoController, next)) {
        return;
      }
      setState(() => _videoReady = true);
    } catch (error) {
      debugPrint('Local WEBM sticker renderer failed: $error');
      if (mounted && generation == _generation &&
          identical(_videoController, next)) {
        setState(() {
          _videoFailed = true;
          _videoReady = false;
        });
      }
      await next?.dispose();
      if (identical(_videoController, next)) _videoController = null;
    }
  }

  Future<String?> _captureVideoSnapshot(VideoPlayerController controller) async {
    try {
      final size = controller.value.size;
      final width = size.width.round();
      final height = size.height.round();
      if (width <= 0 || height <= 0 || width * height > 4 * 1024 * 1024) return null;
      final rgba = await controller.snapshot(width: width, height: height);
      if (rgba == null || rgba.length != width * height * 4) return null;
      final completer = Completer<ui.Image>();
      ui.decodeImageFromPixels(rgba, width, height, ui.PixelFormat.rgba8888, completer.complete);
      final image = await completer.future;
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null || data.lengthInBytes == 0) return null;
        final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        return ZenoraStickerPreviewService.saveRenderedPreview(
          sourcePath: widget.filePath, pngBytes: bytes, requireTransparency: true,
        );
      } finally { image.dispose(); }
    } catch (error) {
      debugPrint('FVP WEBM sticker snapshot failed: $error');
      return null;
    }
  }

  Future<void> _onCompositionLoaded(int generation) async {
    if (_compositionLoaded || _compositionCapturePending ||
        !mounted || generation != _generation) {
      return;
    }
    _compositionLoaded = true;
    _compositionCapturePending = true;

    try {
      if (_previewPath == null) {
        final captured = await _captureRenderedFrame(generation);
        if (!mounted || generation != _generation) return;
        if (captured != null) {
          setState(() => _previewPath = captured);
          await Future<void>.delayed(const Duration(milliseconds: 110));
        }
      } else {
        await Future<void>.delayed(const Duration(milliseconds: 70));
      }
    } catch (error) {
      debugPrint('Local Lottie sticker preview capture failed: $error');
    } finally {
      _compositionCapturePending = false;
      if (mounted && generation == _generation) {
        setState(() => _compositionReady = true);
      }
    }
  }

  Future<String?> _captureRenderedFrame(int generation) async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || generation != _generation) return null;

    final renderObject = _captureKey.currentContext?.findRenderObject();
    if (renderObject is! RenderRepaintBoundary ||
        renderObject.debugNeedsPaint ||
        renderObject.size.isEmpty) {
      return null;
    }

    ui.Image? image;
    try {
      image = await renderObject.toImage(pixelRatio: 1);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null || data.lengthInBytes == 0) return null;
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      return ZenoraStickerPreviewService.saveRenderedPreview(
        sourcePath: widget.filePath,
        pngBytes: bytes,
      );
    } catch (error) {
      debugPrint('Sticker renderer frame capture failed: $error');
      return null;
    } finally {
      image?.dispose();
    }
  }

  Widget _buildRaster() {
    return Image.file(
      File(widget.filePath),
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if ((frame == null && !wasSynchronouslyLoaded) ||
            !_rasterPreviewResolved) {
          return StickerAlphaSkeleton(
            previewPath: _previewPath,
            width: widget.width,
            height: widget.height,
          );
        }
        return child;
      },
      errorBuilder: (_, error, stackTrace) {
        debugPrint('Sticker raster rendering failed: $error');
        return _brokenSticker();
      },
    );
  }

  Widget _buildLottie() {
    final extension = _extension;
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Opacity(
            opacity: _compositionReady || _previewPath == null ? 1 : 0.001,
            child: RepaintBoundary(
              key: _captureKey,
              child: Lottie.file(
                File(widget.filePath),
                width: widget.width,
                height: widget.height,
                fit: widget.fit,
                animate: _compositionReady,
                decoder: extension == 'tgs'
                    ? LottieComposition.decodeGZip
                    : null,
                onLoaded: (_) => unawaited(
                  _onCompositionLoaded(_generation),
                ),
              ),
            ),
          ),
          if (!_compositionReady && _previewPath != null)
            Positioned.fill(
              child: StickerAlphaSkeleton(
                previewPath: _previewPath,
                width: widget.width,
                height: widget.height,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildVideo() {
    final controller = _videoController;
    if (_videoFailed) return _brokenSticker();
    if (!_videoInitialized ||
        controller == null ||
        !controller.value.isInitialized) {
      return StickerAlphaSkeleton(
        previewPath: _previewPath,
        width: widget.width,
        height: widget.height,
      );
    }

    final ratio = controller.value.aspectRatio;
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Opacity(
            // A non-zero opacity keeps the texture painted and capturable.
            // RepaintBoundary is inside this parent, so capture retains alpha.
            opacity: _videoReady ? 1 : 0.001,
            child: RepaintBoundary(
              key: _captureKey,
              child: AspectRatio(
                aspectRatio: ratio.isFinite && ratio > 0 ? ratio : 1,
                child: VideoPlayer(controller),
              ),
            ),
          ),
          if (!_videoReady && _previewPath != null)
            Positioned.fill(
              child: StickerAlphaSkeleton(
                previewPath: _previewPath,
                width: widget.width,
                height: widget.height,
              ),
            ),
        ],
      ),
    );
  }

  Widget _brokenSticker() => SizedBox(
        width: widget.width,
        height: widget.height,
        child: const Center(child: Icon(Icons.broken_image_outlined)),
      );

  @override
  void dispose() {
    _generation++;
    final controller = _videoController;
    _videoController = null;
    if (controller != null) unawaited(controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final extension = _extension;
    if (extension == 'webm') return _buildVideo();
    if (extension == 'tgs' || extension == 'json') return _buildLottie();
    if (extension == null) return _brokenSticker();
    return _buildRaster();
  }
}
