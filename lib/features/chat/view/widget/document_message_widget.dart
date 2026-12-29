import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_file/open_file.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';
import 'package:telware_cross_platform/core/services/zenora_auto_download_coordinator.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_telegram_media_action.dart';

class DocumentMessageWidget extends StatefulWidget {
  final String messageKey;
  final String? filePath;
  final String? fileName;
  final int? sizeBytes;
  final void Function(String?) onDownloadTap;
  final String? url;
  final void Function() openOptions;
  final bool isUploading;
  final bool autoDownloadEligible;
  final double uploadProgress;
  final bool uploadFailed;
  final String? uploadError;
  final VoidCallback? onCancelUpload;
  final VoidCallback? onRetryUpload;

  const DocumentMessageWidget({
    super.key,
    required this.messageKey,
    this.filePath,
    this.fileName,
    this.sizeBytes,
    required this.openOptions,
    required this.onDownloadTap,
    this.url,
    this.isUploading = false,
    this.autoDownloadEligible = false,
    this.uploadProgress = 0,
    this.uploadFailed = false,
    this.uploadError,
    this.onCancelUpload,
    this.onRetryUpload,
  });

  @override
  DocumentMessageWidgetState createState() => DocumentMessageWidgetState();
}

class DocumentMessageWidgetState extends State<DocumentMessageWidget> with WidgetsBindingObserver {
  String? _localPath;
  bool _isDownloading = false;
  bool _downloadFailed = false;
  double? _downloadProgress;
  static const MethodChannel _installPackagesChannel =
      MethodChannel('zenora/install_packages');
  String? _pendingApkInstallPath;
  bool _checkingPendingApkInstall = false;

  String get _cacheKey => 'document_${widget.messageKey}';
  String get _fileName {
    final name = (widget.fileName ?? '').trim();
    return name.isEmpty ? 'Document' : name;
  }

  bool get _hasLocalFile {
    final path = (_localPath ?? widget.filePath ?? '').trim();
    return path.isNotEmpty && File(path).existsSync();
  }

  String? get _availableLocalPath {
    final path = (_localPath ?? widget.filePath ?? '').trim();
    return path.isNotEmpty && File(path).existsSync() ? path : null;
  }

  int get _knownSizeBytes {
    final localPath = _availableLocalPath;
    if (localPath != null) {
      try {
        return File(localPath).lengthSync();
      } catch (_) {}
    }
    return widget.sizeBytes ?? 0;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final initialPath = (widget.filePath ?? '').trim();
    if (initialPath.isNotEmpty && File(initialPath).existsSync()) {
      _localPath = initialPath;
    } else {
      unawaited(_restoreCachedFile().then((_) => _scheduleAutoDownload()));
    }
  }

  void _scheduleAutoDownload() {
    if (!widget.autoDownloadEligible || widget.isUploading || widget.uploadFailed ||
        _hasLocalFile || (widget.url ?? '').trim().isEmpty) return;
    var downloadStarted = false;
    unawaited(ZenoraAutoDownloadCoordinator.instance.schedule(
      cacheKey: _cacheKey,
      mediaType: 'file',
      sizeBytes: widget.sizeBytes ?? 0,
      isMounted: () => downloadStarted || (mounted && widget.autoDownloadEligible),
      // The central scanner and this bubble share one transfer key. Do not
      // attach a second downloader to the same in-flight queue item.
      attachToExisting: false,
      download: () async {
        downloadStarted = true;
        await _downloadAutomatically();
      },
      cancel: () => ZenoraMediaTransferManager.instance.cancel(_cacheKey),
    ));
  }

  Future<void> _downloadAutomatically() async {
    if (_hasLocalFile) return;
    await _downloadOrOpen();
    if (!_hasLocalFile) throw StateError('Automatic document download did not complete.');
  }

