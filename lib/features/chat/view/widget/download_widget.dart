import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/mock/constants_mock.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/core/view/widget/lottie_viewer.dart';
import 'package:telware_cross_platform/features/chat/utils/chat_utils.dart';

class DownloadWidget extends StatefulWidget {
  final void Function(String?) onTap;
  final String? url;
  final String? fileName;
  final Color? color;
  final Future<String?> Function(String?, String?)? downloadOverride;

  const DownloadWidget({
    super.key,
    required this.onTap,
    required this.url,
    this.color = Colors.transparent,
    this.fileName,
    this.downloadOverride,
  });

  @override
  DownloadWidgetState createState() => DownloadWidgetState();
}

class DownloadWidgetState extends State<DownloadWidget> {
  bool _isDownloading = false;
  @override
  void initState() {
    super.initState();
  }

  Future<void> _handelTap() async {
    if (_isDownloading) return;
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
      final downloader = widget.downloadOverride ?? downloadAndSaveFile;
      final filePath = await downloader(widget.url, widget.fileName);
      if (!mounted) return;
      widget.onTap(filePath);
    } catch (error) {
      debugPrint('Media download failed: $error');
      if (mounted) showToastMessage('Download failed. Tap to retry.');
    } finally {
      if (mounted) setState(() => _isDownloading = false);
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
            child: LottieViewer(
              path: 'assets/json/download.json',
              width: 50,
              height: 50,
              onTap: _handelTap,
              isLooping: true,
            ),
          ),
        ),
      ),
    );
  }
}
