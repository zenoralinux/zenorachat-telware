import 'dart:io';

import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:intl/intl.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:video_player/video_player.dart';

typedef ZenoraPhotoDownloaded = void Function(int uploadId, String filePath);

Future<void> showZenoraMediaViewer({
  required BuildContext context,
  required List<Map<String, dynamic>> items,
  required int initialIndex,
  required String caption,
  required String senderName,
  required DateTime timestamp,
  required String messageKey,
  int roomId = 0,
  int messageId = 0,
  int uploadId = 0,
  ZenoraPhotoDownloaded? onDownloaded,
  VoidCallback? onForward,
}) async {
  if (items.isEmpty) return;
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'Media viewer',
    barrierColor: Colors.black,
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (context, animation, secondaryAnimation) => ZenoraMediaViewer(
      items: items,
      initialIndex: initialIndex,
      caption: caption,
      senderName: senderName,
      timestamp: timestamp,
      messageKey: messageKey,
      roomId: roomId,
      messageId: messageId,
      uploadId: uploadId,
      onDownloaded: onDownloaded,
      onForward: onForward,
    ),
    transitionBuilder: (context, animation, secondaryAnimation, child) =>
        FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
      child: ScaleTransition(
        scale: Tween<double>(begin: .985, end: 1).animate(
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        ),
        child: child,
      ),
    ),
  );
}

class ZenoraMediaViewer extends StatefulWidget {
  final List<Map<String, dynamic>> items;
  final int initialIndex;
  final String caption;
  final String senderName;
  final DateTime timestamp;
  final String messageKey;
  final int roomId;
  final int messageId;
  final int uploadId;
  final ZenoraPhotoDownloaded? onDownloaded;
  final VoidCallback? onForward;

  const ZenoraMediaViewer({
    super.key,
    required this.items,
    required this.initialIndex,
    required this.caption,
    required this.senderName,
    required this.timestamp,
    required this.messageKey,
    this.roomId = 0,
    this.messageId = 0,
    this.uploadId = 0,
    this.onDownloaded,
    this.onForward,
  });

  @override
  State<ZenoraMediaViewer> createState() => _ZenoraMediaViewerState();
}

class _ZenoraMediaViewerState extends State<ZenoraMediaViewer> {
  late final PageController _pageController;
  late final List<Map<String, dynamic>> _items;
  late int _index;
  bool _controlsVisible = true;
  bool _downloading = false;
  double? _downloadProgress;
  double _dragOffset = 0;
  bool _draggingToClose = false;
  VideoPlayerController? _videoController;
  String _videoControllerPath = '';
  bool _videoInitializing = false;
  int _videoGeneration = 0;
  double _playbackSpeed = 1;
  bool _loopEnabled = false;
  BoxFit _videoFit = BoxFit.contain;

  String _text(dynamic value) => (value ?? '').toString().trim();
  Map<String, dynamic> get _current => _items[_index];

  int _uploadId(Map<String, dynamic> item) =>
      int.tryParse(_text(item['uploadId'] ?? item['upload_id'])) ?? 0;

  String _localPath(Map<String, dynamic> item) =>
      _text(item['filePath'] ?? item['file_path']);

  bool _hasLocalFile(Map<String, dynamic> item) {
    final path = _localPath(item);
    return path.isNotEmpty && File(path).existsSync();
  }

  bool _isVideo(Map<String, dynamic> item) {
    final explicit = _text(item['mediaKind'] ?? item['media_kind']).toLowerCase();
    final mime = _text(item['mime'] ?? item['mime_type']).toLowerCase();
    final name = _text(item['fileName'] ?? item['original_name']).toLowerCase();
    return explicit == 'video' || mime.startsWith('video/') ||
        RegExp(r'\.(mp4|m4v|webm|mov|ogv|mkv)(?:[?#].*)?$').hasMatch(name);
  }

  String _thumbnailUrl(Map<String, dynamic> item) => _text(
        item['thumbnailUrl'] ??
            item['thumbnail_url'] ??
            item['message_thumbnail_url'] ??
            item['preview_url'],
      );

  String _downloadUrl(Map<String, dynamic> item) => _text(
        item['downloadUrl'] ?? item['download_url'] ?? item['fileDownloadUrl'],
      );

