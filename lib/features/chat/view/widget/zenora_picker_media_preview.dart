import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:fvp/mdk.dart';
import 'package:path_provider/path_provider.dart';
import 'package:telware_cross_platform/core/services/zenora_animated_media_playback_manager.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/core/services/zenora_media_poster_scheduler.dart';
import 'package:video_player/video_player.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import 'package:visibility_detector/visibility_detector.dart';

/// Local low-resolution renderer used only by GIF and Sticker picker surfaces.
/// FVP's per-player texture size is limited without changing its global config,
/// so chat video messages and the media viewer retain their original quality.
class ZenoraPickerVideoPreview extends StatefulWidget {
  const ZenoraPickerVideoPreview({
    super.key,
    required this.url,
    required this.cacheKey,
    this.filePath,
    this.previewUrl,
    this.downloadUrl,
    this.fileName = '',
    this.uploadId = 0,
    this.isActive = true,
    this.playbackEnabled = true,
    this.fit = BoxFit.contain,
    this.maxTexturePixels = 224,
    this.priority = 20,
    this.placeholder,
    this.showPreviewWhileLoading = true,
  });

  final String url;
  final String cacheKey;
  final String? filePath;
  final String? previewUrl;
  final String? downloadUrl;
  final String fileName;
  final int uploadId;
  final bool isActive;
  final bool playbackEnabled;
  final BoxFit fit;
  final int? maxTexturePixels;
  final int priority;
  final Widget? placeholder;
  final bool showPreviewWhileLoading;

  @override
  State<ZenoraPickerVideoPreview> createState() =>
      _ZenoraPickerVideoPreviewState();
}