  @override
  void didUpdateWidget(covariant DocumentMessageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final identityChanged = oldWidget.messageKey != widget.messageKey ||
        oldWidget.url != widget.url;
    if (identityChanged && _isDownloading) {
      ZenoraMediaTransferManager.instance.cancel('document_${oldWidget.messageKey}');
    }
    if (identityChanged || oldWidget.filePath != widget.filePath) {
      final path = (widget.filePath ?? '').trim();
      _localPath = path.isNotEmpty && File(path).existsSync() ? path : null;
      _isDownloading = false;
      _downloadFailed = false;
      _downloadProgress = null;
      if (_localPath == null) {
        unawaited(_restoreCachedFile().then((_) => _scheduleAutoDownload()));
      }
    }
    if (!oldWidget.autoDownloadEligible && widget.autoDownloadEligible) {
      _scheduleAutoDownload();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _pendingApkInstallPath != null) {
      unawaited(_resumePendingApkInstall());
    }
  }

  bool _isApkFile(String path) {
    return path.trim().toLowerCase().endsWith('.apk') ||
        _fileName.toLowerCase().endsWith('.apk');
  }

  Future<void> _restoreCachedFile() async {
    final url = (widget.url ?? '').trim();
    if (url.isEmpty) return;
    try {
      final path = await ZenoraApiClient.instance.cachedProtectedMediaPath(
        url: url,
        cacheKey: _cacheKey,
        fileName: _fileName,
      );
      if (!mounted || path == null) return;
      setState(() => _localPath = path);
    } catch (error) {
      debugPrint('Zenora document cache lookup failed: $error');
    }
  }

  Future<void> _openFile(String path) async {
    if (_isApkFile(path) && Platform.isAndroid) {
      await _openApkFile(path);
      return;
    }
    final result = await OpenFile.open(path);
    if (result.type != ResultType.done && mounted) {
      showToastMessage(result.message.isEmpty
          ? 'Could not open this file.'
          : result.message);
    }
  }

  Future<bool> _canInstallApkFromThisApp() async {
    return await _installPackagesChannel.invokeMethod<bool>(
          'canRequestInstallPackages',
        ) ??
        false;
  }

  Future<void> _launchApkInstaller(String path) async {
    final file = File(path);
    if (!await file.exists() || await file.length() <= 0) {
      if (mounted) showToastMessage('The downloaded APK is missing or empty.');
      return;
    }
    final result = await OpenFile.open(
      path,
      type: 'application/vnd.android.package-archive',
    );
    if (result.type != ResultType.done && mounted) {
      showToastMessage(result.message.isEmpty
          ? 'Could not start the Android package installer.'
          : result.message);
    }
  }

  Future<void> _openApkFile(String path) async {
    try {
      if (await _canInstallApkFromThisApp()) {
        await _launchApkInstaller(path);
        return;
      }

      _pendingApkInstallPath = path;
      await _installPackagesChannel.invokeMethod<void>(
        'openManageUnknownAppSources',
      );
      if (mounted) {
        showToastMessage(
          'Allow Zenora chat to install apps, then return here to continue.',
        );
      }
    } on PlatformException catch (error) {
      _pendingApkInstallPath = null;
      if (mounted) {
        showToastMessage(
          error.message ?? 'Could not open Android install-source settings.',
        );
      }
    } catch (error) {
      _pendingApkInstallPath = null;
      if (mounted) showToastMessage('Could not open this APK: $error');
    }
  }

  Future<void> _resumePendingApkInstall() async {
    if (_checkingPendingApkInstall) return;
    final path = _pendingApkInstallPath;
    if (path == null) return;

    _checkingPendingApkInstall = true;
    try {
      if (!await _canInstallApkFromThisApp()) {
        _pendingApkInstallPath = null;
        if (mounted) {
          showToastMessage(
            'Install permission is still disabled. Enable it in Android Settings and tap the APK again.',
          );
        }
        return;
      }

      _pendingApkInstallPath = null;
      await _launchApkInstaller(path);
    } on PlatformException catch (error) {
      _pendingApkInstallPath = null;
      if (mounted) {
        showToastMessage(error.message ?? 'Could not verify APK install permission.');
      }
    } finally {
      _checkingPendingApkInstall = false;
    }
  }

