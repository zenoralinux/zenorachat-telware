import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:vector_math/vector_math_64.dart' show Matrix4;
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/utils.dart';

typedef ZenoraPhotoDownloaded = void Function(int uploadId, String filePath);

Future<void> showZenoraMediaViewer({
  required BuildContext context,
  required List<Map<String, dynamic>> items,
  required int initialIndex,
  required String caption,
  required String senderName,
  required DateTime timestamp,
  required String messageKey,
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
      onDownloaded: onDownloaded,
      onForward: onForward,
    ),
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      return FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        child: ScaleTransition(
          scale: Tween<double>(begin: .985, end: 1).animate(
            CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
          ),
          child: child,
        ),
      );
    },
  );
}

class ZenoraMediaViewer extends StatefulWidget {
  final List<Map<String, dynamic>> items;
  final int initialIndex;
  final String caption;
  final String senderName;
  final DateTime timestamp;
  final String messageKey;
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
  CancelToken? _cancelToken;
  double _dragOffset = 0;
  bool _draggingToClose = false;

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

  String _downloadUrl(Map<String, dynamic> item) => _text(
        item['downloadUrl'] ??
            item['download_url'] ??
            item['fileDownloadUrl'],
      );

  String _fileName(Map<String, dynamic> item) {
    final value = _text(item['fileName'] ?? item['original_name']);
    return value.isEmpty ? 'photo.jpg' : value;
  }

  @override
  void initState() {
    super.initState();
    _items = widget.items.map((item) => Map<String, dynamic>.from(item)).toList();
    _index = widget.initialIndex.clamp(0, _items.length - 1).toInt();
    _pageController = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _cancelToken?.cancel('Media viewer closed');
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _downloadCurrent() async {
    if (_downloading || _hasLocalFile(_current)) return;
    final url = _downloadUrl(_current);
    if (url.isEmpty) {
      showToastMessage('Download link is unavailable');
      return;
    }
    final token = CancelToken();
    setState(() {
      _downloading = true;
      _downloadProgress = null;
      _cancelToken = token;
    });
    try {
      final path = await ZenoraApiClient.instance.downloadProtectedMedia(
        url: url,
        fileName: _fileName(_current),
        cacheKey: 'photo_${widget.messageKey}_${_uploadId(_current)}',
        cancelToken: token,
        onReceiveProgress: (received, total) {
          if (!mounted || token.isCancelled) return;
          setState(() {
            _downloadProgress = total > 0
                ? (received / total).clamp(0.0, 1.0).toDouble()
                : null;
          });
        },
      );
      if (!mounted) return;
      final uploadId = _uploadId(_current);
      _items[_index] = Map<String, dynamic>.from(_current)..['filePath'] = path;
      widget.onDownloaded?.call(uploadId, path);
      setState(() {
        _downloading = false;
        _downloadProgress = null;
        _cancelToken = null;
      });
    } catch (error) {
      if (!mounted) return;
      final cancelled = token.isCancelled;
      setState(() {
        _downloading = false;
        _downloadProgress = null;
        _cancelToken = null;
      });
      if (!cancelled) {
        debugPrint('Zenora photo download failed: $error');
        showToastMessage('Download failed. Tap to retry.');
      }
    }
  }

  void _toggleChrome() => setState(() => _controlsVisible = !_controlsVisible);

  void _close() {
    _cancelToken?.cancel('Media viewer closed');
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

  @override
  Widget build(BuildContext context) {
    final dateText = DateFormat('d MMM yyyy, HH:mm').format(widget.timestamp);
    final opacity = (1 - (_dragOffset / 420)).clamp(.35, 1.0).toDouble();
    return Material(
      color: Colors.black,
      child: WillPopScope(
        onWillPop: () async {
          _cancelToken?.cancel('Back pressed');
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
                        onPageChanged: (value) {
                          _cancelToken?.cancel('Media changed');
                          setState(() {
                            _index = value;
                            _downloading = false;
                            _downloadProgress = null;
                            _cancelToken = null;
                          });
                        },
                        itemBuilder: (context, index) {
                          final item = _items[index];
                          final local = _localPath(item);
                          final thumb = _text(
                            item['thumbnailUrl'] ??
                                item['thumbnail_url'] ??
                                item['message_thumbnail_url'] ??
                                item['chat_thumbnail_url'],
                          );
                          return _ZenoraViewerPhotoPage(
                            key: ValueKey('viewer-photo-$index'),
                            localPath: local,
                            thumbnailUrl: thumb,
                            onTap: _toggleChrome,
                          );
                        },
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
                                        widget.senderName.isEmpty ? 'Photo' : widget.senderName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 16,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(dateText, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                                    ],
                                  ),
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
                                    if (value == 'chat' || value == 'close') _close();
                                  },
                                  itemBuilder: (context) => const [
                                    PopupMenuItem(
                                      value: 'save',
                                      child: Text('Save photo', style: TextStyle(color: Colors.white)),
                                    ),
                                    PopupMenuItem(
                                      value: 'forward',
                                      child: Text('Forward photo', style: TextStyle(color: Colors.white)),
                                    ),
                                    PopupMenuItem(
                                      value: 'chat',
                                      child: Text('Show in chat', style: TextStyle(color: Colors.white)),
                                    ),
                                    PopupMenuItem(
                                      value: 'close',
                                      child: Text('Close viewer', style: TextStyle(color: Colors.white)),
                                    ),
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
                            decoration: BoxDecoration(
                              color: const Color(0xB9323038),
                              borderRadius: BorderRadius.circular(22),
                            ),
                            child: Text(
                              '${_index + 1} of ${_items.length}',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                            ),
                          ),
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
                                decoration: BoxDecoration(
                                  color: const Color(0x66000000),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: SingleChildScrollView(
                                  child: Text(
                                    widget.caption,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(color: Colors.white, fontSize: 14),
                                  ),
                                ),
                              ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (!_hasLocalFile(_current))
                                  FilledButton.icon(
                                    onPressed: _downloading
                                        ? () => _cancelToken?.cancel('User cancelled download')
                                        : _downloadCurrent,
                                    icon: _downloading
                                        ? SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              value: _downloadProgress,
                                              strokeWidth: 2,
                                              color: Colors.white,
                                            ),
                                          )
                                        : const Icon(Icons.download),
                                    label: Text(_downloading ? 'Cancel download' : 'Download photo'),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xB52B2B32),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                                    ),
                                  )
                                else
                                  const Icon(Icons.check_circle, color: Colors.white70, size: 25),
                              ],
                            ),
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

