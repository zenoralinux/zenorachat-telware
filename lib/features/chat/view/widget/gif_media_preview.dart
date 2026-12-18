import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:video_player/video_player.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

/// Shared Telegram-style GIF renderer used by both the composer and chat.
/// It only attaches animated image streams / video decoders while the item
/// intersects its nearest scroll viewport and the app is in the foreground.
class GifMediaPreview extends StatefulWidget {
  const GifMediaPreview({
    super.key,
    required this.url,
    required this.mime,
    this.fileName = '',
    this.filePath,
    this.fit = BoxFit.cover,
    this.enableTapToPause = false,
  });

  final String url;
  final String mime;
  final String fileName;
  final String? filePath;
  final BoxFit fit;
  final bool enableTapToPause;

  @override
  State<GifMediaPreview> createState() => _GifMediaPreviewState();
}

class _GifMediaPreviewState extends State<GifMediaPreview>
    with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  ScrollPosition? _scrollPosition;
  bool _visible = true;
  bool _ready = false;
  bool _failed = false;
  bool _paused = false;
  bool _initializing = false;
  bool _visibilityCheckScheduled = false;

  bool get _isVideo {
    final mime = widget.mime.toLowerCase();
    final name = widget.fileName.toLowerCase();
    final url = widget.url.toLowerCase().split('?').first;
    final path = (widget.filePath ?? '').toLowerCase();
    return mime.startsWith('video/') ||
        name.endsWith('.mp4') ||
        url.endsWith('.mp4') ||
        path.endsWith('.mp4');
  }

  bool get _appIsActive {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  bool get _canAnimate => _visible && _appIsActive && !_paused;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bindScrollPosition();
    _scheduleVisibilityCheck();
  }

  @override
  void didUpdateWidget(covariant GifMediaPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    final mediaChanged = oldWidget.url != widget.url ||
        oldWidget.mime != widget.mime ||
        oldWidget.fileName != widget.fileName ||
        oldWidget.filePath != widget.filePath;
    if (mediaChanged) {
      _paused = false;
      _failed = false;
      _ready = false;
      unawaited(_disposeController());
      _scheduleVisibilityCheck();
    }
  }

  void _bindScrollPosition() {
    final next = Scrollable.maybeOf(context)?.position;
    if (identical(next, _scrollPosition)) return;
    _scrollPosition?.removeListener(_scheduleVisibilityCheck);
    _scrollPosition = next;
    _scrollPosition?.addListener(_scheduleVisibilityCheck);
  }

  void _scheduleVisibilityCheck() {
    if (_visibilityCheckScheduled || !mounted) return;
    _visibilityCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibilityCheckScheduled = false;
      if (mounted) _updateVisibility();
    });
  }

  void _updateVisibility() {
    var nextVisible = true;
    final renderObject = context.findRenderObject();
    if (renderObject is RenderBox && renderObject.hasSize) {
      try {
        final viewport = RenderAbstractViewport.of(renderObject);
        if (viewport is RenderBox && viewport.hasSize) {
          final itemTopLeft = renderObject.localToGlobal(
            Offset.zero,
            ancestor: viewport,
          );
          final itemRect = itemTopLeft & renderObject.size;
          final viewportRect = Offset.zero & viewport.size;
          final intersection = itemRect.intersect(viewportRect);
          final itemArea = itemRect.width * itemRect.height;
          final visibleArea = intersection.isEmpty
              ? 0.0
              : intersection.width * intersection.height;
          nextVisible = itemArea <= 0 || visibleArea / itemArea >= .08;
        }
      } catch (_) {
        // If a non-standard viewport is used, keep the media available rather
        // than permanently hiding it.
        nextVisible = true;
      }
    }

    if (nextVisible == _visible) {
      _syncPlayback();
      return;
    }
    setState(() => _visible = nextVisible);
    _syncPlayback();
  }

  void _syncPlayback() {
    if (!_isVideo) return;
    if (_canAnimate) {
      if (_controller == null && !_initializing && !_failed) {
        unawaited(_initialize());
      } else if (_ready && _controller != null) {
        unawaited(_controller!.play());
      }
    } else {
      final controller = _controller;
      if (controller != null) {
        if (!_visible || !_appIsActive) {
          unawaited(_disposeController());
        } else {
          unawaited(controller.pause());
        }
      }
    }
  }

  Future<void> _initialize() async {
    if (_initializing || !_canAnimate || !_isVideo) return;
    _initializing = true;
    VideoPlayerController? next;
    try {
      final localPath = widget.filePath?.trim() ?? '';
      if (localPath.isNotEmpty && await File(localPath).exists()) {
        next = VideoPlayerController.file(File(localPath));
      } else {
        final uri = Uri.tryParse(widget.url);
        if (uri == null || !uri.hasScheme) {
          throw const FormatException('Invalid GIF media URL');
        }
        next = VideoPlayerController.networkUrl(uri);
      }
      _controller = next;
      await next.initialize();
      if (!mounted || !identical(_controller, next) || !_canAnimate) {
        await next.dispose();
        if (identical(_controller, next)) _controller = null;
        return;
      }
      await next.setLooping(true);
      await next.setVolume(0);
      await next.play();
      if (mounted && identical(_controller, next)) {
        setState(() {
          _ready = true;
          _failed = false;
        });
      }
    } catch (error) {
      debugPrint('GIF media initialization failed: $error');
      if (mounted && identical(_controller, next)) {
        setState(() => _failed = true);
      }
      await next?.dispose();
      if (identical(_controller, next)) _controller = null;
    } finally {
      _initializing = false;
      if (mounted && _canAnimate && _isVideo && _controller == null && !_failed) {
        _scheduleVisibilityCheck();
      }
    }
  }

  Future<void> _disposeController() async {
    final current = _controller;
    _controller = null;
    _ready = false;
    if (current != null) await current.dispose();
  }

  void _togglePlayback() {
    if (!widget.enableTapToPause) return;
    setState(() => _paused = !_paused);
    if (_isVideo) {
      final controller = _controller;
      if (controller != null && controller.value.isInitialized) {
        if (_paused) {
          unawaited(controller.pause());
        } else if (_visible && _appIsActive) {
          unawaited(controller.play());
        }
      } else if (!_paused) {
        _syncPlayback();
      }
    }
    // For animated image GIFs, removing and recreating the Image stream pauses
    // it without keeping an off-screen decoder alive. Resume starts its loop.
  }

  Widget _placeholder({bool showPlay = false}) {
    return ColoredBox(
      color: Palette.secondary.withOpacity(.35),
      child: Center(
        child: showPlay
            ? const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 36)
            : _failed
                ? const Icon(Icons.broken_image_outlined, color: Palette.accentText)
                : const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 1.8),
                  ),
      ),
    );
  }

  Widget _buildImage() {
    final localPath = widget.filePath?.trim() ?? '';
    if (localPath.isNotEmpty && File(localPath).existsSync()) {
      return Image.file(
        File(localPath),
        fit: widget.fit,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => _placeholder(),
      );
    }
    return Image.network(
      widget.url,
      fit: widget.fit,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return _placeholder();
      },
      errorBuilder: (_, __, ___) => _placeholder(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _scheduleVisibilityCheck();
      _syncPlayback();
    } else if (_isVideo) {
      unawaited(_disposeController());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scrollPosition?.removeListener(_scheduleVisibilityCheck);
    _scrollPosition = null;
    unawaited(_disposeController());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.url.isEmpty && (widget.filePath ?? '').isEmpty) {
      return _placeholder();
    }

    Widget media;
    if (!_visible || !_appIsActive) {
      media = _placeholder();
    } else if (_paused) {
      media = _placeholder(showPlay: true);
    } else if (_isVideo) {
      final controller = _controller;
      media = !_ready || controller == null || !controller.value.isInitialized
          ? _placeholder()
          : FittedBox(
              fit: widget.fit,
              child: SizedBox(
                width: controller.value.size.width,
                height: controller.value.size.height,
                child: VideoPlayer(controller),
              ),
            );
    } else {
      media = _buildImage();
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.enableTapToPause ? _togglePlayback : null,
      child: Stack(
        fit: StackFit.expand,
        children: [
          media,
          if (_paused && widget.enableTapToPause)
            Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(.48),
                  shape: BoxShape.circle,
                ),
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 30),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
