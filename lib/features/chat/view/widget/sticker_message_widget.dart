import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:telware_cross_platform/features/chat/view/widget/download_widget.dart';

class StickerMessageWidget extends StatefulWidget {
  final String? filePath;
  final String stickerName;
  final String? url;
  final void Function(String?) onDownloadTap;

  const StickerMessageWidget({
    super.key,
    this.filePath,
    required this.onDownloadTap,
    this.url,
    required this.stickerName,
  });

  @override
  State<StickerMessageWidget> createState() => _StickerMessageWidgetState();
}

class _StickerMessageWidgetState extends State<StickerMessageWidget> {
  String? _filePath;
  bool _isDownloading = false;
  bool _downloadFailed = false;

  String? _existingPath(String? path) {
    if (path == null || path.isEmpty) return null;
    return File(path).existsSync() ? path : null;
  }

  @override
  void initState() {
    super.initState();
    _filePath = _existingPath(widget.filePath);
    if (_filePath == null && widget.url?.isNotEmpty == true) {
      _scheduleAutomaticDownload();
    }
  }

  @override
  void didUpdateWidget(covariant StickerMessageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath || oldWidget.url != widget.url) {
      _filePath = _existingPath(widget.filePath);
      _downloadFailed = false;
      if (_filePath == null && widget.url?.isNotEmpty == true) {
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

    setState(() {
      _isDownloading = true;
      _downloadFailed = false;
    });

    try {
      final path = await downloadAndSaveStickerFile(
        widget.url,
        widget.stickerName,
      );
      if (!mounted) return;

      if (path != null && File(path).existsSync()) {
        setState(() {
          _filePath = path;
          _isDownloading = false;
        });
        widget.onDownloadTap(path);
      } else {
        setState(() {
          _isDownloading = false;
          _downloadFailed = true;
        });
      }
    } catch (error) {
      debugPrint('Automatic sticker download failed: $error');
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _downloadFailed = true;
        });
      }
    }
  }

  Widget _buildDownloadControl() {
    if (_isDownloading) {
      return const SizedBox(
        width: 200,
        height: 200,
        child: Center(
          child: SizedBox(
            width: 34,
            height: 34,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        ),
      );
    }

    return SizedBox(
      width: 200,
      height: 200,
      child: Center(
        child: DownloadWidget(
          onTap: (path) {
            if (path != null && File(path).existsSync()) {
              setState(() {
                _filePath = path;
                _downloadFailed = false;
              });
            }
            widget.onDownloadTap(path);
          },
          url: widget.url,
          fileName: widget.stickerName,
          color: Colors.white,
          downloadOverride: downloadAndSaveStickerFile,
        ),
      ),
    );
  }

  Widget _buildSticker(String path) {
    final normalizedPath = path.toLowerCase();

    if (normalizedPath.endsWith('.tgs')) {
      return Lottie.file(
        File(path),
        width: 200,
        height: 200,
        fit: BoxFit.contain,
        decoder: LottieComposition.decodeGZip,
      );
    }

    if (normalizedPath.endsWith('.json')) {
      return Lottie.file(
        File(path),
        width: 200,
        height: 200,
        fit: BoxFit.contain,
      );
    }

    // Flutter's image codec renders static raster stickers and animates
    // supported GIF/WebP payloads without routing them through Lottie.
    return Image.file(
      File(path),
      width: 200,
      height: 200,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      errorBuilder: (context, error, stackTrace) {
        debugPrint('Sticker image decode failed: $error');
        return const SizedBox(
          width: 200,
          height: 200,
          child: Center(child: Icon(Icons.broken_image_outlined)),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final path = _existingPath(_filePath ?? widget.filePath);

    return ClipRRect(
      borderRadius: BorderRadius.circular(15),
      child: path == null ? _buildDownloadControl() : _buildSticker(path),
    );
  }
}