  String _fileName(Map<String, dynamic> item) {
    final value = _text(item['fileName'] ?? item['original_name']);
    return value.isEmpty ? (_isVideo(item) ? 'video.mp4' : 'photo.jpg') : value;
  }

  String _cacheKey(Map<String, dynamic> item) =>
      '${_isVideo(item) ? 'video' : 'photo'}_${widget.messageKey}_${_uploadId(item)}';

  @override
  void initState() {
    super.initState();
    _items = widget.items.map((item) => Map<String, dynamic>.from(item)).toList();
    _index = widget.initialIndex.clamp(0, _items.length - 1).toInt();
    _pageController = PageController(initialPage: _index);
    WidgetsBinding.instance.addPostFrameCallback((_) => _prepareCurrentVideo());
  }

  @override
  void dispose() {
    ZenoraMediaTransferManager.instance.cancel(_cacheKey(_current));
    _disposeVideoController();
    _pageController.dispose();
    super.dispose();
  }

  void _disposeVideoController() {
    _videoGeneration++;
    final old = _videoController;
    _videoController = null;
    _videoControllerPath = '';
    _videoInitializing = false;
    old?.removeListener(_onVideoChanged);
    old?.dispose();
  }

  void _onVideoChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _prepareCurrentVideo() async {
    if (!_isVideo(_current) || !_hasLocalFile(_current)) {
      _disposeVideoController();
      return;
    }
    final path = _localPath(_current);
    if (_videoControllerPath == path &&
        _videoController?.value.isInitialized == true) return;
    _disposeVideoController();
    final generation = _videoGeneration;
    final controller = VideoPlayerController.file(File(path));
    _videoController = controller;
    _videoControllerPath = path;
    _videoInitializing = true;
    try {
      await controller.initialize();
      if (!mounted || generation != _videoGeneration || _videoController != controller) {
        controller.dispose();
        return;
      }
      await controller.setLooping(_loopEnabled);
      await controller.setPlaybackSpeed(_playbackSpeed);
      controller.addListener(_onVideoChanged);
      setState(() => _videoInitializing = false);
    } catch (error) {
      debugPrint('Zenora viewer video initialization failed: $error');
      if (!mounted || generation != _videoGeneration) return;
      setState(() {
        _videoInitializing = false;
        _videoController = null;
        _videoControllerPath = '';
      });
      controller.dispose();
      showToastMessage('Video could not be opened. Download it again to retry.');
    }
  }