class _ZenoraPickerVideoPreviewState extends State<ZenoraPickerVideoPreview>
    with WidgetsBindingObserver {
  Player? _player;
  VideoPlayerController? _fallbackController;
  ui.Size? _sourceSize;
  File? _posterFile;
  bool _visible = false;
  bool _appActive = true;
  bool _ready = false;
  bool _starting = false;
  bool _releasing = false;
  bool _hasLease = false;
  bool _failed = false;
  bool _releaseAfterStart = false;
  bool _nativeOperationPending = false;
  bool _stopRequested = false;
  int _generation = 0;
  int _resumePositionMs = 0;
  Timer? _retryTimer;
  int _retryAttempt = 0;
  static const int _maxAutomaticRetries = 3;
  late final Key _visibilityKey = UniqueKey();

  ZenoraAnimatedMediaPlaybackManager get _manager =>
      ZenoraAnimatedMediaPlaybackManager.instance;

  bool get _canShowPoster =>
      mounted && widget.isActive && _visible && _appActive;

  bool get _canPlay =>
      _canShowPoster && widget.playbackEnabled && !_failed;

  void _cancelRetry({bool resetAttempts = false}) {
    _retryTimer?.cancel();
    _retryTimer = null;
    if (resetAttempts) _retryAttempt = 0;
  }

  void _markFailed(int generation, Object error) {
    if (!mounted || generation != _generation) return;
    debugPrint('Zenora picker video preview failed: $error');
    setState(() => _failed = true);
    _scheduleRetry(generation);
  }

  void _scheduleRetry(int generation) {
    if (_retryAttempt >= _maxAutomaticRetries ||
        !_canShowPoster ||
        !widget.playbackEnabled) {
      return;
    }
    _retryTimer?.cancel();
    final delay = Duration(milliseconds: 800 * (1 << _retryAttempt));
    _retryAttempt++;
    _retryTimer = Timer(delay, () => _retryPlayback(generation));
  }

  void _retryPlayback(int generation) {
    _retryTimer = null;
    if (!mounted ||
        generation != _generation ||
        !_canShowPoster ||
        !widget.playbackEnabled) {
      return;
    }
    // FVP prepare/texture calls must finish before a replacement player is
    // created. Keep the failure marker until native cleanup has completed.
    if (_starting || _nativeOperationPending || _releasing) {
      _retryTimer = Timer(
        const Duration(milliseconds: 500),
        () => _retryPlayback(generation),
      );
      return;
    }
    setState(() => _failed = false);
    _syncPlayback();
  }

  String get _source {
    final local = (widget.filePath ?? '').trim();
    if (local.isNotEmpty && File(local).existsSync()) return local;
    final raw = widget.url.trim();
    if (raw.isEmpty) return '';
    if (Uri.tryParse(raw)?.hasScheme == true) return raw;
    return ZenoraApiClient.instance.resolvePublicUrl(raw);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _appActive = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    unawaited(_restorePoster());
  }

  @override
  void didUpdateWidget(covariant ZenoraPickerVideoPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sourceChanged = oldWidget.url != widget.url ||
        oldWidget.filePath != widget.filePath ||
        oldWidget.downloadUrl != widget.downloadUrl ||
        oldWidget.fileName != widget.fileName ||
        oldWidget.uploadId != widget.uploadId ||
        oldWidget.cacheKey != widget.cacheKey ||
        oldWidget.maxTexturePixels != widget.maxTexturePixels;
    if (sourceChanged) {
      _cancelRetry(resetAttempts: true);
      _generation++;
      _failed = false;
      _ready = false;
      _sourceSize = null;
      _posterFile = null;
      _resumePositionMs = 0;
      unawaited(_releasePlayer(savePoster: false));
      unawaited(_restorePoster());
    }
    final reactivated =
        (!oldWidget.isActive && widget.isActive) ||
        (!oldWidget.playbackEnabled && widget.playbackEnabled);
    if (reactivated) {
      _cancelRetry(resetAttempts: true);
      _failed = false;
    }
    if (sourceChanged ||
        oldWidget.isActive != widget.isActive ||
        oldWidget.playbackEnabled != widget.playbackEnabled) {
      _syncPlayback();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appActive = state == AppLifecycleState.resumed;
    if (_appActive && _visible && _failed) {
      _cancelRetry(resetAttempts: true);
      setState(() => _failed = false);
    }
    _syncPlayback();
  }

  String _stableHash(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash.toRadixString(16);
  }

  Future<File> _posterCacheFile() async {
    final support = await getApplicationSupportDirectory();
    final directory = Directory(support.path + '/zenora-picker-frames');
    await directory.create(recursive: true);
    final identity = widget.cacheKey +
        '|' +
        _source +
        '|' +
        (widget.maxTexturePixels?.toString() ?? 'source') +
        '|frame-v1';
    return File(directory.path + '/frame_' + _stableHash(identity) + '.png');
  }

  Future<void> _restorePoster() async {
    if (!widget.showPreviewWhileLoading) return;
    try {
      final file = await _posterCacheFile();
      if (!mounted || !await file.exists() || await file.length() <= 0) {
        return;
      }
      if (mounted) setState(() => _posterFile = file);
    } catch (error) {
      debugPrint('Zenora picker poster cache lookup failed: $error');
    }
  }

  ({int width, int height}) _targetSize(ui.Size sourceSize) {
    final sourceWidth = sourceSize.width.round().clamp(1, 100000).toInt();
    final sourceHeight = sourceSize.height.round().clamp(1, 100000).toInt();
    final maxPixels = widget.maxTexturePixels;
    if (maxPixels == null || maxPixels <= 0) {
      return (width: sourceWidth, height: sourceHeight);
    }
    final sourceMax = sourceWidth > sourceHeight ? sourceWidth : sourceHeight;
    final scale = (maxPixels / sourceMax).clamp(0.01, 1.0);
    return (
      width: (sourceWidth * scale).round().clamp(1, maxPixels).toInt(),
      height: (sourceHeight * scale).round().clamp(1, maxPixels).toInt(),
    );
  }

  bool get _hasProtectedDownloadUrl {
    final value = (widget.downloadUrl ?? '').trim();
    final uri = Uri.tryParse(value);
    return uri != null && uri.path.endsWith('/api/media_download.php');
  }

  String get _protectedCacheKey =>
      widget.uploadId > 0 ? 'gif-' + widget.uploadId.toString() : widget.cacheKey;

  Future<String> _resolvePlaybackSource(String fallback, int generation) async {
    final local = (widget.filePath ?? '').trim();
    if (local.isNotEmpty && await File(local).exists()) return local;
    if (!_hasProtectedDownloadUrl) return fallback;

    final protectedUrl = widget.downloadUrl!.trim();
    final cached = await ZenoraApiClient.instance.cachedProtectedMediaPath(
      url: protectedUrl,
      cacheKey: _protectedCacheKey,
      fileName: widget.fileName,
    );
    if (cached != null && await File(cached).exists()) return cached;
    if (!mounted || generation != _generation || !_canPlay || !_hasLease) {
      throw StateError('Picker media is no longer visible.');
    }
    final path = await ZenoraMediaDownloadScheduler.instance.scheduleStickerDownload(
      cacheKey: _protectedCacheKey,
      shouldStart: () =>
          mounted && generation == _generation && _canPlay && _hasLease,
      download: () => ZenoraMediaTransferManager.instance.download(
        url: protectedUrl,
        fileName: widget.fileName,
        cacheKey: _protectedCacheKey,
      ),
    );
    if (path == null || !await File(path).exists()) {
      throw StateError('Protected GIF download did not complete.');
    }
    return path;
  }

  Future<void> _ensurePoster({String? sourceOverride}) async {
    if (!widget.showPreviewWhileLoading) return;
    if (_posterFile != null && await _posterFile!.exists()) return;
    if ((widget.previewUrl ?? '').trim().isNotEmpty) return;
    if (_hasProtectedDownloadUrl &&
        sourceOverride == null &&
        !((widget.filePath ?? '').trim().isNotEmpty &&
            File(widget.filePath!.trim()).existsSync())) {
      return;
    }
    final source = sourceOverride ?? _source;
    if (source.isEmpty || !_canShowPoster) return;
    try {
      final file = await _posterCacheFile();
      if (await file.exists() && await file.length() > 0) {
        if (mounted) setState(() => _posterFile = file);
        return;
      }
      final generation = _generation;
      final maxPixels = widget.maxTexturePixels ?? 512;
      final savedPath = await ZenoraMediaPosterScheduler.instance.schedulePoster(
        cacheKey: file.path,
        shouldStart: () =>
            mounted &&
            generation == _generation &&
            _canShowPoster &&
            !_hasProtectedDownloadUrl,
        generate: () async {
          final bytes = await VideoThumbnail.thumbnailData(
            video: source,
            imageFormat: ImageFormat.PNG,
            maxWidth: maxPixels,
            maxHeight: maxPixels,
            timeMs: 0,
            quality: 72,
          ).timeout(const Duration(seconds: 12));
          if (bytes == null || bytes.isEmpty) return null;
          final temporary = File(
            file.path + '.' + DateTime.now().microsecondsSinceEpoch.toString() + '.part',
          );
          await temporary.writeAsBytes(bytes, flush: true);
          if (await file.exists()) await file.delete();
          return (await temporary.rename(file.path)).path;
        },
      );
      if (savedPath == null || !mounted || generation != _generation || !_canShowPoster) return;
      final saved = File(savedPath);
      if (await saved.exists() && await saved.length() > 0) {
        setState(() => _posterFile = saved);
      }
    } catch (error) {
      debugPrint('Zenora picker thumbnail extraction skipped: $error');
    }
  }

  void _onPreempt() {
    _generation++;
    _stopRequested = true;
    if (_starting || _nativeOperationPending) {
      _releaseAfterStart = true;
    } else {
      unawaited(_releasePlayer(savePoster: true));
    }
  }

  void _syncPlayback() {
    if (_canShowPoster) {
      if (!widget.playbackEnabled) {
        _cancelRetry();
        _stopRequested = true;
        _manager.cancelVideoDecoder(this);
        if (_starting || _nativeOperationPending) {
          _releaseAfterStart = true;
        } else {
          unawaited(_releasePlayer(savePoster: false));
        }
        unawaited(_ensurePoster());
        return;
      }
      _stopRequested = false;
      _startPlayback();
    } else {
      _cancelRetry();
      _generation++;
      _stopRequested = true;
      _manager.cancelVideoDecoder(this);
      if (_starting || _nativeOperationPending) {
        _releaseAfterStart = true;
      } else {
        unawaited(_releasePlayer(savePoster: true));
      }
    }
  }

  bool _isCurrent(int generation, Player player) =>
      mounted &&
      generation == _generation &&
      identical(_player, player) &&
      _canPlay &&
      !_stopRequested;

  void _disposeAfterPending<T>(Player player, Future<T> pending) {
    pending.then<void>(
      (_) {
        if (!identical(_player, player)) return;
        _nativeOperationPending = false;
        if (_starting) {
          _releaseAfterStart = true;
        } else {
          unawaited(_disposeFvpPlayer(player, savePoster: false));
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!identical(_player, player)) return;
        _nativeOperationPending = false;
        if (_starting) {
          _releaseAfterStart = true;
        } else {
          unawaited(_disposeFvpPlayer(player, savePoster: false));
        }
      },
    );
  }

  Future<void> _startPlayback() async {
    if (_starting || _releasing || _player != null ||
        _fallbackController != null || !_canPlay) return;

    _starting = true;
    _releaseAfterStart = false;
    final generation = ++_generation;
    Player? next;
    try {
      final granted = await _manager.acquireVideoDecoder(
        this,
        priority: widget.priority,
        onPreempt: _onPreempt,
      );
      if (!granted) return;
      _hasLease = true;
      if (!mounted || generation != _generation || !_canPlay) {
        _releaseLease();
        return;
      }

      final source = _source;
      if (source.isEmpty) throw const FormatException('Empty media source');
      final playbackSource = await _resolvePlaybackSource(source, generation);
      if (!mounted || generation != _generation || !_canPlay || !_hasLease) return;
      if (playbackSource != source || File(playbackSource).existsSync()) {
        unawaited(_ensurePoster(sourceOverride: playbackSource));
      }

      if (Platform.isAndroid) {
        next = Player();
        _player = next;
        next.mute = true;
        next.loop = -1;
        next.media = File(playbackSource).existsSync()
            ? Uri.file(playbackSource).toString()
            : playbackSource;

        final prepareFuture = next.prepare();
        _nativeOperationPending = true;
        int result;
        try {
          result = await prepareFuture.timeout(const Duration(seconds: 45));
          _nativeOperationPending = false;
        } on TimeoutException {
          _markFailed(generation, TimeoutException('FVP prepare timed out.'));
          _disposeAfterPending(next, prepareFuture);
          return;
        }
        if (!_isCurrent(generation, next)) {
          _resumePositionMs = next.position;
          await _disposeFvpPlayer(next, savePoster: false);
          return;
        }
        if (result < 0) {
          throw StateError('Picker video could not be prepared.');
        }

        final textureSizeFuture = next.textureSize;
        _nativeOperationPending = true;
        ui.Size? sourceSize;
        try {
          sourceSize = await textureSizeFuture.timeout(const Duration(seconds: 15));
          _nativeOperationPending = false;
        } on TimeoutException {
          _markFailed(generation, TimeoutException('FVP texture size timed out.'));
          _disposeAfterPending(next, textureSizeFuture);
          return;
        }
        if (!_isCurrent(generation, next)) {
          _resumePositionMs = next.position;
          await _disposeFvpPlayer(next, savePoster: false);
          return;
        }
        if (sourceSize == null ||
            sourceSize.width <= 0 || sourceSize.height <= 0) {
          throw StateError('Picker video could not be prepared.');
        }
        _sourceSize = sourceSize;

        final target = _targetSize(sourceSize);
        final textureFuture = widget.maxTexturePixels == null
            ? next.updateTexture()
            : next.updateTexture(width: target.width, height: target.height, fit: true);
        _nativeOperationPending = true;
        final textureId = await textureFuture;
        _nativeOperationPending = false;
        if (!_isCurrent(generation, next)) {
          _resumePositionMs = next.position;
          await _disposeFvpPlayer(next, savePoster: false);
          return;
        }
        if (textureId < 0) throw StateError('Picker video texture could not be created.');

        if (_resumePositionMs > 0) {
          final seekFuture = next.seek(position: _resumePositionMs);
          _nativeOperationPending = true;
          await seekFuture;
          _nativeOperationPending = false;
        }
        if (!_isCurrent(generation, next)) {
          _resumePositionMs = next.position;
          await _disposeFvpPlayer(next, savePoster: false);
          return;
        }

        next.state = PlaybackState.playing;
        if (mounted && _isCurrent(generation, next)) {
          _cancelRetry(resetAttempts: true);
          setState(() {
            _ready = true;
            _failed = false;
          });
        }
        unawaited(_savePoster(next, target.width, target.height));
      } else {
        await _startFallbackPlayer(playbackSource, generation);
      }
    } catch (error) {
      _nativeOperationPending = false;
      _markFailed(generation, error);
      if (next != null) {
        await _disposeFvpPlayer(next, savePoster: false);
        if (_canShowPoster &&
            (widget.previewUrl ?? '').trim().isEmpty &&
            !_hasProtectedDownloadUrl) {
          unawaited(_ensurePoster());
        }
      } else {
        _releaseAfterStart = true;
      }
    } finally {
      _starting = false;
      if (_releaseAfterStart && !_nativeOperationPending) {
        _releaseAfterStart = false;
        final stalePlayer = _player;
        if (stalePlayer != null) {
          await _disposeFvpPlayer(stalePlayer, savePoster: mounted);
        } else if (_fallbackController != null) {
          await _releasePlayer(savePoster: false);
        } else {
          _releaseLease();
        }
      }
      if (_player == null && _fallbackController == null) _releaseLease();
      if (mounted && _canPlay && !_releasing && _player == null &&
          _fallbackController == null && !_failed) {
        _stopRequested = false;
        _startPlayback();
      }
    }
  }

  Future<void> _startFallbackPlayer(String source, int generation) async {
    final uri = Uri.tryParse(source);
    final controller = source.startsWith('/') && File(source).existsSync()
        ? VideoPlayerController.file(File(source))
        : VideoPlayerController.networkUrl(
            uri ?? (throw const FormatException('Invalid media URL')),
          );
    _fallbackController = controller;
    await controller.initialize().timeout(const Duration(seconds: 45));
    if (!mounted || generation != _generation || !_canPlay) {
      _resumePositionMs = controller.value.position.inMilliseconds;
      await controller.dispose();
      if (identical(_fallbackController, controller)) {
        _fallbackController = null;
      }
      _releaseLease();
      return;
    }
    await controller.setLooping(true);
    await controller.setVolume(0);
    if (_resumePositionMs > 0) {
      await controller.seekTo(Duration(milliseconds: _resumePositionMs));
    }
    await controller.play();
    _sourceSize = ui.Size(
      controller.value.size.width,
      controller.value.size.height,
    );
    if (mounted) setState(() => _ready = true);
  }

  Future<void> _savePoster(Player player, int width, int height) async {
    if (!widget.showPreviewWhileLoading) return;
    try {
      if (player.textureId.value == null) return;
      final bytes = await player.snapshot(width: width, height: height);
      if (bytes == null || bytes.length < width * height * 4) return;
      final completer = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        bytes,
        width,
        height,
        ui.PixelFormat.rgba8888,
        completer.complete,
      );
      final image = await completer.future;
      try {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        if (png == null || png.lengthInBytes == 0) return;
        final destination = await _posterCacheFile();
        final temporary = File(
          destination.path + '.' +
              DateTime.now().microsecondsSinceEpoch.toString() + '.part',
        );
        await temporary.writeAsBytes(
          png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
          flush: true,
        );
        if (await destination.exists()) await destination.delete();
        final saved = await temporary.rename(destination.path);
        if (mounted) setState(() => _posterFile = saved);
      } finally {
        image.dispose();
      }
    } catch (error) {
      debugPrint('Zenora picker frame cache skipped: $error');
    }
  }

  Future<void> _disposeFvpPlayer(
    Player player, {
    required bool savePoster,
  }) async {
    if (_nativeOperationPending) {
      _releaseAfterStart = true;
      return;
    }
    if (!identical(_player, player)) return;
    _player = null;
    _ready = false;
    _resumePositionMs = player.position;
    if (savePoster && _sourceSize != null && player.textureId.value != null) {
      final target = _targetSize(_sourceSize!);
      await _savePoster(player, target.width, target.height);
    }
    try {
      player.state = PlaybackState.paused;
      // FVP 0.32.1 exposes dispose as async-void. Keep the lease until the
      // native texture has had time to be released before granting the next.
      player.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 140));
    } catch (error) {
      debugPrint('Zenora picker player disposal skipped: $error');
    }
    _sourceSize = null;
    _releaseLease();
    if (mounted) setState(() {});
    if (mounted &&
        _canPlay &&
        !_failed &&
        !_starting &&
        !_releasing &&
        _player == null &&
        _fallbackController == null) {
      _startPlayback();
    }
  }

  Future<void> _releasePlayer({required bool savePoster}) async {
    if (_releasing) return;
    if (_starting || _nativeOperationPending) {
      _releaseAfterStart = true;
      return;
    }
    _releasing = true;
    try {
      final player = _player;
      if (player != null) {
        await _disposeFvpPlayer(player, savePoster: savePoster);
      }
      final fallback = _fallbackController;
      _fallbackController = null;
      if (fallback != null) {
        try {
          _resumePositionMs = fallback.value.position.inMilliseconds;
          await fallback.pause();
          await fallback.dispose();
        } catch (_) {}
        _ready = false;
        _releaseLease();
        if (mounted) setState(() {});
      } else if (player == null) {
        _releaseLease();
      }
    } finally {
      _releasing = false;
      if (mounted && _canPlay && !_starting &&
          _player == null && _fallbackController == null && !_failed) {
        _stopRequested = false;
        _startPlayback();
      }
    }
  }

  void _releaseLease() {
    if (!_hasLease) {
      _manager.cancelVideoDecoder(this);
      return;
    }
    _hasLease = false;
    _manager.releaseVideoDecoder(this);
  }

  Widget _buildPlaceholder() =>
      widget.showPreviewWhileLoading
          ? (widget.placeholder ?? const SizedBox.expand())
          : const SizedBox.expand();

  Widget _buildPoster() {
    if (!widget.showPreviewWhileLoading) return const SizedBox.expand();
    final poster = _posterFile;
    if (poster != null && poster.existsSync()) {
      return Image.file(
        poster,
        fit: widget.fit,
        filterQuality: FilterQuality.low,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _buildExternalPreview(),
      );
    }
    return _buildExternalPreview();
  }

  Widget _buildExternalPreview() {
    if (!widget.showPreviewWhileLoading) return const SizedBox.expand();
    final preview = (widget.previewUrl ?? '').trim();
    if (preview.isEmpty) return _buildPlaceholder();
    return TickerMode(
      enabled: false,
      child: Image.network(
        preview,
        fit: widget.fit,
        cacheWidth: widget.maxTexturePixels,
        filterQuality: FilterQuality.low,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _buildPlaceholder(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    final fallback = _fallbackController;
    Widget media;
    if (!widget.playbackEnabled || !widget.isActive) {
      // Poster-only pack navigation icons may still show their static preview;
      // regular sticker tiles use showPreviewWhileLoading=false and stay blank.
      media = _buildPoster();
    } else if (_ready && player != null &&
        player.textureId.value != null && _sourceSize != null) {
      final size = _sourceSize!;
      media = FittedBox(
        fit: widget.fit,
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: ValueListenableBuilder<int?>(
            valueListenable: player.textureId,
            builder: (context, textureId, _) => textureId == null
                ? _buildPoster()
                : Texture(
                    textureId: textureId,
                    filterQuality: widget.maxTexturePixels == null
                        ? FilterQuality.medium
                        : FilterQuality.low,
                  ),
          ),
        ),
      );
    } else if (_failed && _canShowPoster) {
      // A tiny terminal failure marker is not a skeleton or loading shimmer.
      media = Semantics(
        label: 'Animation could not be loaded',
        child: Center(
          child: DecoratedBox(
            decoration: const BoxDecoration(
              color: Color(0x55000000),
              shape: BoxShape.circle,
            ),
            child: const Padding(
              padding: EdgeInsets.all(3),
              child: Icon(
                Icons.refresh_rounded,
                size: 14,
                color: Colors.white70,
              ),
            ),
          ),
        ),
      );
    } else if (_ready && fallback != null && fallback.value.isInitialized) {
      media = FittedBox(
        fit: widget.fit,
        child: SizedBox(
          width: fallback.value.size.width,
          height: fallback.value.size.height,
          child: VideoPlayer(fallback),
        ),
      );
    } else {
      media = _buildPoster();
    }

    return VisibilityDetector(
      key: _visibilityKey,
      onVisibilityChanged: (info) {
        // Hysteresis avoids rapidly starting/stopping players at the viewport edge.
        final nextVisible = _visible
            ? info.visibleFraction >= .02
            : info.visibleFraction >= .12;
        if (nextVisible == _visible) return;
        _visible = nextVisible;
        if (nextVisible) {
          _cancelRetry(resetAttempts: true);
          _failed = false;
        } else {
          _cancelRetry();
        }
        _syncPlayback();
      },
      child: media,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelRetry();
    _generation++;
    _stopRequested = true;
    _manager.cancelVideoDecoder(this);
    // Never dispose a platform player while prepare/texture work is pending.
    // The in-flight start routine owns cleanup after its generation check.
    if (_starting || _nativeOperationPending) {
      _releaseAfterStart = true;
    } else {
      unawaited(_releasePlayer(savePoster: true));
    }
    super.dispose();
  }
}

/// Visibility-aware, low-resolution image/GIF/WebP renderer for picker tiles.
/// Animated frames run while their tile is visible and pause when it leaves
/// the viewport; there is no fixed global animation lease budget.
class ZenoraPickerImagePreview extends StatefulWidget {
  const ZenoraPickerImagePreview({
    super.key,
    required this.url,
    required this.cacheKey,
    this.filePath,
    this.previewUrl,
    this.downloadUrl,
    this.fileName = '',
    this.uploadId = 0,
    this.isActive = true,
    this.playbackEnabled = true,
    this.isAnimated = false,
    this.maxPixelDimension = 224,
    this.fit = BoxFit.contain,
    this.placeholder,
    this.showPreviewWhileLoading = true,
  });

  final String url;
  final String cacheKey;
  final String? filePath;
  final String? previewUrl;
  final String? downloadUrl;
  final String fileName;
  final int uploadId;
  final bool isActive;
  final bool playbackEnabled;
  final bool isAnimated;
  final int maxPixelDimension;
  final BoxFit fit;
  final Widget? placeholder;
  final bool showPreviewWhileLoading;

  @override
  State<ZenoraPickerImagePreview> createState() =>
      _ZenoraPickerImagePreviewState();
}

class _ZenoraPickerImagePreviewState extends State<ZenoraPickerImagePreview> {
  bool _visible = false;
  bool _hasLease = false;
  bool _requesting = false;
  bool _resolvingFile = false;
  String? _resolvedPath;
  int _fileGeneration = 0;
  Timer? _protectedRetryTimer;
  int _protectedRetryAttempt = 0;
  static const int _maxProtectedRetries = 3;
  late final Key _visibilityKey = UniqueKey();

  ZenoraAnimatedMediaPlaybackManager get _manager =>
      ZenoraAnimatedMediaPlaybackManager.instance;

  bool get _hasProtectedDownloadUrl {
    final value = (widget.downloadUrl ?? '').trim();
    final uri = Uri.tryParse(value);
    return uri != null && uri.path.endsWith('/api/media_download.php');
  }

  String get _protectedCacheKey =>
      widget.uploadId > 0 ? 'gif-' + widget.uploadId.toString() : widget.cacheKey;

  void _cancelProtectedRetry({bool resetAttempts = false}) {
    _protectedRetryTimer?.cancel();
    _protectedRetryTimer = null;
    if (resetAttempts) _protectedRetryAttempt = 0;
  }

  void _scheduleProtectedRetry() {
    if (!_visible ||
        !widget.isActive ||
        !_hasLease ||
        _protectedRetryAttempt >= _maxProtectedRetries) {
      return;
    }
    final delay = Duration(milliseconds: 800 * (1 << _protectedRetryAttempt));
    _protectedRetryAttempt++;
    _protectedRetryTimer?.cancel();
    _protectedRetryTimer = Timer(delay, () {
      _protectedRetryTimer = null;
      if (mounted && _visible && widget.isActive && _hasLease) {
        unawaited(_resolveProtectedFile());
      }
    });
  }

  Future<void> _resolveProtectedFile() async {
    if (!_hasProtectedDownloadUrl || _resolvingFile) return;
    final current = _resolvedPath ?? widget.filePath;
    if (current != null && current.trim().isNotEmpty &&
        await File(current.trim()).exists()) {
      _cancelProtectedRetry(resetAttempts: true);
      _resolvedPath = current.trim();
      return;
    }
    _resolvingFile = true;
    final generation = ++_fileGeneration;
    try {
      final protectedUrl = widget.downloadUrl!.trim();
      final cached = await ZenoraApiClient.instance.cachedProtectedMediaPath(
        url: protectedUrl,
        cacheKey: _protectedCacheKey,
        fileName: widget.fileName,
      );
      String? path = cached;
      if (path == null || !await File(path).exists()) {
        path = await ZenoraMediaDownloadScheduler.instance.scheduleStickerDownload(
          cacheKey: _protectedCacheKey,
          shouldStart: () =>
              mounted && generation == _fileGeneration && widget.isActive &&
              _visible && _hasLease,
          download: () => ZenoraMediaTransferManager.instance.download(
            url: protectedUrl,
            fileName: widget.fileName,
            cacheKey: _protectedCacheKey,
          ),
        );
      }
      if (path == null || !await File(path).exists()) {
        throw StateError('Protected picker image download did not complete.');
      }
      if (generation == _fileGeneration) {
        _cancelProtectedRetry(resetAttempts: true);
        _resolvedPath = path;
        if (mounted) setState(() {});
      }
    } catch (error) {
      debugPrint('Zenora picker protected image restore failed: $error');
      _scheduleProtectedRetry();
    } finally {
      if (generation == _fileGeneration) _resolvingFile = false;
    }
  }

  void _syncAnimation() {
    if (!widget.isAnimated || !widget.playbackEnabled ||
        !widget.isActive || !_visible) {
      _cancelProtectedRetry();
      _manager.cancelImageAnimation(this);
      if (_hasLease) {
        _hasLease = false;
        _manager.releaseImageAnimation(this);
      }
      if (mounted) setState(() {});
      return;
    }
    if (_hasLease || _requesting) return;
    _requesting = true;
    if (mounted) setState(() {});
    unawaited(_manager.acquireImageAnimation(
      this,
      priority: 20,
      onPreempt: () {
        _hasLease = false;
        _requesting = false;
        _manager.releaseImageAnimation(this);
        if (mounted) setState(() {});
        Future<void>.delayed(const Duration(milliseconds: 40), _syncAnimation);
      },
    ).then((granted) {
      _requesting = false;
      if (!mounted || !widget.isActive || !_visible ||
          !widget.isAnimated || !widget.playbackEnabled) {
        if (granted) _manager.releaseImageAnimation(this);
        return;
      }
      setState(() => _hasLease = granted);
      if (granted) {
        setState(() => _hasLease = true);
        unawaited(_resolveProtectedFile());
      } else {
        // A visibility transition may have cancelled the queued lease just
        // before this tile became visible again.
        _syncAnimation();
      }
    }));
  }

  Widget _placeholder() =>
      widget.placeholder ?? const SizedBox.expand();

  Widget _networkImage(String source, {required bool protected}) {
    final target = widget.maxPixelDimension.clamp(64, 1024).toInt();
    return Image.network(
      source,
      fit: widget.fit,
      cacheWidth: target,
      cacheHeight: target,
      filterQuality: FilterQuality.low,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (frame == null && !wasSynchronouslyLoaded) return _placeholder();
        return child;
      },
      errorBuilder: (_, __, ___) {
        final original = widget.url.trim();
        if (!protected && original.isNotEmpty && original != source) {
          return Image.network(
            original,
            fit: widget.fit,
            cacheWidth: target,
            cacheHeight: target,
            filterQuality: FilterQuality.low,
            gaplessPlayback: true,
            frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
              if (frame == null && !wasSynchronouslyLoaded) return _placeholder();
              return child;
            },
            errorBuilder: (_, __, ___) => _placeholder(),
          );
        }
        return _placeholder();
      },
    );
  }

  Widget _buildImage() {
    if (!widget.isActive || !_visible) return _placeholder();
    final local = (_resolvedPath ?? widget.filePath ?? '').trim();
    if (local.isNotEmpty && File(local).existsSync()) {
      final target = widget.maxPixelDimension.clamp(64, 1024).toInt();
      return Image.file(
        File(local),
        fit: widget.fit,
        cacheWidth: target,
        cacheHeight: target,
        filterQuality: FilterQuality.low,
        gaplessPlayback: true,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (frame == null && !wasSynchronouslyLoaded) return _placeholder();
          return child;
        },
        errorBuilder: (_, __, ___) => _placeholder(),
      );
    }
    final protected = _hasProtectedDownloadUrl;
    final preview = (widget.previewUrl ?? '').trim();
    if (protected) {
      if (!widget.showPreviewWhileLoading ||
          preview.isEmpty ||
          preview == widget.url.trim()) {
        return _placeholder();
      }
      return TickerMode(
        enabled: false,
        child: _networkImage(preview, protected: true),
      );
    }
    final source = widget.showPreviewWhileLoading && preview.isNotEmpty
        ? preview
        : widget.url.trim();
    if (source.isEmpty) return _placeholder();
    return _networkImage(source, protected: false);
  }

  @override
  Widget build(BuildContext context) {
    return VisibilityDetector(
      key: _visibilityKey,
      onVisibilityChanged: (info) {
        final next = _visible
            ? info.visibleFraction >= .02
            : info.visibleFraction >= .12;
        if (next == _visible) return;
        _visible = next;
        if (next) {
          _cancelProtectedRetry(resetAttempts: true);
        } else {
          _cancelProtectedRetry();
        }
        _syncAnimation();
      },
      child: TickerMode(
        enabled: !widget.isAnimated ||
            (widget.playbackEnabled && widget.isActive && _visible && _hasLease),
        child: _buildImage(),
      ),
    );
  }

  @override
  void didUpdateWidget(covariant ZenoraPickerImagePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sourceChanged = oldWidget.url != widget.url ||
        oldWidget.filePath != widget.filePath ||
        oldWidget.downloadUrl != widget.downloadUrl ||
        oldWidget.previewUrl != widget.previewUrl ||
        oldWidget.fileName != widget.fileName ||
        oldWidget.uploadId != widget.uploadId;
    if (sourceChanged) {
      _cancelProtectedRetry(resetAttempts: true);
      _fileGeneration++;
      _resolvedPath = null;
      _resolvingFile = false;
    }
    if (sourceChanged ||
        oldWidget.isActive != widget.isActive ||
        oldWidget.playbackEnabled != widget.playbackEnabled ||
        oldWidget.isAnimated != widget.isAnimated) {
      _syncAnimation();
      if (_hasLease && widget.isActive && _visible) {
        unawaited(_resolveProtectedFile());
      }
    }
  }

  @override
  void dispose() {
    _cancelProtectedRetry();
    _manager.cancelImageAnimation(this);
    if (_hasLease) _manager.releaseImageAnimation(this);
    super.dispose();
  }
}
