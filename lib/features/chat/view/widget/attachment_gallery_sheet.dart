import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/services/attachment_video_editor_service.dart';
import 'package:telware_cross_platform/features/chat/view/widget/attachment_gallery_selection.dart';
import 'package:telware_cross_platform/features/chat/view/widget/attachment_photo_editor.dart';
import 'package:telware_cross_platform/features/chat/view/widget/attachment_media_viewer.dart';

class AttachmentGalleryResult {
  const AttachmentGalleryResult({
    required this.assets,
    required this.caption,
    required this.editedFilePaths,
    required this.editedDurationsSeconds,
    required this.videoEditDrafts,
    required this.photoEditDrafts,
  });

  final List<AssetEntity> assets;
  final String caption;
  final Map<String, String> editedFilePaths;
  final Map<String, int> editedDurationsSeconds;
  final Map<String, AttachmentVideoEditDraft> videoEditDrafts;
  final Map<String, AttachmentPhotoEditDraft> photoEditDrafts;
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

/// An in-app gallery picker. The sheet owns browsing, selection and local
/// edit drafts; the existing chat composer remains responsible for sending.
class AttachmentGallerySheet extends StatefulWidget {
  const AttachmentGallerySheet({super.key});

  @override
  State<AttachmentGallerySheet> createState() => _AttachmentGallerySheetState();
}

class _AttachmentGallerySheetState extends State<AttachmentGallerySheet> {
  static const int _pageSize = 60;
  static const int _maxSelection = 10;

  final TextEditingController _captionController = TextEditingController();
  final Map<String, Future<Uint8List?>> _thumbnailCache =
      <String, Future<Uint8List?>>{};

  List<AssetPathEntity> _albums = <AssetPathEntity>[];
  AssetPathEntity? _selectedAlbum;
  List<AssetEntity> _assets = <AssetEntity>[];
  final List<AssetEntity> _selectedAssets = <AssetEntity>[];
  final Map<String, String> _editedFilePaths = <String, String>{};
  final Map<String, int> _editedDurationsSeconds = <String, int>{};
  final Map<String, AttachmentVideoEditDraft> _videoEditDrafts =
      <String, AttachmentVideoEditDraft>{};
  final Map<String, AttachmentPhotoEditDraft> _photoEditDrafts =
      <String, AttachmentPhotoEditDraft>{};

  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _permissionDenied = false;
  bool _permissionLimited = false;
  bool _hasMore = false;
  bool _submitted = false;
  String? _error;
  int _page = 0;

  FilterOptionGroup get _mediaFilter => FilterOptionGroup(
        orders: <OrderOption>[
          OrderOption(type: OrderOptionType.createDate, asc: false),
        ],
      );

  @override
  void initState() {
    super.initState();
    unawaited(_loadGallery());
  }

  @override
  void dispose() {
    _captionController.dispose();
    if (!_submitted) {
      for (final path in _editedFilePaths.values) {
        unawaited(_deleteTemporaryFile(path));
      }
    }
    super.dispose();
  }

  Future<void> _deleteTemporaryFile(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (error) {
      debugPrint('Could not clean attachment edit temporary file: $error');
    }
  }

  Future<void> _loadGallery() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _permissionDenied = false;
        _permissionLimited = false;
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
        filterOption: _mediaFilter,
      );
      if (!mounted) return;

      if (albums.isEmpty) {
        setState(() {
          _albums = <AssetPathEntity>[];
          _selectedAlbum = null;
          _assets = <AssetEntity>[];
          _hasMore = false;
          _isLoading = false;
          _permissionLimited = !permission.isAuth && permission.hasAccess;
        });
        return;
      }

      final allAlbum = albums.where((album) => album.isAll);
      final preferredAlbum =
          allAlbum.isNotEmpty ? allAlbum.first : albums.first;
      final assets = await preferredAlbum.getAssetListPaged(
        page: 0,
        size: _pageSize,
      );
      final assetCount = await preferredAlbum.assetCountAsync;
      if (!mounted) return;

      final imageCount =
          assets.where((asset) => asset.type == AssetType.image).length;
      final videoCount =
          assets.where((asset) => asset.type == AssetType.video).length;
      debugPrint(
        'Zenora attachment gallery first page: images=$imageCount, videos=$videoCount, total=$assetCount',
      );