  Future<void> _downloadCurrent() async {
    if (_downloading || _hasLocalFile(_current)) {
      if (_isVideo(_current)) await _prepareCurrentVideo();
      return;
    }
    final url = _downloadUrl(_current);
    if (url.isEmpty) {
      showToastMessage('Media download link is unavailable');
      return;
    }
    setState(() {
      _downloading = true;
      _downloadProgress = null;
    });
    try {
      final path = await ZenoraMediaTransferManager.instance.download(
        url: url,
        fileName: _fileName(_current),
        cacheKey: _cacheKey(_current),
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _downloadProgress = total > 0
                ? (received / total).clamp(0.0, 1.0).toDouble()
                : null;
          });
        },
      );
      if (!mounted) return;
      final id = _uploadId(_current);
      _items[_index] = Map<String, dynamic>.from(_current)..['filePath'] = path;
      widget.onDownloaded?.call(id, path);
      setState(() {
        _downloading = false;
        _downloadProgress = null;
      });
      if (_isVideo(_current)) await _prepareCurrentVideo();
    } catch (error) {
      if (!mounted) return;
      final cancelled = error is DioException && error.type == DioExceptionType.cancel;
      setState(() {
        _downloading = false;
        _downloadProgress = null;
      });
      if (!cancelled) {
        debugPrint('Zenora viewer media download failed: $error');
        showToastMessage('Download failed. Tap to retry.');
      }
    }
  }

  void _toggleChrome() => setState(() => _controlsVisible = !_controlsVisible);

  void _close() {
    ZenoraMediaTransferManager.instance.cancel(_cacheKey(_current));
    Navigator.of(context).maybePop();
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    if (_draggingToClose || details.delta.dy.abs() > details.delta.dx.abs()) {
      setState(() {
        _draggingToClose = true;
        _dragOffset = (_dragOffset + details.delta.dy).clamp(0.0, 600.0).toDouble();
      });
    }
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (_dragOffset > 110 || velocity > 850) {
      _close();
      return;
    }
    setState(() {
      _dragOffset = 0;
      _draggingToClose = false;
    });
  }

  Future<void> _togglePlayback() async {
    final controller = _videoController;
    if (controller == null || !controller.value.isInitialized) return;
    if (controller.value.isPlaying) {
      await controller.pause();
    } else {
      await controller.play();
      if (mounted) setState(() => _controlsVisible = true);
    }
  }

  String _formatTime(Duration duration) {
    final total = duration.inSeconds.clamp(0, 86400 * 30);
    final hours = total ~/ 3600;
    final minutes = (total ~/ 60) % 60;
    final seconds = total % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    return hours > 0 ? '${hours.toString().padLeft(2, '0')}:$mm:$ss' : '$mm:$ss';
  }

  void _onPageChanged(int value) {
    ZenoraMediaTransferManager.instance.cancel(_cacheKey(_current));
    _disposeVideoController();
    setState(() {
      _index = value;
      _downloading = false;
      _downloadProgress = null;
      _dragOffset = 0;
      _draggingToClose = false;
    });
    _prepareCurrentVideo();
  }

  Widget _buildCurrentMedia(int index) {
    final item = _items[index];
    if (_isVideo(item)) {
      final path = _localPath(item);
      final currentController = index == _index ? _videoController : null;
      if (currentController != null && currentController.value.isInitialized &&
          path == _videoControllerPath) {
        return GestureDetector(
          onTap: _toggleChrome,
          child: Center(
            child: FittedBox(
              fit: _videoFit,
              child: SizedBox(
                width: currentController.value.size.width,
                height: currentController.value.size.height,
                child: VideoPlayer(currentController),
              ),
            ),
          ),
        );
      }
      return _ZenoraViewerPhotoPage(
        localPath: '',
        thumbnailUrl: _text(item['thumbnailUrl'] ?? item['thumbnail_url'] ?? item['message_thumbnail_url']),
        onTap: _toggleChrome,
      );
    }
    return _ZenoraViewerPhotoPage(
      localPath: _localPath(item),
      thumbnailUrl: _thumbnailUrl(item),
      onTap: _toggleChrome,
    );
  }

  @override
  Widget build(BuildContext context) {
    final dateText = DateFormat('d MMM yyyy, HH:mm').format(widget.timestamp);
    final opacity = (1 - (_dragOffset / 420)).clamp(.35, 1.0).toDouble();
    final videoReady = _isVideo(_current) &&
        _videoController != null && _videoController!.value.isInitialized;
    final videoValue = videoReady ? _videoController!.value : null;
    final duration = videoValue?.duration ?? Duration.zero;
    final position = videoValue?.position ?? Duration.zero;
    final sliderMax = duration.inMilliseconds > 0 ? duration.inMilliseconds.toDouble() : 1.0;
    final sliderValue = position.inMilliseconds.clamp(0, sliderMax.toInt()).toDouble();

    return Material(
      color: Colors.black,
      child: WillPopScope(
        onWillPop: () async {
          ZenoraMediaTransferManager.instance.cancel(_cacheKey(_current));
          return true;
        },
        child: SafeArea(
          top: true,
          bottom: true,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onVerticalDragUpdate: _onVerticalDragUpdate,
            onVerticalDragEnd: _onVerticalDragEnd,
            child: Transform.translate(
              offset: Offset(0, _dragOffset),
              child: Opacity(
                opacity: opacity,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: PageView.builder(
                        controller: _pageController,
                        itemCount: _items.length,
                        onPageChanged: _onPageChanged,
                        itemBuilder: (context, index) => _buildCurrentMedia(index),
                      ),
                    ),
                    if (_controlsVisible)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xB9000000), Colors.transparent],
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
                            child: Row(
                              children: [
                                IconButton(
                                  onPressed: _close,
                                  icon: const Icon(Icons.arrow_back, color: Colors.white, size: 27),
                                  tooltip: 'Back',
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        widget.senderName.isEmpty ? 'Media' : widget.senderName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(dateText, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                                    ],
                                  ),
                                ),
                                if (_isVideo(_current))
                                  PopupMenuButton<String>(
                                    icon: const Icon(Icons.settings, color: Colors.white),
                                    color: const Color(0xFF202127),
                                    onSelected: (value) async {
                                      if (value.startsWith('speed:')) {
                                        _playbackSpeed = double.tryParse(value.substring(6)) ?? 1;
                                        await _videoController?.setPlaybackSpeed(_playbackSpeed);
                                      } else if (value == 'fit:contain') {
                                        setState(() => _videoFit = BoxFit.contain);
                                      } else if (value == 'fit:cover') {
                                        setState(() => _videoFit = BoxFit.cover);
                                      } else if (value == 'loop') {
                                        _loopEnabled = !_loopEnabled;
                                        await _videoController?.setLooping(_loopEnabled);
                                        setState(() {});
                                      }
                                    },
                                    itemBuilder: (context) => [
                                      for (final speed in <double>[0.5, 0.75, 1, 1.25, 1.5, 2])
                                        PopupMenuItem(
                                          value: 'speed:$speed',
                                          child: Text('$speed x', style: const TextStyle(color: Colors.white)),
                                        ),
                                      const PopupMenuDivider(),
                                      const PopupMenuItem(value: 'fit:contain', child: Text('Fit video', style: TextStyle(color: Colors.white))),
                                      const PopupMenuItem(value: 'fit:cover', child: Text('Fill screen', style: TextStyle(color: Colors.white))),
                                      PopupMenuItem(value: 'loop', child: Text(_loopEnabled ? 'Disable loop' : 'Loop video', style: const TextStyle(color: Colors.white))),
                                    ],
                                  ),
                                PopupMenuButton<String>(
                                  icon: const Icon(Icons.more_vert, color: Colors.white),
                                  color: const Color(0xFF202127),
                                  onSelected: (value) {
                                    if (value == 'save') _downloadCurrent();
                                    if (value == 'forward') {
                                      _close();
                                      widget.onForward?.call();
                                    }
                                    if (value == 'show' || value == 'close') _close();
                                  },
                                  itemBuilder: (context) => const [
                                    PopupMenuItem(value: 'save', child: Text('Save media', style: TextStyle(color: Colors.white))),
                                    PopupMenuItem(value: 'forward', child: Text('Forward media', style: TextStyle(color: Colors.white))),
                                    PopupMenuItem(value: 'show', child: Text('Show in chat', style: TextStyle(color: Colors.white))),
                                    PopupMenuItem(value: 'close', child: Text('Close viewer', style: TextStyle(color: Colors.white))),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (_items.length > 1 && _controlsVisible)
                      Positioned(
                        top: 76,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                            decoration: BoxDecoration(color: const Color(0xB9323038), borderRadius: BorderRadius.circular(22)),
                            child: Text(
                              '${_index + 1} of ${_items.length}',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ),
                    if (_isVideo(_current) && _controlsVisible)
                      Center(
                        child: _videoInitializing
                            ? const CircularProgressIndicator(color: Colors.white)
                            : (!videoReady || !(videoValue?.isPlaying ?? false))
                                ? Material(
                                    color: Colors.black.withOpacity(.48),
                                    shape: const CircleBorder(),
                                    child: InkWell(
                                      customBorder: const CircleBorder(),
                                      onTap: videoReady ? _togglePlayback : _downloadCurrent,
                                      child: const SizedBox(
                                        width: 68,
                                        height: 68,
                                        child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 40),
                                      ),
                                    ),
                                  )
                                : const SizedBox.shrink(),
                      ),
                    if (!_isVideo(_current) && !_hasLocalFile(_current) && _controlsVisible)
                      Center(
                        child: _DownloadControl(
                          downloading: _downloading,
                          progress: _downloadProgress,
                          onTap: _downloadCurrent,
                        ),
                      ),
                    if (_isVideo(_current) && !_hasLocalFile(_current) && _controlsVisible && !_videoInitializing)
                      Positioned(
                        right: 18,
                        bottom: 94,
                        child: _DownloadControl(
                          downloading: _downloading,
                          progress: _downloadProgress,
                          onTap: _downloading
                              ? () => ZenoraMediaTransferManager.instance.cancel(_cacheKey(_current))
                              : _downloadCurrent,
                        ),
                      ),
                    if (_controlsVisible)
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: 8,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (widget.caption.trim().isNotEmpty)
                              Container(
                                width: double.infinity,
                                constraints: const BoxConstraints(maxHeight: 116),
                                padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                                margin: const EdgeInsets.only(bottom: 12),
                                decoration: BoxDecoration(color: const Color(0x66000000), borderRadius: BorderRadius.circular(12)),
                                child: SingleChildScrollView(
                                  child: Text(widget.caption, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14)),
                                ),
                              ),
                            if (_isVideo(_current) && videoReady)
                              Column(
                                children: [
                                  Row(
                                    children: [
                                      IconButton(
                                        onPressed: _togglePlayback,
                                        icon: Icon(videoValue!.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white),
                                      ),
                                      Expanded(
                                        child: Slider(
                                          value: sliderValue,
                                          max: sliderMax,
                                          onChanged: (value) {
                                            _videoController?.seekTo(Duration(milliseconds: value.round()));
                                          },
                                        ),
                                      ),
                                      Text('${_formatTime(position)} / ${_formatTime(duration)}', style: const TextStyle(color: Colors.white, fontSize: 11)),
                                    ],
                                  ),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      Text('${_playbackSpeed}x', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                                      const SizedBox(width: 12),
                                      IconButton(
                                        tooltip: _loopEnabled ? 'Disable loop' : 'Loop video',
                                        onPressed: () async {
                                          _loopEnabled = !_loopEnabled;
                                          await _videoController?.setLooping(_loopEnabled);
                                          setState(() {});
                                        },
                                        icon: Icon(Icons.repeat, color: _loopEnabled ? Colors.lightBlueAccent : Colors.white70, size: 20),
                                      ),
                                    ],
                                  ),
                                ],
                              )
                            else if (!_isVideo(_current) && _hasLocalFile(_current))
                              const Icon(Icons.check_circle, color: Colors.white70, size: 25),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DownloadControl extends StatelessWidget {
  const _DownloadControl({
    required this.downloading,
    required this.progress,
    required this.onTap,
  });

  final bool downloading;
  final double? progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.black.withOpacity(.56),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 64,
            height: 64,
            child: Center(
              child: downloading
                  ? SizedBox(
                      width: 35,
                      height: 35,
                      child: CircularProgressIndicator(value: progress, strokeWidth: 2.7, color: Colors.white),
                    )
                  : const Icon(Icons.download_rounded, color: Colors.white, size: 30),
            ),
          ),
        ),
      );
}

class _ZenoraViewerPhotoPage extends StatefulWidget {
  final String localPath;
  final String thumbnailUrl;
  final VoidCallback onTap;

  const _ZenoraViewerPhotoPage({
    required this.localPath,
    required this.thumbnailUrl,
    required this.onTap,
  });

  @override
  State<_ZenoraViewerPhotoPage> createState() => _ZenoraViewerPhotoPageState();
}

class _ZenoraViewerPhotoPageState extends State<_ZenoraViewerPhotoPage> {
  final TransformationController _transform = TransformationController();

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final localFile = widget.localPath.trim().isNotEmpty && File(widget.localPath).existsSync();
    final image = localFile
        ? Image.file(File(widget.localPath), fit: BoxFit.contain)
        : widget.thumbnailUrl.trim().isNotEmpty
            ? Image.network(
                widget.thumbnailUrl,
                fit: BoxFit.contain,
                loadingBuilder: (context, child, progress) {
                  if (progress == null) return child;
                  return const Center(child: CircularProgressIndicator(color: Colors.white70));
                },
                errorBuilder: (_, __, ___) => const Center(
                  child: Icon(Icons.broken_image_outlined, color: Colors.white38, size: 48),
                ),
              )
            : const Center(child: Icon(Icons.image_outlined, color: Colors.white38, size: 48));

    return GestureDetector(
      onTap: widget.onTap,
      child: Center(
        child: InteractiveViewer(
          transformationController: _transform,
          minScale: 1,
          maxScale: 5,
          child: image,
        ),
      ),
    );
  }
}