  void _handlePrimaryTap() {
    if (widget.isUploading) {
      widget.onCancelUpload?.call();
      return;
    }
    if (widget.uploadFailed) {
      widget.onRetryUpload?.call();
      return;
    }
    if (_isDownloading) {
      ZenoraMediaTransferManager.instance.cancel(_cacheKey);
      return;
    }
    unawaited(_downloadOrOpen());
  }

  Future<void> _downloadOrOpen() async {
    final localPath = _availableLocalPath;
    if (localPath != null) {
      await _openFile(localPath);
      return;
    }

    final url = (widget.url ?? '').trim();
    if (url.isEmpty) {
      showToastMessage('File download link is unavailable.');
      return;
    }
    if (_isDownloading) {
      ZenoraMediaTransferManager.instance.cancel(_cacheKey);
      return;
    }

    setState(() {
      _isDownloading = true;
      _downloadFailed = false;
      _downloadProgress = null;
    });
    try {
      final path = await ZenoraMediaTransferManager.instance.download(
        url: url,
        fileName: _fileName,
        cacheKey: _cacheKey,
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
      final file = File(path);
      if (!await file.exists() || await file.length() <= 0) {
        throw StateError('The downloaded file is empty.');
      }
      setState(() {
        _localPath = path;
        _isDownloading = false;
        _downloadFailed = false;
        _downloadProgress = null;
      });
      widget.onDownloadTap(path);
    } catch (error) {
      if (!mounted) return;
      final cancelled =
          error is DioException && error.type == DioExceptionType.cancel;
      setState(() {
        _isDownloading = false;
        _downloadFailed = !cancelled;
        _downloadProgress = null;
      });
      if (!cancelled) {
        debugPrint('Zenora document download failed: $error');
        showToastMessage('Download failed. Tap to retry.');
      }
    }
  }

  String _formatSize(int bytes) {
    if (bytes <= 0) return '';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  Widget _transferControl() {
    final uploading = widget.isUploading;
    final downloading = _isDownloading;
    final failed = widget.uploadFailed || _downloadFailed;
    final local = _hasLocalFile;
    final progress = uploading ? widget.uploadProgress : _downloadProgress;
    final active = uploading || downloading;

    return Material(
      color: const Color(0xAA111923),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: _handlePrimaryTap,
        child: SizedBox(
          width: 52,
          height: 52,
          child: Center(
            child: ZenoraTelegramMediaActionIcon(
              icon: active
                  ? ZenoraTelegramMediaActionType.cancel
                  : failed
                      ? ZenoraTelegramMediaActionType.retry
                      : local
                          ? ZenoraTelegramMediaActionType.file
                          : ZenoraTelegramMediaActionType.download,
              size: 52,
              glyphSize: 25,
              showProgress: active,
              progress: progress != null && progress > 0 ? progress : null,
              strokeWidth: 2.8,
              trackColor: Colors.white24,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = _formatSize(_knownSizeBytes);
    final status = widget.isUploading
        ? 'Uploading...'
        : _isDownloading
            ? 'Downloading...'
            : widget.uploadFailed
                ? 'Upload failed · Tap to retry'
                : _downloadFailed
                    ? 'Download failed · Tap to retry'
                    : size.isEmpty
                        ? 'File'
                        : size;

    return GestureDetector(
      key: GlobalKeyCategoryManager.addKey('openDocumentMessageButton'),
      onTap: _handlePrimaryTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _transferControl(),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _fileName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  status,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: (widget.uploadFailed || _downloadFailed)
                        ? Colors.redAccent.shade100
                        : Colors.white70,
                    fontSize: 12,
                  ),
                ),
                if ((widget.uploadError ?? '').trim().isNotEmpty &&
                    widget.uploadFailed)
                  Text(
                    widget.uploadError!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 10,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'File options',
            onPressed: widget.openOptions,
            icon: const Icon(Icons.more_vert, color: Colors.white),
          ),
        ],
      ),
    );
  }
}
