import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';

import 'media_preview_cache.dart';

/// A tiny process-wide animation budget shared by chat, GIF and Sticker pickers.
/// Waiting tiles remain on their locally-generated still poster until a slot
/// is available; off-screen tiles release the slot and decoder immediately.
class MediaAnimationCoordinator {
  MediaAnimationCoordinator._();

  static const int maxActiveAnimations = 2;
  static bool _appActive = true;

  static bool get appActive => _appActive;

  static void setAppActive(bool active) {
    if (_appActive == active) return;
    _appActive = active;
    if (!active) {
      final pending = _waiting.values.toList(growable: false);
      _waiting.clear();
      for (final completer in pending) {
        if (!completer.isCompleted) completer.complete(false);
      }
    }
  }
  static final Set<Object> _active = <Object>{};
  static final Map<Object, Completer<bool>> _waiting =
      <Object, Completer<bool>>{};

  static Future<bool> acquire(Object owner) {
    if (!_appActive) return Future<bool>.value(false);
    if (_active.contains(owner)) return Future<bool>.value(true);
    final existing = _waiting[owner];
    if (existing != null) return existing.future;
    if (_active.length < maxActiveAnimations) {
      _active.add(owner);
      return Future<bool>.value(true);
    }
    final completer = Completer<bool>();
    _waiting[owner] = completer;
    return completer.future;
  }

  static void cancel(Object owner) {
    final pending = _waiting.remove(owner);
    if (pending != null && !pending.isCompleted) {
      pending.complete(false);
    }
  }

  static void release(Object owner) {
    if (!_active.remove(owner)) return;
    while (_appActive &&
        _active.length < maxActiveAnimations &&
        _waiting.isNotEmpty) {
      final entry = _waiting.entries.first;
      _waiting.remove(entry.key);
      if (entry.value.isCompleted) continue;
      _active.add(entry.key);
      entry.value.complete(true);
    }
  }

  @visibleForTesting
  static int get activeCount => _active.length;

  @visibleForTesting
  static int get waitingCount => _waiting.length;
}

/// Visibility-aware local preview tile. The source media is downloaded once
/// into an account-scoped device cache; its poster is then generated locally.
class LocalMediaPreviewTile extends StatefulWidget {
  const LocalMediaPreviewTile({
    super.key,
    required this.url,
    required this.mime,
    this.fileName = '',
    this.localFilePath = '',
    this.fit = BoxFit.contain,
    this.animate = false,
    this.borderRadius = 0,
    this.onSourceReady,
  });

  final String url;
  final String mime;
  final String fileName;
  final String localFilePath;
  final BoxFit fit;
  final bool animate;
  final double borderRadius;
  final ValueChanged<String>? onSourceReady;

  @override
  State<LocalMediaPreviewTile> createState() => _LocalMediaPreviewTileState();
}

