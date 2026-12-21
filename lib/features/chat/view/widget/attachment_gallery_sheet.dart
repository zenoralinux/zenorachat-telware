import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mime/mime.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_music_playback_service.dart';

enum _AttachmentGallerySendAction { asFile, withoutGrouping }
enum _AttachmentTab { gallery, music, files }

class GalleryCapturedMedia {
  const GalleryCapturedMedia({
    required this.path,
    required this.fileName,
    required this.contentType,
    this.durationSeconds = 0,
  });

  final String path;
  final String fileName;
  final String contentType;
  final int durationSeconds;
}

class AttachmentLocalFile {
  const AttachmentLocalFile({
    required this.path,
    required this.fileName,
    required this.mime,
    required this.sizeBytes,
    this.durationSeconds = 0,
    this.isMusic = false,
    this.title = '',
    this.artist = '',
  });

  final String path;
  final String fileName;
  final String mime;
  final int sizeBytes;
  final int durationSeconds;
  final bool isMusic;
  final String title;
  final String artist;
}

class AttachmentGalleryResult {
  const AttachmentGalleryResult({
    required this.assets,
    required this.caption,
    this.capturedMedia = const <GalleryCapturedMedia>[],
    this.localFiles = const <AttachmentLocalFile>[],
    this.sendAsFile = false,
    this.sendWithoutGrouping = false,
  });

  final List<AssetEntity> assets;
  final List<GalleryCapturedMedia> capturedMedia;
  final List<AttachmentLocalFile> localFiles;
  final String caption;
  final bool sendAsFile;
  final bool sendWithoutGrouping;
}

Future<AttachmentGalleryResult?> showZenoraAttachmentGallery(
  BuildContext context,
) {
  return showModalBottomSheet<AttachmentGalleryResult>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black54,
    enableDrag: true,
    builder: (_) => const AttachmentGallerySheet(),
  );
}

/// An in-app gallery picker. The sheet owns only browsing and selection;
/// the existing chat composer remains responsible for sending media.
class AttachmentGallerySheet extends StatefulWidget {
  const AttachmentGallerySheet({super.key});

  @override
  State<AttachmentGallerySheet> createState() => _AttachmentGallerySheetState();
}

