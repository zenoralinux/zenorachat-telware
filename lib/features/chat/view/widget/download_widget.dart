import 'dart:async';

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/mock/constants_mock.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_telegram_media_action.dart';

class DownloadWidget extends StatefulWidget {
  final void Function(String?) onTap;
  final String? url;
  final String? fileName;
  final Color? color;
  final Future<String?> Function(String?, String?)? downloadOverride;
  final Future<String?> Function(String?, String?, void Function(int, int)? onProgress)? downloadWithProgress;
  final VoidCallback? onCancel;

  const DownloadWidget({
    super.key,
    required this.onTap,
    required this.url,
    this.color = Colors.transparent,
    this.fileName,
    this.downloadOverride,
    this.downloadWithProgress,
    this.onCancel,
  });

  @override
  DownloadWidgetState createState() => DownloadWidgetState();
}

class DownloadWidgetState extends State<DownloadWidget> {
  bool _isDownloading = false;
  double? _downloadProgress;
  int _restoreGeneration = 0;

  @override
  void initState() {
    super.initState();
    _restoreLocalCache();
  }

  @override
  void didUpdateWidget(covariant DownloadWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.fileName != widget.fileName ||
        oldWidget.downloadOverride != widget.downloadOverride ||
        oldWidget.downloadWithProgress != widget.downloadWithProgress) {
      unawaited(_restoreLocalCache());
    }
  }

  Future<void> _restoreLocalCache() async {
    final generation = ++_restoreGeneration;
    // Custom download paths own their cache contracts (stickers and protected
    // music transfers). The generic persistent resolver is for legacy media.
    if (widget.downloadOverride != null ||
        widget.downloadWithProgress != null ||
        USE_MOCK_DATA) {
      return;
    }
    try {
      final path = await cachedLegacyMediaFilePath(
        widget.url,
        widget.fileName,
      );
      if (!mounted || generation != _restoreGeneration || path == null) return;
      widget.onTap(path);
    } catch (error) {
      debugPrint('Legacy download widget cache restore failed: $error');
    }
  }

  Future<void> _handelTap() async {
    _restoreGeneration++;
    if (_isDownloading) {
      widget.onCancel?.call();
      return;
    }
    if (widget.url == null || widget.url!.trim().isEmpty) {
      debugPrint('URL is null');
      showToastMessage('Media not found');
      return;
    }
    if (USE_MOCK_DATA) {
      debugPrint('${widget.url}');
      widget.onTap(widget.url);
      return;
    }

    setState(() => _isDownloading = true);
    try {
      final progressDownloader = widget.downloadWithProgress;
      final isProtectedZenoraMedia =
          (widget.url ?? '').contains('/api/media_download.php');
      final filePath = progressDownloader != null && isProtectedZenoraMedia
          ? await progressDownloader(widget.url, widget.fileName, (received, total) {
              if (!mounted) return;
              setState(() {
                _downloadProgress = total > 0
                    ? (received / total).clamp(0.0, 1.0).toDouble()
                    : null;
              });
            })
          : await (widget.downloadOverride ?? downloadAndSaveFile)(
              widget.url, widget.fileName);
      if (!mounted) return;
      widget.onTap(filePath);
    } catch (error) {
      debugPrint('Media download failed: $error');
      if (mounted) showToastMessage('Download failed. Tap to retry.');
    } finally {
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _downloadProgress = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: GlobalKeyCategoryManager.addKey('downloadMediaButton'),
      onTap: _handelTap,
      child: Container(
        width: 50,
        height: 50,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(50.0),
          color: widget.color,
        ),
        child: Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(50.0),
            child: _isDownloading
              ? ZenoraTelegramMediaActionIcon(
                  icon: widget.onCancel == null ? ZenoraTelegramMediaActionType.none : ZenoraTelegramMediaActionType.cancel,
                  size: 50,
                  glyphSize: 25,
                  showProgress: true,
                  progress: _downloadProgress,
                  trackColor: Colors.white24,
                )
              : const ZenoraTelegramMediaActionIcon(
                  icon: ZenoraTelegramMediaActionType.download,
                  size: 50,
                  glyphSize: 27,
                ),
          ),
        ),
      ),
    );
  }
}