class _LocalMediaPreviewTileState extends State<LocalMediaPreviewTile>
    with WidgetsBindingObserver {
  LocalPickerMedia? _asset;
  VideoPlayerController? _videoController;
  bool _visible = false;
  bool _loading = false;
  bool _failed = false;
  bool _animationActive = false;
  bool _animationRequestPending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycleState = WidgetsBinding.instance.lifecycleState;
    MediaAnimationCoordinator.setAppActive(
      lifecycleState == null || lifecycleState == AppLifecycleState.resumed,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      MediaAnimationCoordinator.setAppActive(true);
      if (_visible) {
        unawaited(_prepare());
        unawaited(_activateAnimation());
      }
    } else {
      MediaAnimationCoordinator.setAppActive(false);
      _deactivate();
    }
  }

  @override
  void didUpdateWidget(covariant LocalMediaPreviewTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.mime != widget.mime ||
        oldWidget.fileName != widget.fileName ||
        oldWidget.localFilePath != widget.localFilePath) {
      _deactivate();
      _asset = null;
      _failed = false;
      _loading = false;
      if (_visible) unawaited(_prepare());
    }
  }

  void _onVisibilityChanged(VisibilityInfo info) {
    final nextVisible = info.visibleFraction >= 0.45;
    if (nextVisible == _visible) return;
    _visible = nextVisible;
    if (nextVisible) {
      unawaited(_prepare());
      unawaited(_activateAnimation());
    } else {
      _deactivate();
    }
  }

  Future<void> _prepare() async {
    if (_loading || _asset != null || _failed) return;
    _loading = true;
    final asset = await MediaPreviewCache.instance.resolve(
      url: widget.url,
      mime: widget.mime,
      fileName: widget.fileName,
      localFilePath: widget.localFilePath,
    );
    if (!mounted) return;
    _loading = false;
    if (asset == null) {
      setState(() => _failed = true);
      return;
    }
    setState(() => _asset = asset);
    widget.onSourceReady?.call(asset.sourceFile.path);
    if (_visible) unawaited(_activateAnimation());
  }

  Future<void> _activateAnimation() async {
    final asset = _asset;
    if (!widget.animate ||
        !MediaAnimationCoordinator.appActive ||
        !_visible ||
        asset == null ||
        (!asset.isVideo && !asset.isAnimatedImage) ||
        _animationActive ||
        _animationRequestPending) {
      return;
    }

    _animationRequestPending = true;
    final granted = await MediaAnimationCoordinator.acquire(this);
    _animationRequestPending = false;
    if (!mounted ||
        !_visible ||
        !MediaAnimationCoordinator.appActive ||
        !granted) {
      if (granted) MediaAnimationCoordinator.release(this);
      return;
    }
    _animationActive = true;

    if (asset.isVideo) {
      final controller = VideoPlayerController.file(asset.sourceFile);
      _videoController = controller;
      try {
        await controller.initialize().timeout(
          const Duration(seconds: 12),
        );
        if (!mounted ||
            !_visible ||
            !identical(_videoController, controller)) {
          await controller.dispose();
          return;
        }
        await controller.setLooping(true);
        await controller.setVolume(0);
        await controller.play();
      } catch (error) {
        debugPrint('Picker animation playback failed: $error');
        if (identical(_videoController, controller)) {
          _videoController = null;
        }
        _animationActive = false;
        MediaAnimationCoordinator.release(this);
        await controller.dispose();
      }
    }
    if (mounted) setState(() {});
  }

  void _deactivate() {
    MediaAnimationCoordinator.cancel(this);
    if (_animationActive) {
      _animationActive = false;
      MediaAnimationCoordinator.release(this);
    }
    final controller = _videoController;
    _videoController = null;
    if (controller != null) unawaited(controller.dispose());
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    MediaAnimationCoordinator.cancel(this);
    if (_animationActive) {
      _animationActive = false;
      MediaAnimationCoordinator.release(this);
    }
    final controller = _videoController;
    _videoController = null;
    if (controller != null) unawaited(controller.dispose());
    super.dispose();
  }

  Widget _buildMedia() {
    final asset = _asset;
    if (asset == null) {
      // Deliberately no skeleton: an empty tile avoids painting an extra tree.
      return const SizedBox.expand();
    }

    final controller = _videoController;
    if (_animationActive &&
        asset.isVideo &&
        controller != null &&
        controller.value.isInitialized) {
      return FittedBox(
        fit: widget.fit,
        child: SizedBox(
          width: controller.value.size.width,
          height: controller.value.size.height,
          child: VideoPlayer(controller),
        ),
      );
    }

    if (_animationActive && asset.isAnimatedImage) {
      return TickerMode(
        enabled: true,
        child: Image.file(
          asset.sourceFile,
          fit: widget.fit,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => const SizedBox.expand(),
        ),
      );
    }

    return Image.file(
      asset.posterFile,
      fit: widget.fit,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) => const SizedBox.expand(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return VisibilityDetector(
      key: ValueKey<String>(
        'picker-preview:${widget.url}:${widget.fileName}',
      ),
      onVisibilityChanged: _onVisibilityChanged,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: SizedBox.expand(child: _buildMedia()),
      ),
    );
  }
}