class _AttachmentGallerySheetState extends State<AttachmentGallerySheet>
    with WidgetsBindingObserver {
  static const int _pageSize = 60;
  static const int _maxSelection = 10;
  static final FilterOptionGroup _galleryFilter = FilterOptionGroup(
    imageOption: const FilterOption(),
    videoOption: const FilterOption(),
    orders: <OrderOption>[
      OrderOption(type: OrderOptionType.createDate, asc: false),
    ],
  );

  static const MethodChannel _localMediaChannel =
      MethodChannel('zenora/local_media');
  static const int _musicPageSize = 60;
  static const int _recentFilesLimit = 20;
  static const String _previewRoomId = '__attachment_preview__';

  final TextEditingController _captionController = TextEditingController();
  final TextEditingController _musicSearchController = TextEditingController();
  final ZenoraMusicPlaybackService _musicPlayback =
      ZenoraMusicPlaybackService.instance;
  final Map<String, Future<Uint8List?>> _thumbnailCache =
      <String, Future<Uint8List?>>{};

  List<AssetPathEntity> _albums = <AssetPathEntity>[];
  AssetPathEntity? _selectedAlbum;
  List<AssetEntity> _assets = <AssetEntity>[];
  final List<AssetEntity> _selectedAssets = <AssetEntity>[];
  final List<GalleryCapturedMedia> _capturedMedia =
      <GalleryCapturedMedia>[];
  final List<AssetEntity> _musicAssets = <AssetEntity>[];
  final List<AssetEntity> _selectedMusicAssets = <AssetEntity>[];
  final List<AttachmentLocalFile> _selectedFiles = <AttachmentLocalFile>[];
  final List<AttachmentLocalFile> _recentFiles = <AttachmentLocalFile>[];
  final Map<String, Future<File?>> _musicFileCache = <String, Future<File?>>{};
  final Map<String, Future<Map<String, dynamic>>> _musicMetadataFutures =
      <String, Future<Map<String, dynamic>>>{};
  final Map<String, Map<String, dynamic>> _musicMetadata =
      <String, Map<String, dynamic>>{};
  Directory? _recentFilesDirectory;
  AssetPathEntity? _allMusicAlbum;
  _AttachmentTab _activeTab = _AttachmentTab.gallery;
  String _musicQuery = '';
  int _musicPage = 0;
  bool _musicLoading = false;
  bool _musicLoadingMore = false;
  bool _musicHasMore = false;
  bool _musicPermissionDenied = false;
  String? _musicError;
  bool _isPickingFiles = false;
  List<CameraDescription> _availableCameras = <CameraDescription>[];
  CameraController? _cameraPreviewController;
  bool _cameraInitializing = false;
  bool _cameraAvailable = false;
  bool _handedOffCapturedMedia = false;

  int get _gallerySelectionCount =>
      _selectedAssets.length + _capturedMedia.length;
  int get _selectedCount => _gallerySelectionCount +
      _selectedMusicAssets.length + _selectedFiles.length;
  bool get _showCameraTile =>
      _cameraAvailable && (_selectedAlbum == null || _selectedAlbum!.isAll);

  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _permissionDenied = false;
  bool _hasMore = false;
  String? _error;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadGallery());
    unawaited(_loadRecentFiles());
    unawaited(_loadCameraPreview());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final camera = _cameraPreviewController;
    _cameraPreviewController = null;
    if (camera != null) unawaited(camera.dispose());
    if (!_handedOffCapturedMedia) {
      for (final item in _capturedMedia) {
        unawaited(_deleteCapturedFile(item.path));
      }
    }
    _captionController.dispose();
    _musicSearchController.dispose();
    unawaited(_musicPlayback.stopLocalPreview());
    super.dispose();
  }

  Future<void> _deleteCapturedFile(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (error) {
      debugPrint('Gallery capture cleanup failed: $error');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_disposeCameraPreview());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_loadCameraPreview());
    }
  }

  Future<void> _loadCameraPreview() async {
    if (_cameraInitializing ||
        _cameraPreviewController?.value.isInitialized == true) {
      return;
    }
    _cameraInitializing = true;
    CameraController? next;
    try {
      var permission = await Permission.camera.status;
      if (!permission.isGranted) permission = await Permission.camera.request();
      if (!permission.isGranted) {
        if (mounted) setState(() => _cameraAvailable = false);
        return;
      }

      _availableCameras = await availableCameras();
      if (_availableCameras.isEmpty) {
        if (mounted) setState(() => _cameraAvailable = false);
        return;
      }
      final rear = _availableCameras.where(
        (camera) => camera.lensDirection == CameraLensDirection.back,
      );
      final selected = rear.isNotEmpty ? rear.first : _availableCameras.first;
      next = CameraController(
        selected,
        ResolutionPreset.low,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await next.initialize();
      if (!mounted) {
        await next.dispose();
        return;
      }
      setState(() {
        _cameraPreviewController = next;
        _cameraAvailable = true;
      });
    } catch (error) {
      debugPrint('Gallery camera preview unavailable: $error');
      if (mounted) setState(() => _cameraAvailable = false);
      if (next != null && !identical(next, _cameraPreviewController)) {
        await next.dispose();
      }
    } finally {
      _cameraInitializing = false;
    }
  }

  Future<void> _disposeCameraPreview() async {
    final camera = _cameraPreviewController;
    _cameraPreviewController = null;
    if (mounted) setState(() => _cameraAvailable = false);
    if (camera != null) {
      try {
        await camera.dispose();
      } catch (error) {
        debugPrint('Gallery camera preview dispose failed: $error');
      }
    }
  }

  Future<void> _openCameraCapture() async {
    if (_cameraInitializing) return;
    try {
      final cameras = _availableCameras.isNotEmpty
          ? _availableCameras
          : await availableCameras();
      if (cameras.isEmpty || !mounted) return;

      await _disposeCameraPreview();
      if (!mounted) return;

      final captured =
          await Navigator.of(context).push<GalleryCapturedMedia>(
        MaterialPageRoute<GalleryCapturedMedia>(
          fullscreenDialog: true,
          builder: (_) => _AttachmentGalleryCameraPage(cameras: cameras),
        ),
      );
      if (!mounted) {
        if (captured != null) await _deleteCapturedFile(captured.path);
        return;
      }
      if (captured != null) {
        if (_selectedCount >= _maxSelection) {
          await _deleteCapturedFile(captured.path);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('You can select up to 10 items.')),
          );
        } else {
          setState(() => _capturedMedia.add(captured));
        }
      }
    } catch (error) {
      debugPrint('Could not open gallery camera: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Camera could not be opened.')),
        );
      }
    } finally {
      if (mounted) unawaited(_loadCameraPreview());
    }
  }

  Future<void> _loadGallery() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _permissionDenied = false;
        _error = null;
      });
    }

    try {
      final permission = await PhotoManager.requestPermissionExtend();
      if (!permission.isAuth && !permission.hasAccess) {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _permissionDenied = true;
          _assets = <AssetEntity>[];
        });
        return;
      }

      final albums = await PhotoManager.getAssetPathList(
        type: RequestType.common,
        hasAll: true,
        filterOption: _galleryFilter,
      );
      if (!mounted) return;

      if (albums.isEmpty) {
        setState(() {
          _albums = <AssetPathEntity>[];
          _selectedAlbum = null;
          _assets = <AssetEntity>[];
          _hasMore = false;
          _isLoading = false;
        });
        return;
      }

      final allAlbum = albums.where((album) => album.isAll);
      final preferredAlbum = allAlbum.isNotEmpty ? allAlbum.first : albums.first;
      final assets = await preferredAlbum.getAssetListPaged(
        page: 0,
        size: _pageSize,
      );
      final assetCount = await preferredAlbum.assetCountAsync;
      if (!mounted) return;

      setState(() {
        _albums = albums;
        _selectedAlbum = preferredAlbum;
        _assets = assets;
        _page = 0;
        _hasMore = assets.length < assetCount;
        _isLoading = false;
      });
    } catch (error, stackTrace) {
      debugPrint('Attachment gallery load failed: $error\n$stackTrace');
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = 'Could not load your gallery. Please try again.';
      });
    }
  }

  Future<void> _selectAlbum(AssetPathEntity album) async {
    if (_isLoading || _isLoadingMore || album.id == _selectedAlbum?.id) {
      return;
    }
    setState(() {
      _selectedAlbum = album;
      _assets = <AssetEntity>[];
      _page = 0;
      _hasMore = true;
      _isLoading = true;
      _error = null;
      _thumbnailCache.clear();
    });

    try {
      final assets = await album.getAssetListPaged(page: 0, size: _pageSize);
      final assetCount = await album.assetCountAsync;
      if (!mounted || _selectedAlbum?.id != album.id) return;
      setState(() {
        _assets = assets;
        _hasMore = assets.length < assetCount;
        _isLoading = false;
      });
    } catch (error, stackTrace) {
      debugPrint('Attachment album load failed: $error\n$stackTrace');
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = 'Could not open this album. Please try again.';
      });
    }
  }

  Future<void> _loadMore() async {
    final album = _selectedAlbum;
    if (album == null ||
        _isLoading ||
        _isLoadingMore ||
        !_hasMore ||
        _assets.isEmpty) {
      return;
    }

    setState(() => _isLoadingMore = true);
    final nextPage = _page + 1;
    try {
      final nextAssets = await album.getAssetListPaged(
        page: nextPage,
        size: _pageSize,
      );
      final assetCount = await album.assetCountAsync;
      if (!mounted || _selectedAlbum?.id != album.id) return;
      setState(() {
        _page = nextPage;
        _assets = <AssetEntity>[..._assets, ...nextAssets];
        _hasMore = _assets.length < assetCount && nextAssets.isNotEmpty;
        _isLoadingMore = false;
      });
    } catch (error, stackTrace) {
      debugPrint('Attachment gallery pagination failed: $error\n$stackTrace');
      if (mounted) setState(() => _isLoadingMore = false);
    }
  }

  Future<Uint8List?> _thumbnailFor(AssetEntity asset) {
    return _thumbnailCache.putIfAbsent(
      asset.id,
      () => asset.thumbnailDataWithSize(
        const ThumbnailSize.square(320),
        quality: 78,
      ),
    );
  }

  void _toggleSelection(AssetEntity asset) {
    final selectedIndex =
        _selectedAssets.indexWhere((item) => item.id == asset.id);
    if (selectedIndex >= 0) {
      setState(() => _selectedAssets.removeAt(selectedIndex));
      return;
    }

    if (_selectedAssets.length >= _maxSelection) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('You can select up to 10 items.')),
      );
      return;
    }

    setState(() => _selectedAssets.add(asset));
  }

  void _removeSelection(AssetEntity asset) {
    setState(() {
      _selectedAssets.removeWhere((item) => item.id == asset.id);
    });
  }

  void _removeCapturedSelection(GalleryCapturedMedia item) {
    setState(() => _capturedMedia.remove(item));
    unawaited(_deleteCapturedFile(item.path));
  }

  String _durationLabel(int seconds) {
    final minutes = seconds ~/ 60;
    final remainingSeconds = seconds % 60;
    final paddedSeconds = remainingSeconds.toString().padLeft(2, '0');
    return '$minutes:$paddedSeconds';
  }


  Future<Directory> _ensureRecentFilesDirectory() async {
    final cached = _recentFilesDirectory;
    if (cached != null) return cached;
    final support = await getApplicationSupportDirectory();
    final directory = Directory('${support.path}/zenora_recent_files');
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    _recentFilesDirectory = directory;
    return directory;
  }

  Future<void> _loadRecentFiles() async {
    try {
      final directory = await _ensureRecentFilesDirectory();
      final index = File('${directory.path}/index.json');
      if (!await index.exists()) return;
      final decoded = jsonDecode(await index.readAsString());
      if (decoded is! List) return;
      final loaded = <AttachmentLocalFile>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final row = Map<String, dynamic>.from(item);
        final path = (row['path'] ?? '').toString();
        if (path.isEmpty || !await File(path).exists()) continue;
        final size = int.tryParse((row['sizeBytes'] ?? 0).toString()) ?? 0;
        loaded.add(AttachmentLocalFile(
          path: path,
          fileName: (row['fileName'] ?? File(path).uri.pathSegments.last).toString(),
          mime: (row['mime'] ?? 'application/octet-stream').toString(),
          sizeBytes: size,
        ));
        if (loaded.length >= _recentFilesLimit) break;
      }
      if (mounted) setState(() {
        _recentFiles
          ..clear()
          ..addAll(loaded);
      });
    } catch (error) {
      debugPrint('Recent attachment files could not be loaded: $error');
    }
  }

  Future<void> _persistRecentFiles() async {
    try {
      final directory = await _ensureRecentFilesDirectory();
      final index = File('${directory.path}/index.json');
      final rows = _recentFiles.map((item) => <String, dynamic>{
        'path': item.path,
        'fileName': item.fileName,
        'mime': item.mime,
        'sizeBytes': item.sizeBytes,
      }).toList(growable: false);
      await index.writeAsString(jsonEncode(rows), flush: true);
    } catch (error) {
      debugPrint('Recent attachment files could not be saved: $error');
    }
  }

  String _safeLocalFileName(String name) {
    final cleaned = name
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    return cleaned.isEmpty ? 'attachment' : cleaned;
  }

  Future<File?> _copyPlatformFile(PlatformFile picked) async {
    final directory = await _ensureRecentFilesDirectory();
    final safeName = _safeLocalFileName(picked.name);
    final target = File(
      '${directory.path}/${DateTime.now().microsecondsSinceEpoch}_$safeName',
    );
    final sourcePath = (picked.path ?? '').trim();
    if (sourcePath.isNotEmpty) {
      final source = File(sourcePath);
      if (await source.exists()) {
        await source.copy(target.path);
      }
    }
    if (!await target.exists() || await target.length() <= 0) {
      final stream = picked.readStream;
      if (stream != null) {
        final sink = target.openWrite();
        try {
          await sink.addStream(stream);
          await sink.flush();
        } finally {
          await sink.close();
        }
      } else if (picked.bytes != null && picked.bytes!.isNotEmpty) {
        await target.writeAsBytes(picked.bytes!, flush: true);
      }
    }
    if (!await target.exists() || await target.length() <= 0) {
      try { await target.delete(); } catch (_) {}
      return null;
    }
    return target;
  }

  Future<void> _pickInternalStorageFiles() async {
    if (_isPickingFiles || _selectedCount >= _maxSelection) return;
    setState(() => _isPickingFiles = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowMultiple: true,
        withData: false,
        withReadStream: true,
      );
      if (result == null || result.files.isEmpty || !mounted) return;
      final added = <AttachmentLocalFile>[];
      for (final picked in result.files) {
        if (_selectedCount + added.length >= _maxSelection) break;
        try {
          final file = await _copyPlatformFile(picked);
          if (file == null) continue;
          final size = await file.length();
          final mime = (lookupMimeType(picked.name) ?? 'application/octet-stream')
              .toLowerCase();
          final local = AttachmentLocalFile(
            path: file.path,
            fileName: picked.name.trim().isEmpty
                ? file.uri.pathSegments.last
                : picked.name,
            mime: mime,
            sizeBytes: size,
          );
          added.add(local);
          _recentFiles.removeWhere((item) => item.path == local.path);
          _recentFiles.insert(0, local);
        } catch (error) {
          debugPrint('Could not prepare picked attachment ${picked.name}: $error');
        }
      }
      if (added.isNotEmpty && mounted) {
        setState(() {
          for (final item in added) {
            if (!_selectedFiles.any((existing) => existing.path == item.path)) {
              _selectedFiles.add(item);
            }
          }
          if (_recentFiles.length > _recentFilesLimit) {
            _recentFiles.removeRange(_recentFilesLimit, _recentFiles.length);
          }
        });
        await _persistRecentFiles();
      }
      if (added.isEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No readable files were selected.')),
        );
      }
    } catch (error) {
      debugPrint('Android file picker failed: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open Internal Storage.')),
        );
      }
    } finally {
      if (mounted) setState(() => _isPickingFiles = false);
    }
  }

  Future<File?> _musicFileFor(AssetEntity asset) {
    return _musicFileCache.putIfAbsent(
      asset.id,
      () => asset.loadFile(isOrigin: true),
    );
  }

  Future<Map<String, dynamic>> _musicMetadataFor(AssetEntity asset) {
    return _musicMetadataFutures.putIfAbsent(asset.id, () async {
      final file = await _musicFileFor(asset);
      final fallbackName = (asset.title ?? '').trim().isNotEmpty
          ? asset.title!.trim()
          : (file?.uri.pathSegments.isNotEmpty == true
              ? file!.uri.pathSegments.last
              : 'Music');
      Map<String, dynamic> native = <String, dynamic>{};
      if (file != null && await file.exists() && Platform.isAndroid) {
        try {
          native = await _localMediaChannel.invokeMapMethod<String, dynamic>(
                'extractAudioMetadata',
                <String, dynamic>{'path': file.path},
              ) ??
              <String, dynamic>{};
        } catch (error) {
          debugPrint('Local music tags unavailable for $fallbackName: $error');
        }
      }
      final artwork = native['artwork'];
      final metadata = <String, dynamic>{
        'title': (native['title'] ?? '').toString().trim().isNotEmpty
            ? native['title'].toString().trim()
            : fallbackName.replaceFirst(RegExp(r'\.[^.]+
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Gallery',
              style: TextStyle(
                color: Palette.primaryText,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          PopupMenuButton<AssetPathEntity>(
            enabled: !_isLoading && _albums.isNotEmpty,
            color: Palette.trinary,
            tooltip: 'Select folder',
            onSelected: (album) => unawaited(_selectAlbum(album)),
            itemBuilder: (context) => _albums
                .map(
                  (album) => PopupMenuItem<AssetPathEntity>(
                    value: album,
                    child: Row(
                      children: [
                        Icon(
                          album.isAll ? Icons.photo_library_outlined : Icons.folder_outlined,
                          size: 19,
                          color: album.id == _selectedAlbum?.id
                              ? Palette.accent
                              : Palette.accentText,
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            album.isAll ? 'Gallery' : album.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (album.id == _selectedAlbum?.id) ...[
                          const SizedBox(width: 8),
                          const Icon(Icons.check_rounded, size: 17, color: Palette.accent),
                        ],
                      ],
                    ),
                  ),
                )
                .toList(),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: Palette.background,
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.folder_open_rounded, color: Palette.accent, size: 17),
                  SizedBox(width: 6),
                  Text(
                    'Select folder',
                    style: TextStyle(
                      color: Palette.primaryText,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  SizedBox(width: 2),
                  Icon(Icons.keyboard_arrow_down_rounded, color: Palette.accentText, size: 17),
                ],
              ),
            ),
          ),
          PopupMenuButton<_AttachmentGallerySendAction>(
            tooltip: 'More send options',
            enabled: !_isLoading && _selectedCount > 0,
            position: PopupMenuPosition.under,
            offset: const Offset(0, 7),
            elevation: 12,
            color: Palette.trinary,
            constraints: const BoxConstraints(minWidth: 224),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Palette.quaternary, width: 0.8),
            ),
            onSelected: (action) {
              switch (action) {
                case _AttachmentGallerySendAction.asFile:
                  _submitSelection(sendAsFile: true);
                  break;
                case _AttachmentGallerySendAction.withoutGrouping:
                  _submitSelection(sendWithoutGrouping: true);
                  break;
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem<_AttachmentGallerySendAction>(
                value: _AttachmentGallerySendAction.asFile,
                height: 50,
                child: const Row(
                  children: [
                    Icon(Icons.insert_drive_file_outlined, size: 20, color: Palette.accentText),
                    SizedBox(width: 12),
                    Text(
                      'Send as file',
                      style: TextStyle(color: Palette.primaryText, fontSize: 14),
                    ),
                  ],
                ),
              ),
              PopupMenuItem<_AttachmentGallerySendAction>(
                value: _AttachmentGallerySendAction.withoutGrouping,
                enabled: _selectedCount > 1,
                height: 50,
                child: const Row(
                  children: [
                    Icon(Icons.layers_clear_outlined, size: 20, color: Palette.accentText),
                    SizedBox(width: 12),
                    Text(
                      'Send without grouping',
                      style: TextStyle(color: Palette.primaryText, fontSize: 14),
                    ),
                  ],
                ),
              ),
            ],
            child: const SizedBox(
              width: 40,
              height: 40,
              child: Icon(Icons.more_vert_rounded, color: Palette.accentText, size: 23),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.photo_library_outlined,
              size: 44,
              color: Palette.accentText,
            ),
            const SizedBox(height: 14),
            const Text(
              'Allow photo access to browse your gallery',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Palette.primaryText,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Your photos and videos stay on your device until you send them.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Palette.accentText, fontSize: 12),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: () async {
                await PhotoManager.openSetting();
                if (mounted) await _loadGallery();
              },
              style: FilledButton.styleFrom(
                backgroundColor: Palette.accent,
                foregroundColor: Palette.background,
              ),
              child: const Text('Open settings'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.refresh_rounded,
                color: Palette.accentText, size: 34),
            const SizedBox(height: 10),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Palette.accentText),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => unawaited(_loadGallery()),
              child: const Text('Try again'),
            ),
          ],
        ),
      );
    }

    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.photo_library_outlined,
              color: Palette.accentText, size: 38),
          SizedBox(height: 10),
          Text('No photos or videos yet',
              style: TextStyle(color: Palette.accentText)),
        ],
      ),
    );
  }

  Widget _buildCameraCell() {
    final camera = _cameraPreviewController;
    return GestureDetector(
      onTap: _openCameraCapture,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(color: Palette.background),
            if (camera?.value.isInitialized == true)
              CameraPreview(camera!)
            else
              const Center(
                child: Icon(Icons.camera_alt_rounded,
                    color: Palette.accentText, size: 34),
              ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black54],
                ),
              ),
            ),
            const Positioned(
              left: 9,
              bottom: 9,
              child: Row(
                children: [
                  Icon(Icons.camera_alt_rounded, color: Colors.white, size: 16),
                  SizedBox(width: 5),
                  Text(
                    'Camera',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMediaCell(AssetEntity asset) {
    final selectedIndex =
        _selectedAssets.indexWhere((item) => item.id == asset.id);
    final isSelected = selectedIndex >= 0;

    return GestureDetector(
      onTap: () => _toggleSelection(asset),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(color: Palette.quaternary),
            FutureBuilder<Uint8List?>(
              future: _thumbnailFor(asset),
              builder: (context, snapshot) {
                final bytes = snapshot.data;
                if (bytes == null) {
                  return const Center(
                    child: Icon(Icons.image_outlined,
                        color: Palette.accentText, size: 24),
                  );
                }
                return Image.memory(
                  bytes,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  cacheWidth: 320,
                  cacheHeight: 320,
                );
              },
            ),
            if (asset.type == AssetType.video)
              Positioned(
                left: 6,
                bottom: 6,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.62),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.play_arrow_rounded,
                            color: Colors.white, size: 12),
                        Text(
                          _durationLabel(asset.duration),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (isSelected)
              ColoredBox(color: Colors.black.withValues(alpha: 0.18)),
            Positioned(
              top: 7,
              right: 7,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                width: 25,
                height: 25,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isSelected ? Palette.accent : Colors.black26,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white,
                    width: isSelected ? 0 : 1.5,
                  ),
                ),
                child: isSelected
                    ? Text(
                        '${selectedIndex + 1}',
                        style: const TextStyle(
                          color: Palette.background,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      )
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectionStrip() {
    if (_gallerySelectionCount == 0) return const SizedBox.shrink();

    return SizedBox(
      height: 72,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        scrollDirection: Axis.horizontal,
        itemCount: _gallerySelectionCount,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final isAsset = index < _selectedAssets.length;
          final childIndex = isAsset ? index : index - _selectedAssets.length;
          final asset = isAsset ? _selectedAssets[index] : null;
          final capture = isAsset ? null : _capturedMedia[childIndex];
          return SizedBox(
            width: 58,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox.expand(
                    child: asset != null
                        ? FutureBuilder<Uint8List?>(
                            future: _thumbnailFor(asset),
                            builder: (context, snapshot) {
                              final bytes = snapshot.data;
                              return bytes == null
                                  ? Container(color: Palette.quaternary)
                                  : Image.memory(bytes, fit: BoxFit.cover);
                            },
                          )
                        : capture!.contentType == 'video'
                            ? Container(
                                color: Palette.background,
                                child: const Center(
                                  child: Icon(Icons.videocam_rounded,
                                      color: Palette.primaryText, size: 27),
                                ),
                              )
                            : Image.file(
                                File(capture!.path),
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Container(
                                  color: Palette.quaternary,
                                  child: const Icon(Icons.image_outlined,
                                      color: Palette.accentText),
                                ),
                              ),
                  ),
                ),
                Positioned(
                  left: 3,
                  top: 3,
                  child: Container(
                    width: 19,
                    height: 19,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: Palette.accent,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${index + 1}',
                      style: const TextStyle(
                        color: Palette.background,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: -5,
                  top: -5,
                  child: GestureDetector(
                    onTap: () {
                      if (asset != null) {
                        _removeSelection(asset);
                      } else {
                        _removeCapturedSelection(capture!);
                      }
                    },
                    child: Container(
                      width: 21,
                      height: 21,
                      decoration: const BoxDecoration(
                        color: Palette.trinary,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.close_rounded,
                          color: Palette.primaryText, size: 15),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }


  Widget _buildMusicHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
      child: Container(
        height: 58,
        decoration: BoxDecoration(
          color: Palette.background,
          borderRadius: BorderRadius.circular(32),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Row(
          children: [
            const Icon(Icons.search_rounded,
                color: Palette.accentText, size: 23),
            const SizedBox(width: 14),
            Expanded(
              child: TextField(
                controller: _musicSearchController,
                onChanged: (value) => setState(() => _musicQuery = value),
                style: const TextStyle(
                  color: Palette.primaryText,
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
                cursorColor: Palette.accent,
                decoration: const InputDecoration(
                  hintText: 'Search music',
                  hintStyle: TextStyle(
                    color: Palette.accentText,
                    fontSize: 16,
                    fontWeight: FontWeight.w400,
                  ),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
            if (_musicQuery.isNotEmpty)
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded,
                    color: Palette.accentText, size: 19),
                onPressed: () {
                  _musicSearchController.clear();
                  setState(() => _musicQuery = '');
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMusicEmptyState({
    required IconData icon,
    required String title,
    String? subtitle,
    VoidCallback? onRetry,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 42, color: Palette.accentText),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Palette.primaryText,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Palette.accentText,
                  fontSize: 12,
                ),
              ),
            ],
            if (onRetry != null) ...[
              const SizedBox(height: 14),
              TextButton(
                onPressed: onRetry,
                child: const Text(
                  'Try Again',
                  style: TextStyle(color: Palette.accent),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMusicRow(AssetEntity asset) {
    final metadataFuture = _musicMetadataFor(asset);
    return FutureBuilder<Map<String, dynamic>>(
      future: metadataFuture,
      builder: (context, snapshot) {
        final metadata = snapshot.data ?? _musicMetadata[asset.id] ?? const <String, dynamic>{};
        final title = (metadata['title'] ?? asset.title ?? 'Music').toString();
        final artist = (metadata['artist'] ?? '').toString();
        final duration = (metadata['durationSeconds'] as int?) ?? asset.duration;
        final path = (metadata['path'] ?? '').toString();
        final fileName = (metadata['fileName'] ?? asset.title ?? 'music.audio').toString();
        final mime = (metadata['mime'] ?? asset.mimeType ?? 'audio/mpeg').toString();
        final artwork = metadata['artwork'];
        final isSelected = _selectedMusicAssets.any((item) => item.id == asset.id);
        final selectionIndex = _selectedMusicAssets.indexWhere((item) => item.id == asset.id);
        final track = ZenoraMusicTrack(
          id: 'local-${asset.id}',
          roomId: _previewRoomId,
          messageId: 'local-${asset.id}',
          title: title,
          artist: artist,
          fileName: fileName,
          downloadUrl: '',
          artworkUrl: '',
          mime: mime,
          sizeBytes: (metadata['sizeBytes'] as int?) ?? 0,
          durationSeconds: duration,
          filePath: path.isEmpty ? null : path,
        );

        return ValueListenableBuilder<ZenoraMusicTrack?>(
          valueListenable: _musicPlayback.currentTrackNotifier,
          builder: (context, currentTrack, _) {
            return StreamBuilder(
              stream: _musicPlayback.playerStateStream,
              builder: (context, playerSnapshot) {
                final isCurrent = currentTrack?.id == track.id;
                final isPlaying = isCurrent && _musicPlayback.isPlaying;
                return InkWell(
                  onTap: () => _toggleMusicSelection(asset),
                  child: Container(
                    color: isSelected
                        ? Palette.accent.withValues(alpha: 0.08)
                        : Colors.transparent,
                    padding: const EdgeInsets.fromLTRB(18, 9, 18, 9),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 58,
                          height: 58,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              ClipOval(
                                child: artwork is Uint8List
                                    ? Image.memory(
                                        artwork,
                                        width: 58,
                                        height: 58,
                                        fit: BoxFit.cover,
                                        gaplessPlayback: true,
                                      )
                                    : Container(
                                        width: 58,
                                        height: 58,
                                        color: Palette.quaternary,
                                        alignment: Alignment.center,
                                        child: const Icon(
                                          Icons.music_note_rounded,
                                          color: Palette.accentText,
                                          size: 29,
                                        ),
                                      ),
                              ),
                              Material(
                                color: Palette.accent,
                                shape: const CircleBorder(),
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: () async {
                                    try {
                                      final musicFile = await _musicFileFor(asset);
                                      if (musicFile == null) {
                                        throw StateError('Music file unavailable');
                                      }
                                      final actualPath = musicFile.path;
                                      final actualTrack = track.copyWith(filePath: actualPath);
                                      if (_musicPlayback.currentTrackNotifier.value?.id == track.id &&
                                          _musicPlayback.isPlaying) {
                                        await _musicPlayback.togglePlayback();
                                      } else {
                                        await _musicPlayback.playLocalPreview(
                                          actualTrack,
                                          actualPath,
                                        );
                                      }
                                    } catch (error) {
                                      debugPrint('Local music preview failed: $error');
                                      if (mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(
                                            content: Text('Could not play this music file.'),
                                          ),
                                        );
                                      }
                                    }
                                  },
                                  child: SizedBox(
                                    width: 34,
                                    height: 34,
                                    child: Icon(
                                      isPlaying
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                      color: Palette.background,
                                      size: 23,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Palette.primaryText,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${artist.isEmpty ? 'Unknown artist' : artist} • ${_durationLabel(duration)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Palette.accentText,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isSelected)
                          Container(
                            width: 25,
                            height: 25,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                              color: Palette.accent,
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              '${selectionIndex + 1}',
                              style: const TextStyle(
                                color: Palette.background,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          )
                        else
                          const SizedBox(width: 25, height: 25),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildMusicBody(ScrollController scrollController) {
    if (_musicPermissionDenied) {
      return _buildMusicEmptyState(
        icon: Icons.music_off_rounded,
        title: 'Music access is required',
        subtitle: 'Allow audio access to browse music stored on this device.',
        onRetry: () => unawaited(_loadMusic()),
      );
    }
    if (_musicError != null && _musicAssets.isEmpty) {
      return _buildMusicEmptyState(
        icon: Icons.error_outline_rounded,
        title: _musicError!,
        onRetry: () => unawaited(_loadMusic()),
      );
    }
    if (_musicLoading && _musicAssets.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(
          color: Palette.accent,
          strokeWidth: 2,
        ),
      );
    }
    final assets = _filteredMusicAssets;
    if (assets.isEmpty) {
      return _buildMusicEmptyState(
        icon: Icons.music_note_rounded,
        title: _musicQuery.isEmpty ? 'No music found' : 'No matching music',
        subtitle: _musicQuery.isEmpty
            ? 'Audio files stored on this device will appear here.'
            : 'Try a different title or artist.',
      );
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.extentAfter < 520 &&
            _musicHasMore &&
            !_musicLoadingMore &&
            _musicQuery.isEmpty) {
          unawaited(_loadMusic(loadMore: true));
        }
        return false;
      },
      child: ListView.builder(
        controller: scrollController,
        padding: const EdgeInsets.only(bottom: 6),
        itemCount: assets.length + (_musicLoadingMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= assets.length) {
            return const Padding(
              padding: EdgeInsets.all(14),
              child: Center(
                child: CircularProgressIndicator(
                  color: Palette.accent,
                  strokeWidth: 2,
                ),
              ),
            );
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildMusicRow(assets[index]),
              const Divider(
                height: 1,
                indent: 90,
                endIndent: 16,
                color: Palette.background,
              ),
            ],
          );
        },
      ),
    );
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '${bytes} B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  IconData _fileIcon(AttachmentLocalFile file) {
    final mime = file.mime.toLowerCase();
    final extension = file.fileName.toLowerCase().split('.').last;
    if (mime == 'application/pdf' || extension == 'pdf') return Icons.picture_as_pdf_rounded;
    if (mime.startsWith('image/')) return Icons.image_rounded;
    if (mime.startsWith('audio/')) return Icons.audio_file_rounded;
    if (mime.startsWith('video/')) return Icons.video_file_rounded;
    if (extension == 'zip' || extension == 'rar' || extension == '7z') return Icons.folder_zip_rounded;
    if (mime.contains('word') || extension == 'doc' || extension == 'docx') return Icons.description_rounded;
    if (mime.contains('sheet') || extension == 'xls' || extension == 'xlsx') return Icons.table_chart_rounded;
    return Icons.insert_drive_file_rounded;
  }

  Widget _buildFilesOption({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
        child: Row(
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              alignment: Alignment.center,
              child: Icon(icon, color: Colors.white, size: 27),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(
                    color: Palette.primaryText, fontSize: 17,
                    fontWeight: FontWeight.w700,
                  )),
                  const SizedBox(height: 4),
                  Text(subtitle, style: const TextStyle(
                    color: Palette.accentText, fontSize: 13,
                  )),
                ],
              ),
            ),
            if (title == 'Internal Storage' && _isPickingFiles)
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  color: Palette.accent,
                  strokeWidth: 2,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentFileRow(AttachmentLocalFile file) {
    final selected = _selectedFiles.any((item) => item.path == file.path);
    final color = file.mime.startsWith('audio/')
        ? Palette.accent
        : file.mime.startsWith('image/')
            ? const Color(0xFFE1B746)
            : const Color(0xFF61BD72);
    return InkWell(
      onTap: () => _toggleLocalFileSelection(file),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(_fileIcon(file), color: Colors.white, size: 28),
            ),
            const SizedBox(width: 15),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    file.fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Palette.primaryText,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _formatFileSize(file.sizeBytes),
                    style: const TextStyle(
                      color: Palette.accentText,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              const Icon(Icons.check_circle_rounded, color: Palette.accent)
            else
              const Icon(Icons.add_circle_outline_rounded, color: Palette.accentText),
          ],
        ),
      ),
    );
  }

  Widget _buildFilesBody(ScrollController scrollController) {
    return ListView(
      controller: scrollController,
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      children: [
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: Palette.background,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            children: [
              _buildFilesOption(
                icon: Icons.storage_rounded,
                color: const Color(0xFF61BD72),
                title: 'Internal Storage',
                subtitle: 'Browse your file system',
                onTap: () => unawaited(_pickInternalStorageFiles()),
              ),
              const Divider(height: 1, indent: 82, color: Palette.background),
              _buildFilesOption(
                icon: Icons.photo_library_rounded,
                color: const Color(0xFFE27DB2),
                title: 'Gallery',
                subtitle: 'To send images without compression',
                onTap: () => setState(() => _activeTab = _AttachmentTab.gallery),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 12),
          padding: const EdgeInsets.only(top: 17),
          decoration: BoxDecoration(
            color: Palette.background,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 18),
                child: Text(
                  'Recent files',
                  style: TextStyle(
                    color: Palette.accent,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              if (_recentFiles.isEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(18, 16, 18, 22),
                  child: Text(
                    'Files you select from Internal Storage will appear here.',
                    style: TextStyle(color: Palette.accentText, fontSize: 13),
                  ),
                )
              else
                ..._recentFiles.map((file) => Column(
                  children: [
                    _buildRecentFileRow(file),
                    const Divider(height: 1, indent: 88, color: Palette.background),
                  ],
                )),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLocalSelectionStrip() {
    if (_selectedMusicAssets.isEmpty && _selectedFiles.isEmpty) {
      return const SizedBox.shrink();
    }
    final count = _selectedMusicAssets.length + _selectedFiles.length;
    return SizedBox(
      height: 64,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        scrollDirection: Axis.horizontal,
        itemCount: count,
        separatorBuilder: (_, __) => const SizedBox(width: 7),
        itemBuilder: (context, index) {
          final isMusic = index < _selectedMusicAssets.length;
          final file = isMusic ? null : _selectedFiles[index - _selectedMusicAssets.length];
          final asset = isMusic ? _selectedMusicAssets[index] : null;
          final label = isMusic
              ? (_musicMetadata[asset!.id]?['title'] ?? asset.title ?? 'Music').toString()
              : file!.fileName;
          return Container(
            constraints: const BoxConstraints(maxWidth: 140),
            padding: const EdgeInsets.fromLTRB(9, 5, 6, 5),
            decoration: BoxDecoration(
              color: Palette.background,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isMusic ? Icons.music_note_rounded : _fileIcon(file!),
                  color: Palette.accent,
                  size: 19,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Palette.primaryText, fontSize: 11)),
                ),
                const SizedBox(width: 3),
                InkWell(
                  onTap: () => setState(() {
                    if (asset != null) {
                      _selectedMusicAssets.removeWhere((item) => item.id == asset.id);
                    } else {
                      _selectedFiles.removeWhere((item) => item.path == file!.path);
                    }
                  }),
                  child: const Icon(Icons.close_rounded, size: 15, color: Palette.accentText),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildFooter() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_selectedCount > 0) ...[
          if (_gallerySelectionCount > 0) _buildSelectionStrip(),
          _buildLocalSelectionStrip(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _captionController,
                    minLines: 1,
                    maxLines: 3,
                    style: const TextStyle(
                      color: Palette.primaryText,
                      fontSize: 14,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Add a caption...',
                      hintStyle: const TextStyle(color: Palette.accentText),
                      filled: true,
                      fillColor: Palette.background,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Material(
                  color: Palette.accent,
                  borderRadius: BorderRadius.circular(22),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(22),
                    onTap: () => unawaited(_submitSelection()),
                    child: SizedBox(
                      width: 58,
                      height: 42,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.send_rounded,
                            color: Palette.background,
                            size: 18,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '${_selectedCount}',
                            style: const TextStyle(
                              color: Palette.background,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const Divider(height: 1, color: Palette.background),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          child: Row(
            children: [
              _buildTab(
                Icons.photo_library_rounded,
                'Gallery',
                active: _activeTab == _AttachmentTab.gallery,
                onTap: () => setState(() => _activeTab = _AttachmentTab.gallery),
              ),
              _buildTab(
                Icons.music_note_rounded,
                'Music',
                active: _activeTab == _AttachmentTab.music,
                onTap: () {
                  setState(() => _activeTab = _AttachmentTab.music);
                  unawaited(_loadMusic());
                },
              ),
              _buildTab(
                Icons.folder_rounded,
                'Files',
                active: _activeTab == _AttachmentTab.files,
                onTap: () => setState(() => _activeTab = _AttachmentTab.files),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTab(
    IconData icon,
    String label, {
    bool active = false,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Opacity(
          opacity: active ? 1 : 0.55,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 19,
                  color: active ? Palette.accent : Palette.accentText,
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  style: TextStyle(
                    color: active ? Palette.accent : Palette.accentText,
                    fontSize: 11,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGalleryBody(ScrollController scrollController) {
    if (_permissionDenied) return _buildPermissionState();
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(
          color: Palette.accent,
          strokeWidth: 2,
        ),
      );
    }
    if (_assets.isEmpty && !_showCameraTile) return _buildEmptyState();
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.extentAfter < 520) {
          unawaited(_loadMore());
        }
        return false;
      },
      child: Builder(
        builder: (context) {
          final cameraOffset = _showCameraTile ? 1 : 0;
          return GridView.builder(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(2, 0, 2, 4),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 2,
              mainAxisSpacing: 2,
              childAspectRatio: 1,
            ),
            itemCount: cameraOffset + _assets.length + (_hasMore ? 3 : 0),
            itemBuilder: (context, index) {
              if (_showCameraTile && index == 0) return _buildCameraCell();
              final assetIndex = index - cameraOffset;
              if (assetIndex >= _assets.length) {
                return const Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      color: Palette.accent,
                      strokeWidth: 2,
                    ),
                  ),
                );
              }
              return _buildMediaCell(_assets[assetIndex]);
            },
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.88,
      minChildSize: 0.54,
      maxChildSize: 0.96,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: Palette.secondary,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                const SizedBox(height: 9),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Palette.scrollBar,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                if (_activeTab == _AttachmentTab.gallery)
                  _buildHeader()
                else if (_activeTab == _AttachmentTab.music)
                  _buildMusicHeader()
                else
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Files',
                        style: TextStyle(
                          color: Palette.primaryText,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: switch (_activeTab) {
                    _AttachmentTab.gallery => _buildGalleryBody(scrollController),
                    _AttachmentTab.music => _buildMusicBody(scrollController),
                    _AttachmentTab.files => _buildFilesBody(scrollController),
                  },
                ),
                _buildFooter(),
              ],
            ),
          ),
        );
      },
    );
  }

}
class _AttachmentGalleryCameraPage extends StatefulWidget {
  const _AttachmentGalleryCameraPage({required this.cameras});

  final List<CameraDescription> cameras;

  @override
  State<_AttachmentGalleryCameraPage> createState() =>
      _AttachmentGalleryCameraPageState();
}

class _AttachmentGalleryCameraPageState
    extends State<_AttachmentGalleryCameraPage> {
  CameraController? _controller;
  CameraDescription? _selectedCamera;
  bool _videoMode = false;
  bool _recording = false;
  bool _busy = false;
  bool _flashEnabled = false;
  int _elapsedSeconds = 0;
  DateTime? _recordingStartedAt;
  Timer? _timer;
  double _dragOffset = 0;
  double _zoomLevel = 1;
  double _scaleStartZoom = 1;
  double _minZoom = 1;
  double _maxZoom = 4;
  bool _zoomUpdatePending = false;
  bool _showGrid = false;

  @override
  void initState() {
    super.initState();
    final rear = widget.cameras.where(
      (camera) => camera.lensDirection == CameraLensDirection.back,
    );
    _selectedCamera = rear.isNotEmpty ? rear.first : widget.cameras.first;
    unawaited(_initializeCamera(enableAudio: false));
  }

  @override
  void dispose() {
    _timer?.cancel();
    final camera = _controller;
    _controller = null;
    if (camera != null) unawaited(camera.dispose());
    super.dispose();
  }

  Future<void> _initializeCamera({required bool enableAudio}) async {
    final selected = _selectedCamera;
    if (selected == null) return;
    CameraController? next;
    try {
      next = CameraController(
        selected,
        ResolutionPreset.high,
        enableAudio: enableAudio,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await next.initialize();
      if (!mounted) {
        await next.dispose();
        return;
      }
      try {
        _minZoom = await next.getMinZoomLevel();
        _maxZoom = await next.getMaxZoomLevel();
        _zoomLevel = _minZoom;
      } catch (_) {
        _minZoom = 1;
        _maxZoom = 1;
        _zoomLevel = 1;
      }
      setState(() => _controller = next);
      if (_flashEnabled) await next.setFlashMode(FlashMode.torch);
    } catch (error) {
      debugPrint('Gallery camera initialization failed: $error');
      if (next != null && !identical(next, _controller)) {
        await next.dispose();
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Camera could not be started.')),
        );
      }
    }
  }

  Future<void> _replaceCamera({required bool enableAudio}) async {
    final previous = _controller;
    setState(() {
      _controller = null;
      _busy = true;
    });
    try {
      await previous?.dispose();
      await _initializeCamera(enableAudio: enableAudio);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _switchCamera() async {
    if (_busy || _recording || widget.cameras.length < 2) return;
    final currentDirection = _selectedCamera?.lensDirection;
    _selectedCamera = widget.cameras.firstWhere(
      (camera) => camera.lensDirection != currentDirection,
      orElse: () => widget.cameras.first,
    );
    await _replaceCamera(enableAudio: false);
  }

  Future<void> _toggleFlash() async {
    final camera = _controller;
    if (camera == null || !camera.value.isInitialized || _busy) return;
    final enabled = !_flashEnabled;
    try {
      await camera.setFlashMode(enabled ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _flashEnabled = enabled);
    } catch (error) {
      debugPrint('Gallery flash toggle failed: $error');
    }
  }

  Future<void> _takePhoto() async {
    final camera = _controller;
    if (camera == null || !camera.value.isInitialized || _busy) return;
    setState(() => _busy = true);
    try {
      final file = await camera.takePicture();
      if (!mounted) return;
      Navigator.of(context).pop(
        GalleryCapturedMedia(
          path: file.path,
          fileName: 'zenora_camera_${DateTime.now().millisecondsSinceEpoch}.jpg',
          contentType: 'image',
        ),
      );
    } catch (error) {
      debugPrint('Gallery photo capture failed: $error');
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Photo could not be captured.')),
        );
      }
    }
  }

  Future<void> _startVideoRecording() async {
    if (_busy || _recording) return;
    var permission = await Permission.microphone.status;
    if (!permission.isGranted) permission = await Permission.microphone.request();
    if (!permission.isGranted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Microphone access is needed to record video with sound.'),
          ),
        );
      }
      return;
    }

    setState(() => _busy = true);
    await _replaceCamera(enableAudio: true);
    final camera = _controller;
    if (camera == null || !camera.value.isInitialized || !mounted) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    try {
      await camera.startVideoRecording();
      _recordingStartedAt = DateTime.now();
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        final started = _recordingStartedAt;
        if (mounted && started != null) {
          setState(() =>
              _elapsedSeconds = DateTime.now().difference(started).inSeconds);
        }
      });
      if (mounted) {
        setState(() {
          _recording = true;
          _busy = false;
        });
      }
    } catch (error) {
      debugPrint('Gallery video recording failed to start: $error');
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Video recording could not be started.')),
        );
      }
    }
  }

  Future<void> _stopVideoRecording() async {
    final camera = _controller;
    if (camera == null || !_recording || _busy) return;
    setState(() => _busy = true);
    _timer?.cancel();
    try {
      final file = await camera.stopVideoRecording();
      final duration = _recordingStartedAt == null
          ? _elapsedSeconds
          : DateTime.now().difference(_recordingStartedAt!).inSeconds;
      if (!mounted) return;
      Navigator.of(context).pop(
        GalleryCapturedMedia(
          path: file.path,
          fileName: 'zenora_camera_${DateTime.now().millisecondsSinceEpoch}.mp4',
          contentType: 'video',
          durationSeconds: duration.clamp(1, 86400).toInt(),
        ),
      );
    } catch (error) {
      debugPrint('Gallery video recording failed to stop: $error');
      if (mounted) {
        setState(() {
          _recording = false;
          _busy = false;
        });
      }
    }
  }

  Future<void> _focusAt(Offset localPosition, Size size) async {
    final camera = _controller;
    if (camera == null || !camera.value.isInitialized || size.isEmpty) return;
    final point = Offset(
      (localPosition.dx / size.width).clamp(0.0, 1.0),
      (localPosition.dy / size.height).clamp(0.0, 1.0),
    );
    try {
      await camera.setFocusPoint(point);
      await camera.setExposurePoint(point);
    } catch (error) {
      debugPrint('Camera tap-to-focus unavailable: $error');
    }
  }

  void _onScaleStart(ScaleStartDetails details) {
    _scaleStartZoom = _zoomLevel;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    // One-finger downward movement dismisses the view; two-finger movement
    // controls zoom. Using one scale recognizer avoids the pan/scale gesture
    // arena conflict that can make swipe-to-dismiss unreliable.
    if (!_recording && details.pointerCount == 1 &&
        (details.focalPointDelta.dy > 0 || _dragOffset > 0)) {
      setState(() {
        _dragOffset = (_dragOffset + details.focalPointDelta.dy)
            .clamp(0.0, 320.0);
      });
      return;
    }
    final camera = _controller;
    if (camera == null || !camera.value.isInitialized || _zoomUpdatePending) return;
    final nextZoom = (_scaleStartZoom * details.scale)
        .clamp(_minZoom, _maxZoom)
        .toDouble();
    if ((nextZoom - _zoomLevel).abs() < 0.04) return;
    _zoomLevel = nextZoom;
    _zoomUpdatePending = true;
    camera.setZoomLevel(nextZoom).catchError((Object error) {
      debugPrint('Camera zoom update failed: $error');
    }).whenComplete(() => _zoomUpdatePending = false);
  }

  void _onScaleEnd(ScaleEndDetails details) {
    if (_recording) return;
    if (_dragOffset > 130 || details.velocity.pixelsPerSecond.dy > 900) {
      unawaited(_closeCamera());
    } else {
      setState(() => _dragOffset = 0);
    }
  }

  Future<void> _toggleGrid() async {
    if (!mounted) return;
    setState(() => _showGrid = !_showGrid);
  }

  Future<void> _closeCamera() async {
    final camera = _controller;
    if (_recording && camera != null) {
      _timer?.cancel();
      try {
        final file = await camera.stopVideoRecording();
        try {
          await File(file.path).delete();
        } catch (_) {}
      } catch (_) {}
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<bool> _handleBack() async {
    await _closeCamera();
    return false;
  }

  String get _elapsedLabel {
    final minutes = (_elapsedSeconds ~/ 60).toString();
    final seconds = (_elapsedSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final camera = _controller;
    final ready = camera?.value.isInitialized == true;
    final screenSize = MediaQuery.sizeOf(context);
    return WillPopScope(
      onWillPop: _handleBack,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onScaleStart: _onScaleStart,
          onScaleUpdate: _onScaleUpdate,
          onScaleEnd: _onScaleEnd,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            transform: Matrix4.translationValues(0, _dragOffset, 0),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (ready)
                  Positioned.fill(
                    child: ClipRect(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final previewRatio = camera!.value.aspectRatio;
                          final width = constraints.maxWidth;
                          return FittedBox(
                            fit: BoxFit.cover,
                            child: SizedBox(
                              width: width,
                              height: width / previewRatio,
                              child: CameraPreview(camera!),
                            ),
                          );
                        },
                      ),
                    ),
                  )
                else
                  const ColoredBox(
                    color: Colors.black,
                    child: Center(
                      child: CircularProgressIndicator(color: Palette.accent),
                    ),
                  ),
                if (_showGrid && ready)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(painter: _GalleryCameraGridPainter()),
                    ),
                  ),
                if (ready)
                  Positioned.fill(
                    child: LayoutBuilder(
                      builder: (context, constraints) => GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTapDown: (details) => unawaited(
                          _focusAt(details.localPosition, constraints.biggest),
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      child: Row(
                        children: [
                          _cameraControl(
                            icon: Icons.close_rounded,
                            onTap: _closeCamera,
                          ),
                          const Spacer(),
                          if (_recording)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                              decoration: BoxDecoration(
                                color: Colors.black54,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: const BoxDecoration(
                                      color: Colors.red,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Text(
                                    _elapsedLabel,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          const Spacer(),
                          _cameraControl(
                            icon: _showGrid ? Icons.grid_on_rounded : Icons.grid_off_rounded,
                            onTap: _toggleGrid,
                          ),
                          const SizedBox(width: 8),
                          _cameraControl(
                            icon: _flashEnabled
                                ? Icons.flash_on_rounded
                                : Icons.flash_off_rounded,
                            onTap: _toggleFlash,
                          ),
                          const SizedBox(width: 8),
                          _cameraControl(
                            icon: Icons.flip_camera_android_rounded,
                            onTap: _switchCamera,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SafeArea(
                    top: false,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Color(0xB8000000)],
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!_recording)
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.48),
                                borderRadius: BorderRadius.circular(28),
                                border: Border.all(color: Colors.white24),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _cameraModeButton('Photo', selected: !_videoMode,
                                    onTap: _busy ? null : () => setState(() => _videoMode = false)),
                                  _cameraModeButton('Video', selected: _videoMode,
                                    onTap: _busy ? null : () => setState(() => _videoMode = true)),
                                ],
                              ),
                            ),
                          const SizedBox(height: 22),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const SizedBox(width: 54),
                              GestureDetector(
                                onTap: !ready || _busy
                                    ? null
                                    : (_videoMode
                                        ? (_recording ? _stopVideoRecording : _startVideoRecording)
                                        : _takePhoto),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  width: 78,
                                  height: 78,
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Colors.white, width: 4),
                                  ),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 160),
                                    decoration: BoxDecoration(
                                      color: _recording ? Colors.red : Palette.accent,
                                      shape: _recording ? BoxShape.rectangle : BoxShape.circle,
                                      borderRadius: _recording ? BorderRadius.circular(9) : null,
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 54,
                                child: Text(
                                  '${_zoomLevel.toStringAsFixed(1)}x',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _recording
                                ? 'Tap to stop'
                                : (_videoMode ? 'Record video' : 'Take photo'),
                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_dragOffset > 0)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ColoredBox(
                        color: Colors.black.withValues(
                          alpha: (_dragOffset / screenSize.height).clamp(0.0, 0.45),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _cameraControl({required IconData icon, required VoidCallback onTap}) {
    return Material(
      color: Colors.black.withValues(alpha: 0.48),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: _busy ? null : onTap,
        child: SizedBox(
          width: 42,
          height: 42,
          child: Icon(icon, color: Colors.white, size: 21),
        ),
      ),
    );
  }

  Widget _cameraModeButton(
    String label, {
    required bool selected,
    required VoidCallback? onTap,
  }) {
    return Material(
      color: selected ? Palette.accent : Colors.transparent,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 9),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Palette.background : Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
class _GalleryCameraGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.42)
      ..strokeWidth = 0.7
      ..style = PaintingStyle.stroke;
    for (var i = 1; i < 3; i++) {
      final dx = size.width * i / 3;
      final dy = size.height * i / 3;
      canvas.drawLine(Offset(dx, 0), Offset(dx, size.height), paint);
      canvas.drawLine(Offset(0, dy), Offset(size.width, dy), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
), ''),
        'artist': (native['artist'] ?? '').toString().trim(),
        'album': (native['album'] ?? '').toString().trim(),
        'durationSeconds': asset.duration > 0
            ? asset.duration
            : ((int.tryParse((native['durationMilliseconds'] ?? 0).toString()) ?? 0) ~/ 1000),
        'artwork': artwork is Uint8List ? artwork : null,
        'mime': (asset.mimeType ?? (file == null ? null : lookupMimeType(file.path)) ?? 'audio/mpeg')
            .toString()
            .toLowerCase(),
        'fileName': file?.uri.pathSegments.isNotEmpty == true
            ? file!.uri.pathSegments.last
            : fallbackName,
        'path': file?.path ?? '',
      };
      _musicMetadata[asset.id] = metadata;
      if (mounted) setState(() {});
      return metadata;
    });
  }

  Future<void> _warmMusicMetadata(List<AssetEntity> assets) async {
    for (var start = 0; start < assets.length; start += 5) {
      final end = (start + 5).clamp(0, assets.length);
      await Future.wait(
        assets.sublist(start, end).map(_musicMetadataFor),
      );
      if (!mounted) return;
      setState(() {});
    }
  }

  Future<void> _loadMusic({bool loadMore = false}) async {
    if (_musicLoading || _musicLoadingMore) return;
    if (!loadMore && _musicAssets.isNotEmpty) return;
    setState(() {
      if (loadMore) {
        _musicLoadingMore = true;
      } else {
        _musicLoading = true;
        _musicPermissionDenied = false;
        _musicError = null;
        _musicAssets.clear();
      }
    });
    try {
      var permission = await Permission.audio.status;
      if (!permission.isGranted) permission = await Permission.audio.request();
      if (!permission.isGranted) {
        if (mounted) {
          setState(() {
            _musicPermissionDenied = true;
            _musicLoading = false;
            _musicLoadingMore = false;
          });
        }
        return;
      }

      if (_allMusicAlbum == null) {
        final albums = await PhotoManager.getAssetPathList(
          type: RequestType.audio,
          onlyAll: true,
          filterOption: FilterOptionGroup(
            audioOption: const FilterOption(),
            orders: <OrderOption>[
              OrderOption(type: OrderOptionType.createDate, asc: false),
            ],
          ),
        );
        if (albums.isEmpty) {
          if (mounted) {
            setState(() {
              _musicAssets.clear();
              _musicHasMore = false;
              _musicLoading = false;
              _musicLoadingMore = false;
            });
          }
          return;
        }
        _allMusicAlbum = albums.first;
      }

      final album = _allMusicAlbum!;
      final nextPage = loadMore ? _musicPage + 1 : 0;
      final assets = await album.getAssetListPaged(
        page: nextPage,
        size: _musicPageSize,
      );
      final total = await album.assetCountAsync;
      if (!mounted) return;
      setState(() {
        if (loadMore) {
          _musicAssets.addAll(assets);
        } else {
          _musicAssets
            ..clear()
            ..addAll(assets);
        }
        _musicPage = nextPage;
        _musicHasMore = _musicAssets.length < total && assets.isNotEmpty;
        _musicLoading = false;
        _musicLoadingMore = false;
      });
      // Metadata is loaded lazily for visible rows to avoid reading the entire
      // music library into memory when the sheet first opens.
    } catch (error, stackTrace) {
      debugPrint('Local music library load failed: $error\n$stackTrace');
      if (mounted) {
        setState(() {
          _musicError = 'Could not load music from this device.';
          _musicLoading = false;
          _musicLoadingMore = false;
        });
      }
    }
  }

  List<AssetEntity> get _filteredMusicAssets {
    final query = _musicQuery.trim().toLowerCase();
    if (query.isEmpty) return _musicAssets;
    return _musicAssets.where((asset) {
      final metadata = _musicMetadata[asset.id] ?? const <String, dynamic>{};
      final values = <String>[
        asset.title ?? '',
        (metadata['title'] ?? '').toString(),
        (metadata['artist'] ?? '').toString(),
        (metadata['album'] ?? '').toString(),
        (metadata['fileName'] ?? '').toString(),
      ];
      return values.any((value) => value.toLowerCase().contains(query));
    }).toList(growable: false);
  }

  void _toggleMusicSelection(AssetEntity asset) {
    final index = _selectedMusicAssets.indexWhere((item) => item.id == asset.id);
    if (index >= 0) {
      setState(() => _selectedMusicAssets.removeAt(index));
      return;
    }
    if (_selectedCount >= _maxSelection) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('You can select up to 10 items.')),
      );
      return;
    }
    setState(() => _selectedMusicAssets.add(asset));
  }

  void _toggleLocalFileSelection(AttachmentLocalFile file) {
    final index = _selectedFiles.indexWhere((item) => item.path == file.path);
    if (index >= 0) {
      setState(() => _selectedFiles.removeAt(index));
      return;
    }
    if (_selectedCount >= _maxSelection) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('You can select up to 10 items.')),
      );
      return;
    }
    if (!File(file.path).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This recent file is no longer available.')),
      );
      unawaited(_loadRecentFiles());
      return;
    }
    setState(() => _selectedFiles.add(file));
  }

  Future<AttachmentLocalFile?> _copyMusicForSending(AssetEntity asset) async {
    final source = await _musicFileFor(asset);
    if (source == null || !await source.exists() || await source.length() <= 0) {
      return null;
    }
    final metadata = await _musicMetadataFor(asset);
    final directory = await getTemporaryDirectory();
    final safeName = _safeLocalFileName(
      (metadata['fileName'] ?? source.uri.pathSegments.last).toString(),
    );
    final target = File(
      '${directory.path}/zenora_music_${DateTime.now().microsecondsSinceEpoch}_$safeName',
    );
    await source.copy(target.path);
    final mime = (metadata['mime'] ?? lookupMimeType(target.path) ?? 'audio/mpeg')
        .toString();
    return AttachmentLocalFile(
      path: target.path,
      fileName: safeName,
      mime: mime,
      sizeBytes: await target.length(),
      durationSeconds: (metadata['durationSeconds'] as int?) ?? asset.duration,
      isMusic: true,
      title: (metadata['title'] ?? '').toString(),
      artist: (metadata['artist'] ?? '').toString(),
    );
  }

  Future<void> _submitSelection({
    bool sendAsFile = false,
    bool sendWithoutGrouping = false,
  }) async {
    if (_selectedCount == 0) return;
    final localFiles = <AttachmentLocalFile>[..._selectedFiles];
    for (final asset in _selectedMusicAssets) {
      final local = await _copyMusicForSending(asset);
      if (local != null) localFiles.add(local);
    }
    if (!mounted) return;
    _handedOffCapturedMedia = true;
    await _musicPlayback.stopLocalPreview();
    Navigator.of(context).pop(
      AttachmentGalleryResult(
        assets: List<AssetEntity>.unmodifiable(_selectedAssets),
        capturedMedia: List<GalleryCapturedMedia>.unmodifiable(_capturedMedia),
        localFiles: List<AttachmentLocalFile>.unmodifiable(localFiles),
        caption: _captionController.text.trim(),
        sendAsFile: sendAsFile,
        sendWithoutGrouping: sendWithoutGrouping,
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Gallery',
              style: TextStyle(
                color: Palette.primaryText,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          PopupMenuButton<AssetPathEntity>(
            enabled: !_isLoading && _albums.isNotEmpty,
            color: Palette.trinary,
            tooltip: 'Select folder',
            onSelected: (album) => unawaited(_selectAlbum(album)),
            itemBuilder: (context) => _albums
                .map(
                  (album) => PopupMenuItem<AssetPathEntity>(
                    value: album,
                    child: Row(
                      children: [
                        Icon(
                          album.isAll ? Icons.photo_library_outlined : Icons.folder_outlined,
                          size: 19,
                          color: album.id == _selectedAlbum?.id
                              ? Palette.accent
                              : Palette.accentText,
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            album.isAll ? 'Gallery' : album.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (album.id == _selectedAlbum?.id) ...[
                          const SizedBox(width: 8),
                          const Icon(Icons.check_rounded, size: 17, color: Palette.accent),
                        ],
                      ],
                    ),
                  ),
                )
                .toList(),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: Palette.background,
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.folder_open_rounded, color: Palette.accent, size: 17),
                  SizedBox(width: 6),
                  Text(
                    'Select folder',
                    style: TextStyle(
                      color: Palette.primaryText,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  SizedBox(width: 2),
                  Icon(Icons.keyboard_arrow_down_rounded, color: Palette.accentText, size: 17),
                ],
              ),
            ),
          ),
          PopupMenuButton<_AttachmentGallerySendAction>(
            tooltip: 'More send options',
            enabled: !_isLoading && _selectedCount > 0,
            position: PopupMenuPosition.under,
            offset: const Offset(0, 7),
            elevation: 12,
            color: Palette.trinary,
            constraints: const BoxConstraints(minWidth: 224),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Palette.quaternary, width: 0.8),
            ),
            onSelected: (action) {
              switch (action) {
                case _AttachmentGallerySendAction.asFile:
                  _submitSelection(sendAsFile: true);
                  break;
                case _AttachmentGallerySendAction.withoutGrouping:
                  _submitSelection(sendWithoutGrouping: true);
                  break;
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem<_AttachmentGallerySendAction>(
                value: _AttachmentGallerySendAction.asFile,
                height: 50,
                child: const Row(
                  children: [
                    Icon(Icons.insert_drive_file_outlined, size: 20, color: Palette.accentText),
                    SizedBox(width: 12),
                    Text(
                      'Send as file',
                      style: TextStyle(color: Palette.primaryText, fontSize: 14),
                    ),
                  ],
                ),
              ),
              PopupMenuItem<_AttachmentGallerySendAction>(
                value: _AttachmentGallerySendAction.withoutGrouping,
                enabled: _selectedCount > 1,
                height: 50,
                child: const Row(
                  children: [
                    Icon(Icons.layers_clear_outlined, size: 20, color: Palette.accentText),
                    SizedBox(width: 12),
                    Text(
                      'Send without grouping',
                      style: TextStyle(color: Palette.primaryText, fontSize: 14),
                    ),
                  ],
                ),
              ),
            ],
            child: const SizedBox(
              width: 40,
              height: 40,
              child: Icon(Icons.more_vert_rounded, color: Palette.accentText, size: 23),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPermissionState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.photo_library_outlined,
              size: 44,
              color: Palette.accentText,
            ),
            const SizedBox(height: 14),
            const Text(
              'Allow photo access to browse your gallery',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Palette.primaryText,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Your photos and videos stay on your device until you send them.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Palette.accentText, fontSize: 12),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: () async {
                await PhotoManager.openSetting();
                if (mounted) await _loadGallery();
              },
              style: FilledButton.styleFrom(
                backgroundColor: Palette.accent,
                foregroundColor: Palette.background,
              ),
              child: const Text('Open settings'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.refresh_rounded,
                color: Palette.accentText, size: 34),
            const SizedBox(height: 10),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Palette.accentText),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => unawaited(_loadGallery()),
              child: const Text('Try again'),
            ),
          ],
        ),
      );
    }

    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.photo_library_outlined,
              color: Palette.accentText, size: 38),
          SizedBox(height: 10),
          Text('No photos or videos yet',
              style: TextStyle(color: Palette.accentText)),
        ],
      ),
    );
  }

  Widget _buildCameraCell() {
    final camera = _cameraPreviewController;
    return GestureDetector(
      onTap: _openCameraCapture,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(color: Palette.background),
            if (camera?.value.isInitialized == true)
              CameraPreview(camera!)
            else
              const Center(
                child: Icon(Icons.camera_alt_rounded,
                    color: Palette.accentText, size: 34),
              ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black54],
                ),
              ),
            ),
            const Positioned(
              left: 9,
              bottom: 9,
              child: Row(
                children: [
                  Icon(Icons.camera_alt_rounded, color: Colors.white, size: 16),
                  SizedBox(width: 5),
                  Text(
                    'Camera',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMediaCell(AssetEntity asset) {
    final selectedIndex =
        _selectedAssets.indexWhere((item) => item.id == asset.id);
    final isSelected = selectedIndex >= 0;

    return GestureDetector(
      onTap: () => _toggleSelection(asset),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(color: Palette.quaternary),
            FutureBuilder<Uint8List?>(
              future: _thumbnailFor(asset),
              builder: (context, snapshot) {
                final bytes = snapshot.data;
                if (bytes == null) {
                  return const Center(
                    child: Icon(Icons.image_outlined,
                        color: Palette.accentText, size: 24),
                  );
                }
                return Image.memory(
                  bytes,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  cacheWidth: 320,
                  cacheHeight: 320,
                );
              },
            ),
            if (asset.type == AssetType.video)
              Positioned(
                left: 6,
                bottom: 6,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.62),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.play_arrow_rounded,
                            color: Colors.white, size: 12),
                        Text(
                          _durationLabel(asset.duration),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (isSelected)
              ColoredBox(color: Colors.black.withValues(alpha: 0.18)),
            Positioned(
              top: 7,
              right: 7,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                width: 25,
                height: 25,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isSelected ? Palette.accent : Colors.black26,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white,
                    width: isSelected ? 0 : 1.5,
                  ),
                ),
                child: isSelected
                    ? Text(
                        '${selectedIndex + 1}',
                        style: const TextStyle(
                          color: Palette.background,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      )
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectionStrip() {
    if (_selectedCount == 0) return const SizedBox.shrink();

    return SizedBox(
      height: 72,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        scrollDirection: Axis.horizontal,
        itemCount: _selectedCount,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final isAsset = index < _selectedAssets.length;
          final childIndex = isAsset ? index : index - _selectedAssets.length;
          final asset = isAsset ? _selectedAssets[index] : null;
          final capture = isAsset ? null : _capturedMedia[childIndex];
          return SizedBox(
            width: 58,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox.expand(
                    child: asset != null
                        ? FutureBuilder<Uint8List?>(
                            future: _thumbnailFor(asset),
                            builder: (context, snapshot) {
                              final bytes = snapshot.data;
                              return bytes == null
                                  ? Container(color: Palette.quaternary)
                                  : Image.memory(bytes, fit: BoxFit.cover);
                            },
                          )
                        : capture!.contentType == 'video'
                            ? Container(
                                color: Palette.background,
                                child: const Center(
                                  child: Icon(Icons.videocam_rounded,
                                      color: Palette.primaryText, size: 27),
                                ),
                              )
                            : Image.file(
                                File(capture!.path),
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Container(
                                  color: Palette.quaternary,
                                  child: const Icon(Icons.image_outlined,
                                      color: Palette.accentText),
                                ),
                              ),
                  ),
                ),
                Positioned(
                  left: 3,
                  top: 3,
                  child: Container(
                    width: 19,
                    height: 19,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: Palette.accent,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${index + 1}',
                      style: const TextStyle(
                        color: Palette.background,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: -5,
                  top: -5,
                  child: GestureDetector(
                    onTap: () {
                      if (asset != null) {
                        _removeSelection(asset);
                      } else {
                        _removeCapturedSelection(capture!);
                      }
                    },
                    child: Container(
                      width: 21,
                      height: 21,
                      decoration: const BoxDecoration(
                        color: Palette.trinary,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.close_rounded,
                          color: Palette.primaryText, size: 15),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildFooter() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_selectedCount > 0) ...[
          _buildSelectionStrip(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _captionController,
                    minLines: 1,
                    maxLines: 3,
                    style: const TextStyle(
                      color: Palette.primaryText,
                      fontSize: 14,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Add a caption...',
                      hintStyle: const TextStyle(color: Palette.accentText),
                      filled: true,
                      fillColor: Palette.background,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Material(
                  color: Palette.accent,
                  borderRadius: BorderRadius.circular(22),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(22),
                    onTap: _submitSelection,
                    child: SizedBox(
                      width: 58,
                      height: 42,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.send_rounded,
                              color: Palette.background, size: 18),
                          const SizedBox(width: 3),
                          Text(
                            '${_selectedCount}',
                            style: const TextStyle(
                              color: Palette.background,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const Divider(height: 1, color: Palette.background),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          child: Row(
            children: [
              _buildTab(Icons.photo_library_rounded, 'Gallery', active: true),
              _buildTab(Icons.music_note_rounded, 'Music'),
              _buildTab(Icons.folder_rounded, 'Files'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTab(IconData icon, String label, {bool active = false}) {
    return Expanded(
      child: Opacity(
        opacity: active ? 1 : 0.38,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 19,
                color: active ? Palette.accent : Palette.accentText),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                color: active ? Palette.accent : Palette.accentText,
                fontSize: 11,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.88,
      minChildSize: 0.54,
      maxChildSize: 0.96,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: Palette.secondary,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                const SizedBox(height: 9),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Palette.scrollBar,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                _buildHeader(),
                Expanded(
                  child: _permissionDenied
                      ? _buildPermissionState()
                      : _isLoading
                          ? const Center(
                              child: CircularProgressIndicator(
                                color: Palette.accent,
                                strokeWidth: 2,
                              ),
                            )
                          : (_assets.isEmpty && !_showCameraTile)
                              ? _buildEmptyState()
                              : NotificationListener<ScrollNotification>(
                                  onNotification: (notification) {
                                    if (notification.metrics.extentAfter < 520) {
                                      unawaited(_loadMore());
                                    }
                                    return false;
                                  },
                                  child: Builder(
                                    builder: (context) {
                                      final cameraOffset = _showCameraTile ? 1 : 0;
                                      return GridView.builder(
                                        controller: scrollController,
                                        padding: const EdgeInsets.fromLTRB(2, 0, 2, 4),
                                        gridDelegate:
                                            const SliverGridDelegateWithFixedCrossAxisCount(
                                          crossAxisCount: 3,
                                          crossAxisSpacing: 2,
                                          mainAxisSpacing: 2,
                                          childAspectRatio: 1,
                                        ),
                                        itemCount: cameraOffset +
                                            _assets.length +
                                            (_hasMore ? 3 : 0),
                                        itemBuilder: (context, index) {
                                          if (_showCameraTile && index == 0) {
                                            return _buildCameraCell();
                                          }
                                          final assetIndex = index - cameraOffset;
                                          if (assetIndex >= _assets.length) {
                                            return const Center(
                                              child: SizedBox(
                                                width: 20,
                                                height: 20,
                                                child: CircularProgressIndicator(
                                                  color: Palette.accent,
                                                  strokeWidth: 2,
                                                ),
                                              ),
                                            );
                                          }
                                          return _buildMediaCell(_assets[assetIndex]);
                                        },
                                      );
                                    },
                                  ),
                                ),
                ),
                _buildFooter(),
              ],
            ),
          ),
        );
      },
    );
  }
}
class _AttachmentGalleryCameraPage extends StatefulWidget {
  const _AttachmentGalleryCameraPage({required this.cameras});

  final List<CameraDescription> cameras;

  @override
  State<_AttachmentGalleryCameraPage> createState() =>
      _AttachmentGalleryCameraPageState();
}

class _AttachmentGalleryCameraPageState
    extends State<_AttachmentGalleryCameraPage> {
  CameraController? _controller;
  CameraDescription? _selectedCamera;
  bool _videoMode = false;
  bool _recording = false;
  bool _busy = false;
  bool _flashEnabled = false;
  int _elapsedSeconds = 0;
  DateTime? _recordingStartedAt;
  Timer? _timer;
  double _dragOffset = 0;
  double _zoomLevel = 1;
  double _scaleStartZoom = 1;
  double _minZoom = 1;
  double _maxZoom = 4;
  bool _zoomUpdatePending = false;
  bool _showGrid = false;

  @override
  void initState() {
    super.initState();
    final rear = widget.cameras.where(
      (camera) => camera.lensDirection == CameraLensDirection.back,
    );
    _selectedCamera = rear.isNotEmpty ? rear.first : widget.cameras.first;
    unawaited(_initializeCamera(enableAudio: false));
  }

  @override
  void dispose() {
    _timer?.cancel();
    final camera = _controller;
    _controller = null;
    if (camera != null) unawaited(camera.dispose());
    super.dispose();
  }

  Future<void> _initializeCamera({required bool enableAudio}) async {
    final selected = _selectedCamera;
    if (selected == null) return;
    CameraController? next;
    try {
      next = CameraController(
        selected,
        ResolutionPreset.high,
        enableAudio: enableAudio,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await next.initialize();
      if (!mounted) {
        await next.dispose();
        return;
      }
      try {
        _minZoom = await next.getMinZoomLevel();
        _maxZoom = await next.getMaxZoomLevel();
        _zoomLevel = _minZoom;
      } catch (_) {
        _minZoom = 1;
        _maxZoom = 1;
        _zoomLevel = 1;
      }
      setState(() => _controller = next);
      if (_flashEnabled) await next.setFlashMode(FlashMode.torch);
    } catch (error) {
      debugPrint('Gallery camera initialization failed: $error');
      if (next != null && !identical(next, _controller)) {
        await next.dispose();
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Camera could not be started.')),
        );
      }
    }
  }

  Future<void> _replaceCamera({required bool enableAudio}) async {
    final previous = _controller;
    setState(() {
      _controller = null;
      _busy = true;
    });
    try {
      await previous?.dispose();
      await _initializeCamera(enableAudio: enableAudio);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _switchCamera() async {
    if (_busy || _recording || widget.cameras.length < 2) return;
    final currentDirection = _selectedCamera?.lensDirection;
    _selectedCamera = widget.cameras.firstWhere(
      (camera) => camera.lensDirection != currentDirection,
      orElse: () => widget.cameras.first,
    );
    await _replaceCamera(enableAudio: false);
  }

  Future<void> _toggleFlash() async {
    final camera = _controller;
    if (camera == null || !camera.value.isInitialized || _busy) return;
    final enabled = !_flashEnabled;
    try {
      await camera.setFlashMode(enabled ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _flashEnabled = enabled);
    } catch (error) {
      debugPrint('Gallery flash toggle failed: $error');
    }
  }

  Future<void> _takePhoto() async {
    final camera = _controller;
    if (camera == null || !camera.value.isInitialized || _busy) return;
    setState(() => _busy = true);
    try {
      final file = await camera.takePicture();
      if (!mounted) return;
      Navigator.of(context).pop(
        GalleryCapturedMedia(
          path: file.path,
          fileName: 'zenora_camera_${DateTime.now().millisecondsSinceEpoch}.jpg',
          contentType: 'image',
        ),
      );
    } catch (error) {
      debugPrint('Gallery photo capture failed: $error');
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Photo could not be captured.')),
        );
      }
    }
  }

  Future<void> _startVideoRecording() async {
    if (_busy || _recording) return;
    var permission = await Permission.microphone.status;
    if (!permission.isGranted) permission = await Permission.microphone.request();
    if (!permission.isGranted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Microphone access is needed to record video with sound.'),
          ),
        );
      }
      return;
    }

    setState(() => _busy = true);
    await _replaceCamera(enableAudio: true);
    final camera = _controller;
    if (camera == null || !camera.value.isInitialized || !mounted) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    try {
      await camera.startVideoRecording();
      _recordingStartedAt = DateTime.now();
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        final started = _recordingStartedAt;
        if (mounted && started != null) {
          setState(() =>
              _elapsedSeconds = DateTime.now().difference(started).inSeconds);
        }
      });
      if (mounted) {
        setState(() {
          _recording = true;
          _busy = false;
        });
      }
    } catch (error) {
      debugPrint('Gallery video recording failed to start: $error');
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Video recording could not be started.')),
        );
      }
    }
  }

  Future<void> _stopVideoRecording() async {
    final camera = _controller;
    if (camera == null || !_recording || _busy) return;
    setState(() => _busy = true);
    _timer?.cancel();
    try {
      final file = await camera.stopVideoRecording();
      final duration = _recordingStartedAt == null
          ? _elapsedSeconds
          : DateTime.now().difference(_recordingStartedAt!).inSeconds;
      if (!mounted) return;
      Navigator.of(context).pop(
        GalleryCapturedMedia(
          path: file.path,
          fileName: 'zenora_camera_${DateTime.now().millisecondsSinceEpoch}.mp4',
          contentType: 'video',
          durationSeconds: duration.clamp(1, 86400).toInt(),
        ),
      );
    } catch (error) {
      debugPrint('Gallery video recording failed to stop: $error');
      if (mounted) {
        setState(() {
          _recording = false;
          _busy = false;
        });
      }
    }
  }

  Future<void> _focusAt(Offset localPosition, Size size) async {
    final camera = _controller;
    if (camera == null || !camera.value.isInitialized || size.isEmpty) return;
    final point = Offset(
      (localPosition.dx / size.width).clamp(0.0, 1.0),
      (localPosition.dy / size.height).clamp(0.0, 1.0),
    );
    try {
      await camera.setFocusPoint(point);
      await camera.setExposurePoint(point);
    } catch (error) {
      debugPrint('Camera tap-to-focus unavailable: $error');
    }
  }

  void _onScaleStart(ScaleStartDetails details) {
    _scaleStartZoom = _zoomLevel;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    // One-finger downward movement dismisses the view; two-finger movement
    // controls zoom. Using one scale recognizer avoids the pan/scale gesture
    // arena conflict that can make swipe-to-dismiss unreliable.
    if (!_recording && details.pointerCount == 1 &&
        (details.focalPointDelta.dy > 0 || _dragOffset > 0)) {
      setState(() {
        _dragOffset = (_dragOffset + details.focalPointDelta.dy)
            .clamp(0.0, 320.0);
      });
      return;
    }
    final camera = _controller;
    if (camera == null || !camera.value.isInitialized || _zoomUpdatePending) return;
    final nextZoom = (_scaleStartZoom * details.scale)
        .clamp(_minZoom, _maxZoom)
        .toDouble();
    if ((nextZoom - _zoomLevel).abs() < 0.04) return;
    _zoomLevel = nextZoom;
    _zoomUpdatePending = true;
    camera.setZoomLevel(nextZoom).catchError((Object error) {
      debugPrint('Camera zoom update failed: $error');
    }).whenComplete(() => _zoomUpdatePending = false);
  }

  void _onScaleEnd(ScaleEndDetails details) {
    if (_recording) return;
    if (_dragOffset > 130 || details.velocity.pixelsPerSecond.dy > 900) {
      unawaited(_closeCamera());
    } else {
      setState(() => _dragOffset = 0);
    }
  }

  Future<void> _toggleGrid() async {
    if (!mounted) return;
    setState(() => _showGrid = !_showGrid);
  }

  Future<void> _closeCamera() async {
    final camera = _controller;
    if (_recording && camera != null) {
      _timer?.cancel();
      try {
        final file = await camera.stopVideoRecording();
        try {
          await File(file.path).delete();
        } catch (_) {}
      } catch (_) {}
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<bool> _handleBack() async {
    await _closeCamera();
    return false;
  }

  String get _elapsedLabel {
    final minutes = (_elapsedSeconds ~/ 60).toString();
    final seconds = (_elapsedSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final camera = _controller;
    final ready = camera?.value.isInitialized == true;
    final screenSize = MediaQuery.sizeOf(context);
    return WillPopScope(
      onWillPop: _handleBack,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onScaleStart: _onScaleStart,
          onScaleUpdate: _onScaleUpdate,
          onScaleEnd: _onScaleEnd,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            transform: Matrix4.translationValues(0, _dragOffset, 0),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (ready)
                  Positioned.fill(
                    child: ClipRect(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final previewRatio = camera!.value.aspectRatio;
                          final width = constraints.maxWidth;
                          return FittedBox(
                            fit: BoxFit.cover,
                            child: SizedBox(
                              width: width,
                              height: width / previewRatio,
                              child: CameraPreview(camera!),
                            ),
                          );
                        },
                      ),
                    ),
                  )
                else
                  const ColoredBox(
                    color: Colors.black,
                    child: Center(
                      child: CircularProgressIndicator(color: Palette.accent),
                    ),
                  ),
                if (_showGrid && ready)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(painter: _GalleryCameraGridPainter()),
                    ),
                  ),
                if (ready)
                  Positioned.fill(
                    child: LayoutBuilder(
                      builder: (context, constraints) => GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTapDown: (details) => unawaited(
                          _focusAt(details.localPosition, constraints.biggest),
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      child: Row(
                        children: [
                          _cameraControl(
                            icon: Icons.close_rounded,
                            onTap: _closeCamera,
                          ),
                          const Spacer(),
                          if (_recording)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                              decoration: BoxDecoration(
                                color: Colors.black54,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: const BoxDecoration(
                                      color: Colors.red,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Text(
                                    _elapsedLabel,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          const Spacer(),
                          _cameraControl(
                            icon: _showGrid ? Icons.grid_on_rounded : Icons.grid_off_rounded,
                            onTap: _toggleGrid,
                          ),
                          const SizedBox(width: 8),
                          _cameraControl(
                            icon: _flashEnabled
                                ? Icons.flash_on_rounded
                                : Icons.flash_off_rounded,
                            onTap: _toggleFlash,
                          ),
                          const SizedBox(width: 8),
                          _cameraControl(
                            icon: Icons.flip_camera_android_rounded,
                            onTap: _switchCamera,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SafeArea(
                    top: false,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Color(0xB8000000)],
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!_recording)
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.48),
                                borderRadius: BorderRadius.circular(28),
                                border: Border.all(color: Colors.white24),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _cameraModeButton('Photo', selected: !_videoMode,
                                    onTap: _busy ? null : () => setState(() => _videoMode = false)),
                                  _cameraModeButton('Video', selected: _videoMode,
                                    onTap: _busy ? null : () => setState(() => _videoMode = true)),
                                ],
                              ),
                            ),
                          const SizedBox(height: 22),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const SizedBox(width: 54),
                              GestureDetector(
                                onTap: !ready || _busy
                                    ? null
                                    : (_videoMode
                                        ? (_recording ? _stopVideoRecording : _startVideoRecording)
                                        : _takePhoto),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  width: 78,
                                  height: 78,
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    border: Border.all(color: Colors.white, width: 4),
                                  ),
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 160),
                                    decoration: BoxDecoration(
                                      color: _recording ? Colors.red : Palette.accent,
                                      shape: _recording ? BoxShape.rectangle : BoxShape.circle,
                                      borderRadius: _recording ? BorderRadius.circular(9) : null,
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 54,
                                child: Text(
                                  '${_zoomLevel.toStringAsFixed(1)}x',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _recording
                                ? 'Tap to stop'
                                : (_videoMode ? 'Record video' : 'Take photo'),
                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_dragOffset > 0)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ColoredBox(
                        color: Colors.black.withValues(
                          alpha: (_dragOffset / screenSize.height).clamp(0.0, 0.45),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _cameraControl({required IconData icon, required VoidCallback onTap}) {
    return Material(
      color: Colors.black.withValues(alpha: 0.48),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: _busy ? null : onTap,
        child: SizedBox(
          width: 42,
          height: 42,
          child: Icon(icon, color: Colors.white, size: 21),
        ),
      ),
    );
  }

  Widget _cameraModeButton(
    String label, {
    required bool selected,
    required VoidCallback? onTap,
  }) {
    return Material(
      color: selected ? Palette.accent : Colors.transparent,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 9),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Palette.background : Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
class _GalleryCameraGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.42)
      ..strokeWidth = 0.7
      ..style = PaintingStyle.stroke;
    for (var i = 1; i < 3; i++) {
      final dx = size.width * i / 3;
      final dy = size.height * i / 3;
      canvas.drawLine(Offset(dx, 0), Offset(dx, size.height), paint);
      canvas.drawLine(Offset(0, dy), Offset(size.width, dy), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
