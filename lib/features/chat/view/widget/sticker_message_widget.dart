import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:telware_cross_platform/features/chat/utils/sticker_media_utils.dart';
import 'package:telware_cross_platform/features/chat/view/widget/download_widget.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_alpha_skeleton.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_media_preview.dart';

class StickerMessageWidget extends StatefulWidget {
  final String? filePath;
  final String stickerName;
  final String? url;
  final String? previewUrl;
  final void Function(String?) onDownloadTap;
  final VoidCallback? onOpenPack;

  const StickerMessageWidget({
    super.key,
    this.filePath,
    required this.onDownloadTap,
    this.url,
    this.previewUrl,
    required this.stickerName,
    this.onOpenPack,
  });

  @override
  State<StickerMessageWidget> createState() => _StickerMessageWidgetState();
}

class _StickerMessageWidgetState extends State<StickerMessageWidget> {
  String? _filePath;
  bool _isDownloading = false;
  bool _stickerCompositionReady = false;
  String? _previewPath;
  int _previewGeneration = 0;

  String get _effectivePreviewUrl {
    final supplied = (widget.previewUrl ?? '').trim();
    if (supplied.isNotEmpty) return supplied;
    final rawUrl = (widget.url ?? '').trim();
    if (rawUrl.toLowerCase().split('?').first.endsWith('.webp')) {
      return rawUrl;
    }
    return stickerPreviewUrlFromMediaUrl(rawUrl);
  }

  String? get _expectedExtension {
    final fromName = stickerExtensionFromPath(widget.stickerName);
    if (fromName != null) return fromName;
    final uri = Uri.tryParse((widget.url ?? '').trim());
    return stickerExtensionFromPath(uri?.path);
  }

  bool get _usesSharedRenderer => const <String>{
        'webm',
        'webp',
        'gif',
        'png',
        'jpg',
      }.contains(_expectedExtension);

  Widget _skeleton() => StickerAlphaSkeleton(
        previewUrl: _effectivePreviewUrl,
        previewPath: _previewPath,
      );

  Future<void> _restoreCachedPreview() async {
    final generation = ++_previewGeneration;
    final url = _effectivePreviewUrl;
    if (url.isEmpty) return;
    try {
      // Only restore here; the shared renderer owns any missing-poster
      // request, so the bubble and Picker never issue parallel downloads.
      final path = await findCachedStickerFile(url, widget.stickerName);
      if (!mounted || generation != _previewGeneration || path == _previewPath) {
        return;
      }
      if (path != null && File(path).existsSync()) {
        setState(() => _previewPath = path);
      }
    } catch (error) {
      debugPrint('Sticker bubble preview cache lookup failed: $error');
    }
  }

  String? _existingPath(String? path) {
    if (path == null || path.isEmpty) return null;
    return File(path).existsSync() ? path : null;
  }

  @override
  void initState() {
    super.initState();
    _filePath = _existingPath(widget.filePath);
    unawaited(_restoreCachedPreview());
    if (!_usesSharedRenderer &&
        _filePath == null &&
        widget.url?.isNotEmpty == true) {
      _scheduleAutomaticDownload();
    }
  }

  @override
  void didUpdateWidget(covariant StickerMessageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath ||
        oldWidget.url != widget.url ||
        oldWidget.previewUrl != widget.previewUrl ||
        oldWidget.stickerName != widget.stickerName) {
      _filePath = _existingPath(widget.filePath);
      _previewPath = null;
      _stickerCompositionReady = false;
      unawaited(_restoreCachedPreview());
      if (!_usesSharedRenderer &&
          _filePath == null &&
          widget.url?.isNotEmpty == true) {
        _scheduleAutomaticDownload();
      }
    }
  }

  void _scheduleAutomaticDownload() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _filePath == null && !_isDownloading) {
        unawaited(_downloadSticker());
      }
    });
  }

  Future<void> _downloadSticker() async {
    if (_isDownloading || widget.url?.trim().isNotEmpty != true) return;

    setState(() => _isDownloading = true);
    try {
      final path = await downloadAndSaveStickerFile(
        widget.url,
        widget.stickerName,
        priority: 0,
      );
      if (!mounted) return;

      if (path != null && File(path).existsSync()) {
        setState(() {
          _filePath = path;
          _isDownloading = false;
        });
        widget.onDownloadTap(path);
      } else {
        setState(() => _isDownloading = false);
      }
    } catch (error) {
      debugPrint('Automatic sticker download failed: $error');
      if (mounted) setState(() => _isDownloading = false);
    }
  }

  Widget _buildDownloadControl() {
    return SizedBox(
      width: 200,
      height: 200,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(child: _skeleton()),
          if (!_isDownloading)
            Center(
              child: DownloadWidget(
                onTap: (path) {
                  if (path != null && File(path).existsSync()) {
                    setState(() => _filePath = path);
                  }
                  widget.onDownloadTap(path);
                },
                url: widget.url,
                fileName: widget.stickerName,
                color: Colors.white,
                downloadOverride: downloadAndSaveStickerFile,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSharedRenderer(String? path) {
    return StickerMediaPreview(
      key: ValueKey<String>('chat-sticker:${widget.stickerName}:${widget.url ?? ''}'),
      url: (widget.url ?? '').trim(),
      filePath: path,
      animated: _expectedExtension == 'webm',
      placeholderUrl: _effectivePreviewUrl,
      cacheIdentity: widget.stickerName,
      fit: BoxFit.contain,
      onFileReady: (readyPath) {
        if (!mounted || readyPath == _filePath) return;
        setState(() => _filePath = readyPath);
        widget.onDownloadTap(readyPath);
      },
    );
  }

  Widget _buildLottieSticker(String path, String extension) {
    final file = File(path);
    return Stack(
      alignment: Alignment.center,
      children: [
        if (!_stickerCompositionReady) _skeleton(),
        Lottie.file(
          file,
          width: 200,
          height: 200,
          fit: BoxFit.contain,
          decoder: extension == 'tgs' ? LottieComposition.decodeGZip : null,
          onLoaded: (_) {
            if (mounted && !_stickerCompositionReady) {
              setState(() => _stickerCompositionReady = true);
            }
          },
        ),
      ],
    );
  }

  Widget _buildSticker(String path) {
    final extension = stickerExtensionFromPath(path) ?? _expectedExtension;
    if (const <String>{'tgs', 'json'}.contains(extension)) {
      return _buildLottieSticker(path, extension!);
    }
    return _buildSharedRenderer(path);
  }

  @override
  Widget build(BuildContext context) {
    final path = _existingPath(_filePath ?? widget.filePath);
    final bool sharedRenderer = _usesSharedRenderer;

    return ClipRRect(
      borderRadius: BorderRadius.circular(15),
      child: sharedRenderer
          ? GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onOpenPack,
              child: _buildSharedRenderer(path),
            )
          : path == null
              ? _buildDownloadControl()
              : GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onOpenPack,
                  child: _buildSticker(path),
                ),
    );
  }

  @override
  void dispose() {
    _previewGeneration++;
    super.dispose();
  }
}