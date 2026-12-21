import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

enum _AttachmentGallerySendAction { asFile, withoutGrouping }

class AttachmentGalleryResult {
  const AttachmentGalleryResult({
    required this.assets,
    required this.caption,
    this.sendAsFile = false,
    this.sendWithoutGrouping = false,
  });

  final List<AssetEntity> assets;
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

class _AttachmentGallerySheetState extends State<AttachmentGallerySheet> {
  static const int _pageSize = 60;
  static const int _maxSelection = 10;
  static final FilterOptionGroup _galleryFilter = FilterOptionGroup(
    imageOption: const FilterOption(),
    videoOption: const FilterOption(),
    orders: <OrderOption>[
      OrderOption(type: OrderOptionType.createDate, asc: false),
    ],
  );

  final TextEditingController _captionController = TextEditingController();
  final Map<String, Future<Uint8List?>> _thumbnailCache =
      <String, Future<Uint8List?>>{};

  List<AssetPathEntity> _albums = <AssetPathEntity>[];
  AssetPathEntity? _selectedAlbum;
  List<AssetEntity> _assets = <AssetEntity>[];
  final List<AssetEntity> _selectedAssets = <AssetEntity>[];

  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _permissionDenied = false;
  bool _hasMore = false;
  String? _error;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_loadGallery());
  }

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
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

  void _submitSelection({
    bool sendAsFile = false,
    bool sendWithoutGrouping = false,
  }) {
    if (_selectedAssets.isEmpty) return;
    Navigator.of(context).pop(
      AttachmentGalleryResult(
        assets: List<AssetEntity>.unmodifiable(_selectedAssets),
        caption: _captionController.text.trim(),
        sendAsFile: sendAsFile,
        sendWithoutGrouping: sendWithoutGrouping,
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
            enabled: !_isLoading && _selectedAssets.isNotEmpty,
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
                enabled: _selectedAssets.length > 1,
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
    if (_selectedAssets.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      height: 72,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        scrollDirection: Axis.horizontal,
        itemCount: _selectedAssets.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final asset = _selectedAssets[index];
          return SizedBox(
            width: 58,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox.expand(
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
                    onTap: () => _removeSelection(asset),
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
                            '${_selectedAssets.length}',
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
                          : _assets.isEmpty
                              ? _buildEmptyState()
                              : NotificationListener<ScrollNotification>(
                                  onNotification: (notification) {
                                    if (notification.metrics.extentAfter < 520) {
                                      unawaited(_loadMore());
                                    }
                                    return false;
                                  },
                                  child: GridView.builder(
                                    controller: scrollController,
                                    padding: const EdgeInsets.fromLTRB(2, 0, 2, 4),
                                    gridDelegate:
                                        const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 3,
                                      crossAxisSpacing: 2,
                                      mainAxisSpacing: 2,
                                      childAspectRatio: 1,
                                    ),
                                    itemCount:
                                        _assets.length + (_hasMore ? 3 : 0),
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