class _ZenoraViewerPhotoPage extends StatefulWidget {
  final String localPath;
  final String thumbnailUrl;
  final VoidCallback onTap;

  const _ZenoraViewerPhotoPage({
    super.key,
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

  void _toggleZoom() {
    if (_transform.value != Matrix4.identity()) {
      _transform.value = Matrix4.identity();
    } else {
      _transform.value = Matrix4.identity()..scale(2.2);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasLocal = widget.localPath.isNotEmpty && File(widget.localPath).existsSync();
    Widget photo;
    if (hasLocal) {
      photo = Image.file(
        File(widget.localPath),
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const Icon(Icons.broken_image, color: Colors.white54, size: 58),
      );
    } else if (widget.thumbnailUrl.isNotEmpty) {
      photo = Image.network(
        widget.thumbnailUrl,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const Icon(Icons.broken_image, color: Colors.white54, size: 58),
      );
    } else {
      photo = const Icon(Icons.image_outlined, color: Colors.white38, size: 58);
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onDoubleTap: _toggleZoom,
      child: Center(
        child: InteractiveViewer(
          transformationController: _transform,
          minScale: 1,
          maxScale: 4,
          panEnabled: true,
          scaleEnabled: true,
          boundaryMargin: const EdgeInsets.all(240),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width,
              maxHeight: MediaQuery.sizeOf(context).height,
            ),
            child: photo,
          ),
        ),
      ),
    );
  }
}
