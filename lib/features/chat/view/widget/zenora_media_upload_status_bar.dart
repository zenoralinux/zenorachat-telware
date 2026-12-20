import 'package:flutter/material.dart';

/// Small in-bubble transfer feedback shared by ordinary photo and video
/// messages. It leaves the media preview and the surrounding message layout
/// intact while exposing the central upload manager's live state.
class ZenoraMediaUploadStatusBar extends StatelessWidget {
  const ZenoraMediaUploadStatusBar({
    super.key,
    required this.isUploading,
    required this.progress,
    required this.uploadFailed,
    this.uploadError,
    this.onCancel,
    this.onRetry,
  });

  final bool isUploading;
  final double progress;
  final bool uploadFailed;
  final String? uploadError;
  final VoidCallback? onCancel;
  final VoidCallback? onRetry;

  String _errorLabel() {
    final error = (uploadError ?? '').trim();
    if (error == 'CANCELLED') return 'Upload cancelled';
    if (error == 'APP_RESTARTED') return 'Upload interrupted';
    if (error.isEmpty ||
        error.startsWith('DioException') ||
        error.startsWith('SocketException')) {
      return 'Upload failed';
    }
    final normalized = error.replaceAll('_', ' ').replaceAll(RegExp(r'\\s+'), ' ');
    final short = normalized.length > 64
        ? '${normalized.substring(0, 61)}…'
        : normalized;
    return 'Upload failed · $short';
  }

  @override
  Widget build(BuildContext context) {
    if (!isUploading && !uploadFailed) return const SizedBox.shrink();

    final safeProgress = progress.isFinite
        ? progress.clamp(0.0, 1.0).toDouble()
        : 0.0;
    final percent = (safeProgress * 100).round();

    return Padding(
      padding: const EdgeInsets.fromLTRB(7, 7, 7, 3),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(.16),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(
                    isUploading
                        ? Icons.cloud_upload_outlined
                        : Icons.error_outline_rounded,
                    size: 16,
                    color: isUploading
                        ? const Color(0xFF8FC5FF)
                        : const Color(0xFFFFB4AB),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      isUploading ? 'Uploading · $percent%' : _errorLabel(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (isUploading && onCancel != null)
                    TextButton(
                      onPressed: onCancel,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(44, 30),
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        foregroundColor: Colors.white,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('Cancel', style: TextStyle(fontSize: 11)),
                    )
                  else if (uploadFailed && onRetry != null)
                    TextButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh_rounded, size: 15),
                      label: const Text('Retry', style: TextStyle(fontSize: 11)),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(50, 30),
                        padding: const EdgeInsets.symmetric(horizontal: 7),
                        foregroundColor: const Color(0xFFB7D7FF),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                ],
              ),
              if (isUploading) ...[
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: safeProgress,
                    minHeight: 3,
                    backgroundColor: Colors.white24,
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color(0xFF8FC5FF),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
