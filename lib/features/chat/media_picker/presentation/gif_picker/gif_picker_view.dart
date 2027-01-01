import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/chat/media_picker/local_media_preview_tile.dart';
import 'package:telware_cross_platform/features/chat/media_picker/media_preview_cache.dart';
import 'package:telware_cross_platform/features/chat/models/gif_models.dart';
import 'package:telware_cross_platform/features/chat/repository/gif_repository.dart';

/// Native GIF picker. The default Tenor feed is intentionally presented
/// without search, trending sections or categories. Posters are generated
/// locally from each original source by LocalMediaPreviewTile.
class GifPickerView extends StatefulWidget {
  const GifPickerView({
    super.key,
    required this.onGifSelected,
  });

  final Future<bool> Function(GifItem gif) onGifSelected;

  @override
  State<GifPickerView> createState() => _GifPickerViewState();
}

class _GifPickerViewState extends State<GifPickerView> {
  final GifRepository _repository = GifRepository();
  final ScrollController _feedScrollController = ScrollController();
  final Set<String> _busyItems = <String>{};

  List<GifItem> _feed = <GifItem>[];
  List<GifItem> _recent = <GifItem>[];
  List<GifItem> _saved = <GifItem>[];
  String _nextCursor = '';
  int _selectedTab = 0;
  bool _loading = true;
  bool _refreshing = false;
  bool _feedLoading = false;
  bool _feedEndReached = false;
  String? _feedError;
  String? _savedError;

  @override
  void initState() {
    super.initState();
    _feedScrollController.addListener(_onFeedScroll);
    unawaited(_load());
  }

  @override
  void dispose() {
    _feedScrollController.removeListener(_onFeedScroll);
    _feedScrollController.dispose();
    super.dispose();
  }

  String _itemKey(GifItem gif) => gif.uploadId > 0
      ? 'upload-${gif.uploadId}'
      : 'tenor-${gif.tenorId}';

  Future<File> _recentFile() =>
      MediaPreviewCache.instance.accountFile('gif_recent_v2.json');

  Future<List<GifItem>> _readRecent() async {
    try {
      final file = await _recentFile();
      if (!await file.exists()) return <GifItem>[];
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return <GifItem>[];
      final seen = <String>{};
      return decoded
          .whereType<Map>()
          .map((item) => GifItem.fromSavedMap(
                item.map((key, value) => MapEntry(key.toString(), value)),
              ))
          .where((item) {
            final key = _itemKey(item);
            return item.uploadId > 0 && seen.add(key);
          })
          .take(30)
          .toList(growable: false);
    } catch (error) {
      debugPrint('Local GIF recents read failed: $error');
      return <GifItem>[];
    }
  }

  Future<void> _persistRecent() async {
    try {
      final file = await _recentFile();
      final payload = _recent.take(30).map((gif) => <String, dynamic>{
        'upload_id': gif.uploadId,
        'tenor_id': gif.tenorId,
        'title': gif.title,
        'url': gif.url,
        'thumbnail_url': gif.previewUrl,
        'download_url': gif.downloadUrl,
        'stored_name': gif.storedName,
        'file_path': gif.filePath,
        'name': gif.name,
        'mime': gif.mime,
        'width': gif.width,
        'height': gif.height,
        'size_bytes': gif.sizeBytes,
        'duration': gif.duration,
      }).toList(growable: false);
      await file.writeAsString(jsonEncode(payload), flush: true);
    } catch (error) {
      debugPrint('Local GIF recents write failed: $error');
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = _feed.isEmpty && _recent.isEmpty && _saved.isEmpty;
      _refreshing = _feed.isNotEmpty || _recent.isNotEmpty || _saved.isNotEmpty;
      _feedError = null;
      _savedError = null;
    });

    final localRecent = await _readRecent();
    if (!mounted) return;
    setState(() => _recent = localRecent);