      setState(() {
        _albums = albums;
        _selectedAlbum = preferredAlbum;
        _assets = assets;
        _page = 0;
        _hasMore = assets.length < assetCount;
        _isLoading = false;
        _permissionLimited = !permission.isAuth && permission.hasAccess;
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
      final videos =
          assets.where((asset) => asset.type == AssetType.video).length;
      debugPrint(
        'Zenora attachment album ' + album.name + ': ' +
            assets.length.toString() + ' items, ' +
            videos.toString() + ' videos',
      );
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
    return _thumbnailCache.putIfAbsent(asset.id, () async {
      final editedPath = _editedFilePaths[asset.id];
      if (editedPath != null && asset.type == AssetType.image) {
        final editedFile = File(editedPath);
        if (await editedFile.exists()) return editedFile.readAsBytes();
      }
      return asset.thumbnailDataWithSize(
        const ThumbnailSize.square(320),
        quality: 78,
      );
    });
  }

  int? _selectionOrderFor(AssetEntity asset) {
    final index =
        _selectedAssets.indexWhere((item) => item.id == asset.id);
    return index < 0 ? null : index + 1;
  }

  void _toggleSelection(AssetEntity asset) {
    final selectedIndex =
        _selectedAssets.indexWhere((item) => item.id == asset.id);
    if (selectedIndex >= 0) {
      setState(() => _selectedAssets.removeAt(selectedIndex));
      final editedPath = _editedFilePaths.remove(asset.id);
      _editedDurationsSeconds.remove(asset.id);
      _videoEditDrafts.remove(asset.id);
      _photoEditDrafts.remove(asset.id);
      _thumbnailCache.remove(asset.id);
      if (editedPath != null) unawaited(_deleteTemporaryFile(editedPath));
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

  void _reorderSelection(int oldIndex, int newIndex) {
    setState(() {
      reorderGallerySelection<AssetEntity>(_selectedAssets, oldIndex, newIndex);
    });
  }

  void _removeSelection(AssetEntity asset) {
    setState(() {
      _selectedAssets.removeWhere((item) => item.id == asset.id);
    });
    final editedPath = _editedFilePaths.remove(asset.id);
    _editedDurationsSeconds.remove(asset.id);
    _videoEditDrafts.remove(asset.id);
    _photoEditDrafts.remove(asset.id);
    _thumbnailCache.remove(asset.id);
    if (editedPath != null) unawaited(_deleteTemporaryFile(editedPath));
  }

  void _applyEdit(
    AssetEntity asset,
    String filePath,
    int durationSeconds,
  ) {
    final selected = _selectedAssets.any((item) => item.id == asset.id);
    if (!selected && _selectedAssets.length >= _maxSelection) {
      unawaited(_deleteTemporaryFile(filePath));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Remove an item before adding this edited media.'),
        ),
      );
      return;
    }

    final previousPath = _editedFilePaths[asset.id];
    setState(() {
      if (!selected) _selectedAssets.add(asset);
      _editedFilePaths[asset.id] = filePath;
      if (asset.type == AssetType.video) {
        _editedDurationsSeconds[asset.id] = durationSeconds;
      } else {
        _editedDurationsSeconds.remove(asset.id);
      }
      _thumbnailCache.remove(asset.id);
    });
    if (previousPath != null && previousPath != filePath) {
      unawaited(_deleteTemporaryFile(previousPath));
    }
  }

  void _applyVideoEditDraft(
    AssetEntity asset,
    AttachmentVideoEditDraft draft,
  ) {
    final selected = _selectedAssets.any((item) => item.id == asset.id);
    if (!selected && _selectedAssets.length >= _maxSelection) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Remove an item before adding this video.'),
        ),
      );
      return;
    }
    setState(() {
      if (!selected) _selectedAssets.add(asset);
      _videoEditDrafts[asset.id] = draft;
      _editedDurationsSeconds[asset.id] = draft.durationSeconds;
    });
  }

  void _applyPhotoEditDraft(
    AssetEntity asset,
    AttachmentPhotoEditDraft draft,
  ) {
    final selected = _selectedAssets.any((item) => item.id == asset.id);
    if (!selected && _selectedAssets.length >= _maxSelection) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Remove an item before adding this photo.'),
        ),
      );
      return;
    }
    setState(() {
      if (!selected) _selectedAssets.add(asset);
      _photoEditDrafts[asset.id] = draft;
    });
  }

  Future<void> _openViewer(AssetEntity asset) async {
    final initialIndex = _assets.indexWhere((item) => item.id == asset.id);
    if (initialIndex < 0) return;

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.transparent,
      builder: (_) => AttachmentMediaViewer(
        assets: List<AssetEntity>.unmodifiable(_assets),
        initialIndex: initialIndex,
        editedFilePaths: Map<String, String>.of(_editedFilePaths),
        editedDurationsSeconds: Map<String, int>.of(_editedDurationsSeconds),
        videoEditDrafts:
            Map<String, AttachmentVideoEditDraft>.of(_videoEditDrafts),
        photoEditDrafts:
            Map<String, AttachmentPhotoEditDraft>.of(_photoEditDrafts),
        selectionOrder: _selectionOrderFor,
        selectedAssets: () => List<AssetEntity>.unmodifiable(_selectedAssets),
        onReorderSelection: _reorderSelection,
        onToggleSelection: _toggleSelection,
        onEdited: _applyEdit,
        onVideoEditDraftChanged: _applyVideoEditDraft,
        onPhotoEditDraftChanged: _applyPhotoEditDraft,
      ),
    );
  }

  void _submitSelection() {
    if (_selectedAssets.isEmpty) return;
    _submitted = true;
    Navigator.of(context).pop(
      AttachmentGalleryResult(
        assets: List<AssetEntity>.unmodifiable(_selectedAssets),
        caption: _captionController.text.trim(),
        editedFilePaths: Map<String, String>.unmodifiable(_editedFilePaths),
        editedDurationsSeconds:
            Map<String, int>.unmodifiable(_editedDurationsSeconds),
        videoEditDrafts:
            Map<String, AttachmentVideoEditDraft>.unmodifiable(_videoEditDrafts),
        photoEditDrafts:
            Map<String, AttachmentPhotoEditDraft>.unmodifiable(_photoEditDrafts),
      ),
    );
  }

  String _durationLabel(int seconds) {
    final minutes = seconds ~/ 60;
    final remainingSeconds = seconds % 60;
    final paddedSeconds = remainingSeconds.toString().padLeft(2, '0');
    return '$minutes:$paddedSeconds';
  }

  Widget _buildHeader() {
    final album = _selectedAlbum;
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
            tooltip: 'Choose folder',
            enabled: !_isLoading && _albums.isNotEmpty,
            onSelected: (path) => unawaited(_selectAlbum(path)),
            itemBuilder: (context) => _albums
                .map(
                  (path) => PopupMenuItem<AssetPathEntity>(
                    value: path,
                    child: Row(
                      children: [
                        Icon(
                          path.isAll
                              ? Icons.photo_library_outlined
                              : Icons.folder_outlined,
                          size: 18,
                          color: path.id == album?.id
                              ? Palette.accent
                              : Palette.accentText,
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            path.isAll ? 'Gallery' : path.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (path.id == album?.id) ...[
                          const SizedBox(width: 8),
                          const Icon(Icons.check_rounded,
                              color: Palette.accent, size: 17),
                        ],
                      ],
                    ),
                  ),
                )
                .toList(),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 190),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: Palette.background,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.folder_open_rounded,
                      color: Palette.accentText, size: 17),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      album == null || album.isAll ? 'All Photos' : album.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Palette.primaryText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 3),
                  const Icon(Icons.keyboard_arrow_down_rounded,
                      color: Palette.accentText, size: 18),
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.close_rounded, color: Palette.accentText),
            onPressed: () => Navigator.of(context).pop(),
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
              'Allow photo and video access to browse your gallery',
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

  Widget _buildLimitedAccessNotice() {
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: Palette.background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded,
              color: Palette.accentText, size: 17),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Gallery access is limited. Include videos in Android photo access settings.',
              style: TextStyle(color: Palette.accentText, fontSize: 11),
            ),
          ),
          TextButton(
            onPressed: () async {
              await PhotoManager.openSetting();
              if (mounted) await _loadGallery();
            },
            child: const Text('Manage'),
          ),
        ],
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

  Widget _buildMediaCell(AssetEntity asset) {
    final selectedOrder = _selectionOrderFor(asset);
    final isSelected = selectedOrder != null;
    final isEdited = _editedFilePaths.containsKey(asset.id) ||
        _videoEditDrafts.containsKey(asset.id) ||
        _photoEditDrafts.containsKey(asset.id);
    final durationSeconds =
        _editedDurationsSeconds[asset.id] ?? asset.duration;

    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Material(
            color: Palette.quaternary,
            child: InkWell(
              onTap: () => unawaited(_openViewer(asset)),
              child: FutureBuilder<Uint8List?>(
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
            ),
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
                        _durationLabel(durationSeconds),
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
          if (isEdited)
            Positioned(
              left: 6,
              top: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.64),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  'EDITED',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 8,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ),
          if (isSelected)
            IgnorePointer(
              child: ColoredBox(color: Colors.black.withValues(alpha: 0.18)),
            ),
          Positioned(
            top: 5,
            right: 5,
            child: Material(
              color: Colors.transparent,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => _toggleSelection(asset),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  width: 29,
                  height: 29,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isSelected ? Palette.accent : Colors.black38,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white,
                      width: isSelected ? 0 : 1.5,
                    ),
                  ),
                  child: isSelected
                      ? Text(
                          selectedOrder.toString(),
                          style: const TextStyle(
                            color: Palette.background,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        )
                      : null,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectionStrip() {
    if (_selectedAssets.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      height: 72,
      child: ReorderableListView.builder(
        scrollDirection: Axis.horizontal,
        buildDefaultDragHandles: false,
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        itemCount: _selectedAssets.length,
        onReorder: _reorderSelection,
        itemBuilder: (context, index) {
          final asset = _selectedAssets[index];
          return ReorderableDelayedDragStartListener(
            key: ValueKey<String>('gallery-selection-${asset.id}'),
            index: index,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: SizedBox(
                width: 58,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: Material(
                        color: Palette.quaternary,
                        borderRadius: BorderRadius.circular(8),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => unawaited(_openViewer(asset)),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: FutureBuilder<Uint8List?>(
                              future: _thumbnailFor(asset),
                              builder: (context, snapshot) {
                                final bytes = snapshot.data;
                                return bytes == null
                                    ? Container(color: Palette.quaternary)
                                    : Image.memory(bytes, fit: BoxFit.cover);
                              },
                            ),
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
                          (index + 1).toString(),
                          style: const TextStyle(
                            color: Palette.background,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    if (_editedFilePaths.containsKey(asset.id) ||
                        _videoEditDrafts.containsKey(asset.id) ||
                        _photoEditDrafts.containsKey(asset.id))
                      const Positioned(
                        right: 3,
                        bottom: 3,
                        child: Icon(Icons.edit_rounded,
                            color: Colors.white, size: 13),
                      ),
                    Positioned(
                      right: -5,
                      top: -5,
                      child: Material(
                        color: Palette.trinary,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => _removeSelection(asset),
                          child: const SizedBox(
                            width: 22,
                            height: 22,
                            child: Icon(Icons.close_rounded,
                                color: Palette.primaryText, size: 15),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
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
        if (_selectedAssets.isNotEmpty) ...[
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
                            _selectedAssets.length.toString(),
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

  Widget _buildMediaGrid(ScrollController scrollController) {
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.extentAfter < 520) {
          unawaited(_loadMore());
        }
        return false;
      },
      child: GridView.builder(
        controller: scrollController,
        padding: const EdgeInsets.fromLTRB(2, 0, 2, 4),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: 2,
          mainAxisSpacing: 2,
          childAspectRatio: 1,
        ),
        itemCount: _assets.length + (_hasMore ? 3 : 0),
        itemBuilder: (context, index) {
          if (index >= _assets.length) {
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
          return _buildMediaCell(_assets[index]);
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
                          : Column(
                              children: [
                                if (_permissionLimited)
                                  _buildLimitedAccessNotice(),
                                Expanded(
                                  child: _assets.isEmpty
                                      ? _buildEmptyState()
                                      : _buildMediaGrid(scrollController),
                                ),
                              ],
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
