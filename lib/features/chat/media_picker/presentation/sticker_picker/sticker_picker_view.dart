import 'dart:async';

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/chat/media_picker/local_media_preview_tile.dart';
import 'package:telware_cross_platform/features/chat/models/sticker_models.dart';
import 'package:telware_cross_platform/features/chat/repository/sticker_repository.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_chat_visual_tokens.dart';

class StickerPickerView extends StatefulWidget {
  const StickerPickerView({
    super.key,
    required this.onStickerSelected,
  });

  final Future<bool> Function(String stickerName) onStickerSelected;

  @override
  State<StickerPickerView> createState() => _StickerPickerViewState();
}

class _StickerPickerViewState extends State<StickerPickerView> {
  final StickerRepository _repository = StickerRepository();
  final ScrollController _gridController = ScrollController();

  StickerCatalog? _catalog;
  StickerPreferences _preferences = const StickerPreferences();
  String _activeCollection = 'recent';
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _sendingToken;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _gridController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    // Render the last known catalog immediately, including while offline.
    final cached = await _repository.loadCachedCatalog();
    if (!mounted) return;
    if (cached != null) {
      setState(() {
        _catalog = cached;
        _preferences = cached.preferences;
        _loading = false;
        _error = null;
      });
    }
    try {
      // Always revalidate in the background, even when a cached catalog exists.
      final catalog = await _repository.loadCatalog();
      if (!mounted) return;
      setState(() {
        _catalog = catalog;
        _preferences = catalog.preferences;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  List<StickerItem> _itemsForTokens(List<String> tokens) {
    final catalog = _catalog;
    if (catalog == null || tokens.isEmpty) return const <StickerItem>[];
    final byName = <String, StickerItem>{
      for (final sticker in catalog.stickers) sticker.name: sticker,
    };
    final installedPacks = _preferences.enabledPacks.toSet();
    return tokens
        .map((token) => byName[token])
        .whereType<StickerItem>()
        .where((sticker) =>
            sticker.isSendable && installedPacks.contains(sticker.packSlug))
        .toList(growable: false);
  }

  List<_StickerCollection> _collections() {
    final catalog = _catalog;
    if (catalog == null) return const <_StickerCollection>[];
    final result = <_StickerCollection>[
      _StickerCollection(
        id: 'recent',
        title: 'Recent',
        icon: Icons.access_time_rounded,
        stickers: _itemsForTokens(_preferences.recent),
      ),
      _StickerCollection(
        id: 'favorites',
        title: 'Favorites',
        icon: Icons.star_outline_rounded,
        stickers: _itemsForTokens(_preferences.favorites),
      ),
    ];
    final enabledPacks = _preferences.enabledPacks.toSet();
    for (final pack in catalog.packs) {
      if (!enabledPacks.contains(pack.slug) || pack.sendableStickers.isEmpty) {
        continue;
      }
      result.add(_StickerCollection(
        id: 'pack:${pack.slug}',
        title: pack.title,
        icon: Icons.sticky_note_2_outlined,
        stickers: pack.sendableStickers,
        pack: pack,
        preview: pack.previewSticker,
      ));
    }
    return result;
  }

  void _selectCollection(String id) {
    if (_activeCollection == id) return;
    setState(() => _activeCollection = id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_gridController.hasClients) _gridController.jumpTo(0);
    });
  }

  Future<void> _send(StickerItem sticker) async {
    if (_sendingToken != null) return;
    setState(() => _sendingToken = sticker.name);
    try {
      final sent = await widget.onStickerSelected(sticker.name);
      if (!mounted) return;
      if (sent) {
        final recent = <String>[
          sticker.name,
          ..._preferences.recent.where((item) => item != sticker.name),
        ].take(40).toList(growable: false);
        setState(() {
          _preferences = _preferences.copyWith(recent: recent);
          _sendingToken = null;
        });
      } else {
        setState(() => _sendingToken = null);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not send this sticker.')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _sendingToken = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not send this sticker.')),
      );
    }
  }

  Future<void> _savePreferences(StickerPreferences next) async {
    if (_saving) return;
    final previous = _preferences;
    setState(() {
      _preferences = next;
      _saving = true;
    });
    try {
      final saved = await _repository.savePreferences(next);
      if (!mounted) return;
      setState(() => _preferences = saved);
    } catch (error) {
      if (!mounted) return;
      setState(() => _preferences = previous);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save sticker settings.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _toggleFavorite(StickerItem sticker) async {
    final favorites = List<String>.from(_preferences.favorites);
    if (favorites.contains(sticker.name)) {
      favorites.remove(sticker.name);
    } else {
      favorites.insert(0, sticker.name);
      if (favorites.length > 100) favorites.removeLast();
    }
    await _savePreferences(_preferences.copyWith(favorites: favorites));
  }

  Future<void> _togglePack(StickerPack pack) async {
    final enabled = List<String>.from(_preferences.enabledPacks);
    if (enabled.contains(pack.slug)) {
      enabled.remove(pack.slug);
    } else {
      enabled.add(pack.slug);
    }
    await _savePreferences(_preferences.copyWith(enabledPacks: enabled));
    if (!mounted) return;
    if (!enabled.contains(pack.slug) &&
        _activeCollection == 'pack:${pack.slug}') {
      _selectCollection('recent');
    }
  }

  Future<void> _showStickerActions(StickerItem sticker) async {
    final favorite = _preferences.favorites.contains(sticker.name);
    final pack = _catalog?.findPackForSticker(sticker.name);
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
                favorite ? Icons.star_rounded : Icons.star_outline_rounded,
              ),
              title: Text(favorite ? 'Remove from Favorites' : 'Add to Favorites'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                unawaited(_toggleFavorite(sticker));
              },
            ),
            if (pack != null)
              ListTile(
                leading: const Icon(Icons.grid_view_rounded),
                title: const Text('Open Sticker Pack'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _showPackDetails(pack);
                },
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPackDetails(StickerPack pack) async {
    final installed = _preferences.enabledPacks.contains(pack.slug);
    final stickers = pack.sendableStickers;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: ZenoraThemeColors.of(context).composerSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(sheetContext).size.height * 0.78,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: ZenoraThemeColors.of(sheetContext)
                      .composerSecondaryText
                      .withOpacity(.35),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            pack.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${stickers.length} stickers',
                            style: TextStyle(
                              fontSize: 12,
                              color: ZenoraThemeColors.of(sheetContext)
                                  .composerSecondaryText,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _saving
                        ? null
                        : () {
                            Navigator.of(sheetContext).pop();
                            unawaited(_togglePack(pack));
                          },
                    child: Text(installed ? 'Remove Pack' : 'Add Pack'),
                  ),
                ),
              ),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 18),
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: stickers.length,
                  itemBuilder: (context, index) {
                    final sticker = stickers[index];
                    return Material(
                      color: ZenoraThemeColors.of(context).composerSurface,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () async {
                          final sent =
                              await widget.onStickerSelected(sticker.name);
                          if (sheetContext.mounted && sent) {
                            Navigator.of(sheetContext).pop();
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: LocalMediaPreviewTile(
                            url: sticker.url,
                            mime: sticker.mime,
                            fileName: sticker.name,
                            animate: sticker.isAnimatedVideo ||
                                sticker.mime.toLowerCase() == 'image/gif' ||
                                sticker.mime.toLowerCase() == 'image/webp',
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCollectionStrip(List<_StickerCollection> collections) {
    final colors = ZenoraThemeColors.of(context);
    return SizedBox(
      height: ZenoraChatSpacing.pickerStripHeight,
      child: Row(
        children: [
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsetsDirectional.fromSTEB(8, 6, 8, 6),
              scrollDirection: Axis.horizontal,
              itemCount: collections.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final item = collections[index];
                final selected = item.id == _activeCollection;
                return Tooltip(
                  message: item.title,
                  waitDuration: const Duration(milliseconds: 450),
                  child: Material(
                    color: selected
                        ? Theme.of(context).colorScheme.primary.withOpacity(.16)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(13),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(13),
                      onTap: () => _selectCollection(item.id),
                      onLongPress: item.pack == null
                          ? null
                          : () => _showPackDetails(item.pack!),
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: item.preview != null
                            ? Padding(
                                padding: const EdgeInsets.all(5),
                                child: LocalMediaPreviewTile(
                                  url: item.preview!.url,
                                  mime: item.preview!.mime,
                                  fileName: item.preview!.name,
                                  animate: false,
                                  borderRadius: 8,
                                ),
                              )
                            : Icon(
                                item.icon,
                                size: 21,
                                color: selected
                                    ? Theme.of(context).colorScheme.primary
                                    : colors.composerSecondaryText,
                              ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: Tooltip(
              message: 'Manage Sticker Packs',
              child: Material(
                color: Theme.of(context).colorScheme.primary.withOpacity(.10),
                borderRadius: BorderRadius.circular(13),
                child: InkWell(
                  borderRadius: BorderRadius.circular(13),
                  onTap: _catalog == null ? null : _showPackManager,
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      Icons.add_rounded,
                      size: 23,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showPackManager() async {
    final catalog = _catalog;
    if (catalog == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: ZenoraThemeColors.of(context).composerSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final enabled = _preferences.enabledPacks.toSet();
          final availablePacks = catalog.packs
              .where((pack) => pack.sendableStickers.isNotEmpty)
              .toList(growable: false);
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.of(sheetContext).size.height * .72,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 8, 12, 12),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Manage Sticker Packs',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          '${enabled.length} added',
                          style: TextStyle(
                            fontSize: 12,
                            color: ZenoraThemeColors.of(sheetContext)
                                .composerSecondaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: availablePacks.length,
                      separatorBuilder: (_, __) => Divider(
                        height: 1,
                        color: ZenoraThemeColors.of(sheetContext)
                            .composerSecondaryText
                            .withOpacity(.10),
                      ),
                      itemBuilder: (context, index) {
                        final pack = availablePacks[index];
                        final isAdded = enabled.contains(pack.slug);
                        final preview = pack.previewSticker;
                        final saving = _saving;
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 3,
                          ),
                          leading: SizedBox(
                            width: 48,
                            height: 48,
                            child: preview == null
                                ? Icon(
                                    Icons.sticky_note_2_outlined,
                                    color: ZenoraThemeColors.of(context)
                                        .composerSecondaryText,
                                  )
                                : LocalMediaPreviewTile(
                                    url: preview.url,
                                    mime: preview.mime,
                                    fileName: preview.name,
                                    animate: false,
                                    borderRadius: 8,
                                  ),
                          ),
                          title: Text(
                            pack.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${pack.sendableStickers.length} stickers',
                            style: TextStyle(
                              fontSize: 12,
                              color: ZenoraThemeColors.of(context)
                                  .composerSecondaryText,
                            ),
                          ),
                          trailing: saving
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : IconButton(
                                  tooltip: isAdded ? 'Remove Pack' : 'Add Pack',
                                  onPressed: () async {
                                    final pending = _togglePack(pack);
                                    if (sheetContext.mounted) {
                                      setSheetState(() {});
                                    }
                                    await pending;
                                    if (sheetContext.mounted) {
                                      setSheetState(() {});
                                    }
                                  },
                                  icon: Icon(
                                    isAdded
                                        ? Icons.check_circle_rounded
                                        : Icons.add_circle_outline_rounded,
                                    color: isAdded
                                        ? Theme.of(context).colorScheme.primary
                                        : ZenoraThemeColors.of(context)
                                            .composerSecondaryText,
                                  ),
                                ),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: TextButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: const Text('Done'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
  Widget _buildGrid(List<StickerItem> stickers) {
    if (stickers.isEmpty) {
      return Center(
        child: Text(
          _activeCollection == 'recent'
              ? 'No recently used stickers.'
              : _activeCollection == 'favorites'
                  ? 'No favorite stickers yet.'
                  : 'This pack has no stickers.',
          style: TextStyle(
            color: ZenoraThemeColors.of(context).composerSecondaryText,
            fontSize: 12,
          ),
        ),
      );
    }

    return GridView.builder(
      key: PageStorageKey<String>('sticker-grid:$_activeCollection'),
      controller: _gridController,
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
      cacheExtent: 420,
      addAutomaticKeepAlives: false,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        crossAxisSpacing: 5,
        mainAxisSpacing: 5,
      ),
      itemCount: stickers.length,
      itemBuilder: (context, index) {
        final sticker = stickers[index];
        final busy = _sendingToken == sticker.name;
        return Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          child: InkWell(
            borderRadius: BorderRadius.circular(11),
            onTap: busy ? null : () => _send(sticker),
            onLongPress: busy ? null : () => _showStickerActions(sticker),
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  LocalMediaPreviewTile(
                    url: sticker.url,
                    mime: sticker.mime,
                    fileName: sticker.name,
                    animate: sticker.isAnimatedVideo ||
                        sticker.mime.toLowerCase() == 'image/gif' ||
                        sticker.mime.toLowerCase() == 'image/webp',
                    borderRadius: 7,
                  ),
                  if (busy)
                    const Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ZenoraThemeColors.of(context);
    final collections = _collections();
    _StickerCollection? active;
    for (final collection in collections) {
      if (collection.id == _activeCollection) {
        active = collection;
        break;
      }
    }
    return ColoredBox(
      color: colors.composerSurface,
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: ZenoraChatSpacing.normal),
              Expanded(
                child: Text(
                  'Stickers',
                  style: TextStyle(
                    color: colors.composerSecondaryText,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (_saving)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 15),
                  child: SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 1.8),
                  ),
                ),
              IconButton(
                tooltip: 'Refresh stickers',
                visualDensity: VisualDensity.compact,
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh_rounded, size: 19),
                color: colors.composerSecondaryText,
              ),
            ],
          ),
          if (collections.isNotEmpty) _buildCollectionStrip(collections),
          Expanded(
            child: _loading
                ? const SizedBox.expand()
                : _error != null && _catalog == null
                    ? Center(
                        child: TextButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Try Again'),
                        ),
                      )
                    : _buildGrid(active?.stickers ?? const <StickerItem>[]),
          ),
        ],
      ),
    );
  }
}

class _StickerCollection {
  const _StickerCollection({
    required this.id,
    required this.title,
    required this.icon,
    required this.stickers,
    this.pack,
    this.preview,
  });

  final String id;
  final String title;
  final IconData icon;
  final List<StickerItem> stickers;
  final StickerPack? pack;
  final StickerItem? preview;
}