    unawaited(_loadFeatured(reset: true));
    unawaited(_loadSaved());
  }

  Future<void> _loadFeatured({bool reset = false}) async {
    if (_feedLoading || (!reset && _feedEndReached)) return;
    if (!mounted) return;
    setState(() {
      _feedLoading = true;
      if (reset) _feedError = null;
    });
    try {
      final page = await _repository.searchGifs(
        query: '',
        cursor: reset ? null : _nextCursor,
        limit: 24,
      );
      if (!mounted) return;
      final nextItems = reset ? <GifItem>[] : List<GifItem>.from(_feed);
      final seen = nextItems.map((item) => item.tenorId).toSet();
      for (final gif in page.gifs) {
        if (gif.tenorId.isNotEmpty && seen.add(gif.tenorId)) {
          nextItems.add(gif);
        }
      }
      setState(() {
        _feed = nextItems;
        _nextCursor = page.next;
        _feedEndReached = page.next.isEmpty || page.gifs.isEmpty;
        _feedLoading = false;
        _loading = false;
        _refreshing = false;
        _feedError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _feedLoading = false;
        _loading = false;
        _refreshing = false;
        _feedError = error.toString();
      });
    }
  }

  Future<void> _loadSaved() async {
    try {
      final saved = await _repository.loadSavedGifs();
      if (!mounted) return;
      setState(() {
        _saved = saved;
        _savedError = null;
        _loading = false;
        _refreshing = false;
      });
      unawaited(_persistRecent());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _savedError = error.toString();
        _loading = false;
        _refreshing = false;
      });
    }
  }

  void _onFeedScroll() {
    if (!_feedScrollController.hasClients || _feedLoading || _feedEndReached) {
      return;
    }
    final position = _feedScrollController.position;
    if (position.maxScrollExtent - position.pixels < 560) {
      unawaited(_loadFeatured());
    }
  }

  Future<LocalPickerMedia?> _prepareLocalSource(GifItem gif) {
    return MediaPreviewCache.instance.resolve(
      url: gif.url,
      mime: gif.mime,
      fileName: gif.name,
      localFilePath: gif.filePath,
    );
  }

  Future<void> _send(GifItem gif) async {
    final key = _itemKey(gif);
    if (!_busyItems.add(key)) return;
    if (mounted) setState(() {});
    try {
      // The original is already in the local preview cache in normal use.
      // Resolve it again here to preserve its local path in Recent.
      final local = await _prepareLocalSource(gif);
      final imported = gif.uploadId > 0
          ? gif
          : await _repository.importGif(gif.tenorId);
      if (imported.uploadId <= 0) {
        throw const FormatException('GIF import did not return an upload ID.');
      }
      final ready = local == null
          ? imported
          : imported.copyWith(filePath: local.sourceFile.path);
      final sent = await widget.onGifSelected(ready);
      if (!mounted) return;
      if (sent) {
        setState(() {
          _recent.removeWhere((item) => item.uploadId == ready.uploadId);
          _recent.insert(0, ready);
          if (_recent.length > 30) _recent.removeRange(30, _recent.length);
        });
        unawaited(_persistRecent());
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not send this GIF.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not send this GIF. Please try again.')),
        );
      }
      debugPrint('GIF send/import failed: $error');
    } finally {
      _busyItems.remove(key);
      if (mounted) setState(() {});
    }
  }

  Future<void> _showActions(GifItem gif, {required bool saved}) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: ZenoraThemeColors.of(context).composerSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                saved ? Icons.bookmark_remove_outlined : Icons.bookmark_add_outlined,
              ),
              title: Text(saved ? 'Remove from Saved GIFs' : 'Save GIF'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(_toggleSaved(gif, saved: saved));
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleSaved(GifItem gif, {required bool saved}) async {
    final key = _itemKey(gif);
    if (!_busyItems.add(key)) return;
    if (mounted) setState(() {});
    try {
      if (saved) {
        if (gif.uploadId > 0) {
          await _repository.removeSavedGif(gif.uploadId);
        }
        if (mounted) {
          setState(() => _saved.removeWhere((item) => item.uploadId == gif.uploadId));
        }
      } else {
        final local = await _prepareLocalSource(gif);
        final imported = gif.uploadId > 0
            ? gif
            : await _repository.importGif(gif.tenorId);
        if (imported.uploadId <= 0) {
          throw const FormatException('GIF import did not return an upload ID.');
        }
        await _repository.saveGif(imported.uploadId);
        final savedItem = local == null
            ? imported
            : imported.copyWith(filePath: local.sourceFile.path);
        if (mounted && !_saved.any((item) => item.uploadId == savedItem.uploadId)) {
          setState(() => _saved.insert(0, savedItem));
        }
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update Saved GIFs.')),
        );
      }
    } finally {
      _busyItems.remove(key);
      if (mounted) setState(() {});
    }
  }

  Widget _tabButton(String title, int index, ZenoraThemeColors colors) {
    final selected = _selectedTab == index;
    return InkWell(
      onTap: () => setState(() => _selectedTab = index),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: TextStyle(
                color: selected
                    ? Theme.of(context).colorScheme.primary
                    : colors.composerSecondaryText,
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            const SizedBox(height: 4),
            Container(
              height: 2,
              width: selected ? 28 : 0,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabs() {
    final colors = ZenoraThemeColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 5, 8, 8),
      child: Row(
        children: [
          _tabButton('GIFs', 0, colors),
          const SizedBox(width: 18),
          _tabButton('Recent', 1, colors),
          const SizedBox(width: 18),
          _tabButton('Saved', 2, colors),
          const Spacer(),
          if (_refreshing)
            const Padding(
              padding: EdgeInsets.all(8),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 1.8),
              ),
            )
          else
            IconButton(
              tooltip: 'Refresh GIFs',
              visualDensity: VisualDensity.compact,
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded, size: 19),
              color: colors.composerSecondaryText,
            ),
        ],
      ),
    );
  }

  Widget _buildGrid(List<GifItem> items, {required bool saved, bool feed = false}) {
    final error = feed ? _feedError : saved ? _savedError : null;
    if (items.isEmpty) {
      if (_loading || (feed && _feedLoading)) return const SizedBox.expand();
      if (error != null) {
        return Center(
          child: TextButton.icon(
            onPressed: feed
                ? () => _loadFeatured(reset: true)
                : _loadSaved,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Try Again'),
          ),
        );
      }
      return Center(
        child: Text(
          saved
              ? 'No saved GIFs yet.'
              : feed
                  ? 'No GIFs available.'
                  : 'No recent GIFs yet.',
          style: TextStyle(
            color: ZenoraThemeColors.of(context).composerSecondaryText,
            fontSize: 12,
          ),
        ),
      );
    }

    return CustomScrollView(
      controller: feed ? _feedScrollController : null,
      key: PageStorageKey<String>(
        feed ? 'gif-picker-feed' : saved ? 'gif-picker-saved' : 'gif-picker-recent',
      ),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
          sliver: SliverMasonryGrid.count(
            crossAxisCount: 3,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            childCount: items.length,
            itemBuilder: (context, index) {
              final gif = items[index];
              // Always use the original source URL. preview_url is deliberately
              // ignored: the poster comes from local decoding on this device.
              final busy = _busyItems.contains(_itemKey(gif));
              final aspect = gif.width > 0 && gif.height > 0
                  ? (gif.width / gif.height).clamp(.68, 1.65).toDouble()
                  : 1.0;
              return AspectRatio(
                aspectRatio: aspect,
                child: Material(
                  color: ZenoraThemeColors.of(context).composerSurface,
                  borderRadius: BorderRadius.circular(10),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: busy ? null : () => _send(gif),
                    onLongPress: busy
                        ? null
                        : () => _showActions(gif, saved: saved),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        LocalMediaPreviewTile(
                          url: gif.url,
                          mime: gif.mime,
                          fileName: gif.name,
                          localFilePath: gif.filePath,
                          fit: BoxFit.cover,
                          animate: true,
                          borderRadius: 10,
                        ),
                        if (busy)
                          const Center(
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        if (gif.sizeBytes > 0)
                          Positioned(
                            left: 5,
                            top: 5,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black.withOpacity(.55),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 2,
                                ),
                                child: Text(
                                  _formatSize(gif.sizeBytes),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w600,
                                  ),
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
        ),
        if (feed && _feedLoading)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 1.8),
                ),
              ),
            ),
          ),
      ],
    );
  }

  String _formatSize(int bytes) {
    if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final colors = ZenoraThemeColors.of(context);
    final items = _selectedTab == 0
        ? _feed
        : _selectedTab == 1
            ? _recent
            : _saved;
    return ColoredBox(
      color: colors.composerSurface,
      child: Column(
        children: [
          _buildTabs(),
          Expanded(
            child: _selectedTab == 0
                ? _buildGrid(items, saved: false, feed: true)
                : _buildGrid(items, saved: _selectedTab == 2),
          ),
        ],
      ),
    );
  }
}
