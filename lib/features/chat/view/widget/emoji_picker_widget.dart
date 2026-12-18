import 'dart:async';

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/models/sticker_models.dart';
import 'package:telware_cross_platform/features/chat/repository/sticker_repository.dart';
import 'package:telware_cross_platform/features/chat/repository/zenora_gif_repository.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_media_preview.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_pack_sheet.dart';

class EmojiPickerWidget extends StatelessWidget {
  EmojiPickerWidget({
    super.key,
    required this.textEditingController,
    required this.emojiShowing,
    required this.onSelectedMedia,
    required this.onStickerSelected,
    this.onEmojiSelected,
    this.onBackspacePressed,
  });

  final TextEditingController textEditingController;
  final bool emojiShowing;
  final void Function(Category? category, Emoji? emoji)? onEmojiSelected;
  final void Function(String filePath, String type) onSelectedMedia;
  final Future<bool> Function(String stickerName) onStickerSelected;
  final void Function()? onBackspacePressed;
  final ScrollController _scrollController = ScrollController();

  Widget _tab(String label, IconData icon) => Tab(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Offstage(
      offstage: !emojiShowing,
      child: SizedBox(
        height: 300,
        child: DefaultTabController(
          length: 3,
          child: Column(
            children: [
              Expanded(
                child: TabBarView(
                  children: [
                    EmojiPicker(
                      key: GlobalKeyCategoryManager.addKey('emojiPicker'),
                      textEditingController: textEditingController,
                      scrollController: _scrollController,
                      config: const Config(
                        checkPlatformCompatibility: true,
                        emojiViewConfig: EmojiViewConfig(
                          emojiSizeMax: 28,
                          backgroundColor: Palette.trinary,
                        ),
                        categoryViewConfig: CategoryViewConfig(
                          backgroundColor: Palette.trinary,
                          dividerColor: Palette.trinary,
                          iconColor: Palette.accentText,
                          extraTab: CategoryExtraTab.SEARCH,
                        ),
                        bottomActionBarConfig: BottomActionBarConfig(
                          backgroundColor: Palette.trinary,
                          buttonColor: Palette.trinary,
                          buttonIconColor: Palette.accentText,
                          showSearchViewButton: false,
                        ),
                        searchViewConfig: SearchViewConfig(
                          backgroundColor: Palette.trinary,
                          buttonIconColor: Palette.accentText,
                        ),
                      ),
                      onEmojiSelected: onEmojiSelected,
                    ),
                    _StickerPickerPanel(onStickerSelected: onStickerSelected),
                    _GifPickerPanel(onSelectedMedia: onSelectedMedia),
                  ],
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  color: Palette.trinary,
                  border: Border(
                    top: BorderSide(color: Palette.accentText.withOpacity(.12)),
                  ),
                ),
                child: TabBar(
                  key: GlobalKeyCategoryManager.addKey('emojiPickerTabBar'),
                  dividerHeight: 0,
                  labelColor: Palette.accent,
                  unselectedLabelColor: Palette.accentText.withOpacity(.68),
                  indicatorColor: Palette.accent,
                  indicatorSize: TabBarIndicatorSize.label,
                  indicatorWeight: 2,
                  tabs: [
                    _tab('Emoji', Icons.emoji_emotions_outlined),
                    _tab('Stickers', Icons.sticky_note_2_outlined),
                    _tab('GIF', Icons.gif_box_outlined),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StickerPickerPanel extends StatefulWidget {
  const _StickerPickerPanel({required this.onStickerSelected});

  final Future<bool> Function(String stickerName) onStickerSelected;

  @override
  State<_StickerPickerPanel> createState() => _StickerPickerPanelState();
}

class _StickerPickerPanelState extends State<_StickerPickerPanel> {
  final StickerRepository _repository = StickerRepository();
  StickerCatalog? _catalog;
  StickerPreferences _preferences = const StickerPreferences();
  String _collection = 'recent';
  bool _loading = true;
  bool _saving = false;
  String? _error;
  final ScrollController _stickerGridController = ScrollController();
  bool _autoSwitchingCollection = false;

  List<String> get _orderedCollections => <String>[
    'recent',
    'favorites',
    ...?_catalog?.installedPacks.map((pack) => 'pack:${pack.slug}'),
  ];

  void _switchCollection(String key) {
    if (_collection == key) return;
    setState(() => _collection = key);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_stickerGridController.hasClients) {
        _stickerGridController.jumpTo(0);
      }
      _autoSwitchingCollection = false;
    });
  }

  void _handleStickerGridScroll() {
    if (_autoSwitchingCollection || !_stickerGridController.hasClients) return;
    final position = _stickerGridController.position;
    if (position.extentAfter > 18 || position.maxScrollExtent <= 0) return;
    final collections = _orderedCollections;
    final current = collections.indexOf(_collection);
    if (current < 0 || current >= collections.length - 1) return;
    _autoSwitchingCollection = true;
    _switchCollection(collections[current + 1]);
  }

  @override
  void initState() {
    super.initState();
    _stickerGridController.addListener(_handleStickerGridScroll);
    unawaited(_load());
  }

  @override
  void dispose() {
    _stickerGridController.removeListener(_handleStickerGridScroll);
    _stickerGridController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final catalog = await _repository.loadCatalog();
      if (!mounted) return;
      setState(() {
        _catalog = catalog;
        _preferences = catalog.preferences;
        _loading = false;
        if (_collection.startsWith('pack:') &&
            !_preferences.enabledPacks.contains(_collection.substring(5))) {
          _collection = 'recent';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  List<StickerItem> _visibleItems() {
    final catalog = _catalog;
    if (catalog == null) return const <StickerItem>[];
    final byName = <String, StickerItem>{
      for (final item in catalog.stickers) item.name: item,
    };
    if (_collection == 'recent') {
      return _preferences.recent
          .map((token) => byName[token])
          .whereType<StickerItem>()
          .where((item) => item.isSendable)
          .toList(growable: false);
    }
    if (_collection == 'favorites') {
      return _preferences.favorites
          .map((token) => byName[token])
          .whereType<StickerItem>()
          .where((item) => item.isSendable)
          .toList(growable: false);
    }
    if (_collection.startsWith('pack:')) {
      final slug = _collection.substring(5);
      if (!_preferences.enabledPacks.contains(slug)) return const <StickerItem>[];
      for (final pack in catalog.packs) {
        if (pack.slug == slug) return pack.sendableStickers;
      }
    }
    return const <StickerItem>[];
  }

  Future<void> _toggleFavorite(StickerItem sticker) async {
    if (_saving) return;
    setState(() => _saving = true);
    final favorites = List<String>.from(_preferences.favorites);
    if (favorites.contains(sticker.name)) {
      favorites.remove(sticker.name);
    } else {
      favorites.insert(0, sticker.name);
      if (favorites.length > 100) favorites.removeLast();
    }
    try {
      final saved = await _repository.savePreferences(
        _preferences.copyWith(favorites: favorites),
      );
      if (mounted) setState(() => _preferences = saved);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save favorites. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _send(StickerItem sticker) async {
    if (_saving) return;
    final sent = await widget.onStickerSelected(sticker.name);
    if (!mounted || !sent) return;
    final recent = <String>[
      sticker.name,
      ..._preferences.recent.where((item) => item != sticker.name),
    ].take(40).toList(growable: false);
    setState(() => _preferences = _preferences.copyWith(recent: recent));
  }

  Future<void> _openPackManager() async {
    final catalog = _catalog;
    if (catalog == null || _saving) return;
    final saved = await showModalBottomSheet<StickerPreferences>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Palette.secondary,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => _StickerPackManagerSheet(
        catalog: catalog,
        preferences: _preferences,
        repository: _repository,
      ),
    );
    if (!mounted || saved == null) return;
    setState(() {
      _preferences = saved;
      if (_collection.startsWith('pack:') &&
          !_preferences.enabledPacks.contains(_collection.substring(5))) {
        _collection = 'recent';
      }
    });
  }

  Widget _collectionButton({
    required String keyName,
    required IconData icon,
    required String tooltip,
    StickerItem? preview,
  }) {
    final active = _collection == keyName;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: active ? Palette.accent.withOpacity(.16) : Palette.secondary,
          borderRadius: BorderRadius.circular(13),
          child: InkWell(
            borderRadius: BorderRadius.circular(13),
            onTap: () => _switchCollection(keyName),
            child: SizedBox(
              width: 43,
              height: 43,
              child: preview != null
                  ? Padding(
                      padding: const EdgeInsets.all(5),
                      child: StickerMediaPreview(
                        url: preview.url,
                        animated: preview.isAnimatedVideo,
                      ),
                    )
                  : Icon(icon, color: active ? Palette.accent : Palette.accentText, size: 20),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final catalog = _catalog;
    final items = _visibleItems();
    final favorites = _preferences.favorites.toSet();
    return Container(
      color: Palette.trinary,
      child: Column(
        children: [
          SizedBox(
            height: 56,
            child: Row(
              children: [
                Expanded(
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    children: [
                      _collectionButton(
                        keyName: 'recent',
                        icon: Icons.access_time_rounded,
                        tooltip: 'Recent',
                      ),
                      _collectionButton(
                        keyName: 'favorites',
                        icon: Icons.star_outline_rounded,
                        tooltip: 'Favorites',
                      ),
                      if (catalog != null)
                        for (final pack in catalog.installedPacks)
                          _collectionButton(
                            keyName: 'pack:${pack.slug}',
                            icon: Icons.sticky_note_2_outlined,
                            tooltip: pack.title,
                            preview: pack.previewSticker,
                          ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Manage Packs',
                  onPressed: _loading || _saving ? null : _openPackManager,
                  icon: const Icon(Icons.add_circle_outline_rounded),
                  color: Palette.accent,
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                : _error != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.cloud_off_outlined, color: Palette.accentText),
                            const SizedBox(height: 8),
                            const Text('Could not load sticker packs.'),
                            TextButton(onPressed: _load, child: const Text('Retry')),
                          ],
                        ),
                      )
                    : items.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _collection == 'favorites'
                                      ? Icons.star_border
                                      : Icons.sticky_note_2_outlined,
                                  size: 30,
                                  color: Palette.accentText.withOpacity(.75),
                                ),
                                const SizedBox(height: 7),
                                Text(
                                  _collection == 'favorites'
                                      ? 'No favorite stickers yet.'
                                      : _collection == 'recent'
                                          ? 'No recently used stickers.'
                                          : 'This pack has no sendable stickers.',
                                  style: TextStyle(
                                    color: Palette.accentText.withOpacity(.85),
                                    fontSize: 12,
                                  ),
                                ),
                                if (_collection == 'recent' && (catalog?.packs.isEmpty ?? true))
                                  TextButton(onPressed: _openPackManager, child: const Text('Manage Packs')),
                              ],
                            ),
                          )
                        : GridView.builder(
                            controller: _stickerGridController,
                            padding: const EdgeInsets.fromLTRB(8, 2, 8, 10),
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 4,
                              crossAxisSpacing: 7,
                              mainAxisSpacing: 5,
                            ),
                            itemCount: items.length,
                            itemBuilder: (context, index) {
                              final sticker = items[index];
                              final favorite = favorites.contains(sticker.name);
                              return Stack(
                                children: [
                                  Positioned.fill(
                                    child: Material(
                                      color: Colors.transparent,
                                      borderRadius: BorderRadius.circular(12),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(12),
                                        onTap: () => _send(sticker),
                                        onLongPress: () => StickerPackSheet.show(
                                          context: context,
                                          stickerName: sticker.name,
                                          onSendSticker: widget.onStickerSelected,
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.all(7),
                                          child: StickerMediaPreview(
                                            url: sticker.url,
                                            animated: sticker.isAnimatedVideo,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    top: 0,
                                    right: 0,
                                    child: SizedBox(
                                      width: 28,
                                      height: 28,
                                      child: IconButton(
                                        padding: EdgeInsets.zero,
                                        tooltip: favorite ? 'Remove from Favorites' : 'Add to Favorites',
                                        onPressed: _saving ? null : () => _toggleFavorite(sticker),
                                        icon: Icon(
                                          favorite ? Icons.star_rounded : Icons.star_border_rounded,
                                          size: 16,
                                          color: favorite ? Palette.accent : Palette.accentText.withOpacity(.75),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}

class _StickerPackManagerSheet extends StatefulWidget {
  const _StickerPackManagerSheet({
    required this.catalog,
    required this.preferences,
    required this.repository,
  });

  final StickerCatalog catalog;
  final StickerPreferences preferences;
  final StickerRepository repository;

  @override
  State<_StickerPackManagerSheet> createState() => _StickerPackManagerSheetState();
}

class _StickerPackManagerSheetState extends State<_StickerPackManagerSheet> {
  late StickerPreferences _preferences = widget.preferences;
  final Set<String> _savingSlugs = <String>{};

  Future<void> _toggle(StickerPack pack) async {
    if (_savingSlugs.contains(pack.slug)) return;
    setState(() => _savingSlugs.add(pack.slug));
    final enabled = _preferences.enabledPacks.contains(pack.slug);
    final nextPacks = List<String>.from(_preferences.enabledPacks);
    if (enabled) {
      nextPacks.remove(pack.slug);
    } else {
      nextPacks.add(pack.slug);
    }
    try {
      final saved = await widget.repository.savePreferences(
        _preferences.copyWith(enabledPacks: nextPacks),
      );
      if (mounted) setState(() => _preferences = saved);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update pack. Check your connection.')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingSlugs.remove(pack.slug));
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _preferences.enabledPacks.toSet();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * .72,
        child: Column(
          children: [
            const SizedBox(height: 11),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: Palette.accentText.withOpacity(.35),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 15, 18, 12),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Manage Sticker Packs',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(_preferences),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: widget.catalog.packs.length,
                separatorBuilder: (_, __) =>
                    Divider(color: Palette.accentText.withOpacity(.10), height: 1),
                itemBuilder: (context, index) {
                  final pack = widget.catalog.packs[index];
                  final isEnabled = enabled.contains(pack.slug);
                  final preview = pack.previewSticker;
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    leading: SizedBox(
                      width: 48,
                      height: 48,
                      child: preview == null
                          ? const Icon(Icons.sticky_note_2_outlined)
                          : StickerMediaPreview(
                              url: preview.url,
                              animated: preview.isAnimatedVideo,
                            ),
                    ),
                    title: Text(pack.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${pack.sendableStickers.length} stickers'),
                    trailing: _savingSlugs.contains(pack.slug)
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : IconButton(
                            tooltip: isEnabled ? 'Remove Pack' : 'Add Pack',
                            onPressed: () => _toggle(pack),
                            icon: Icon(
                              isEnabled ? Icons.remove_circle_outline : Icons.add_circle_outline,
                              color: isEnabled ? Palette.accentText : Palette.accent,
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
                  onPressed: () => Navigator.of(context).pop(_preferences),
                  child: const Text('Done'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GifPickerPanel extends StatefulWidget {
  const _GifPickerPanel({required this.onSelectedMedia});
  final void Function(String filePath, String type) onSelectedMedia;

  @override
  State<_GifPickerPanel> createState() => _GifPickerPanelState();
}

class _GifPickerPanelState extends State<_GifPickerPanel> {
  final ZenoraGifRepository _repository = ZenoraGifRepository();
  final TextEditingController _searchController = TextEditingController();
  List<ZenoraGif> _saved = const <ZenoraGif>[];
  List<Map<String, dynamic>> _results = const <Map<String, dynamic>>[];
  bool _loading = true;
  bool _searching = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSaved());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadSaved() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final gifs = await _repository.loadSaved();
      if (mounted) setState(() { _saved = gifs; _loading = false; });
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = error.toString(); });
    }
  }

  Future<void> _search() async {
    final query = _searchController.text.trim();
    if (_searching) return;
    setState(() { _searching = true; _error = null; });
    try {
      final payload = await _repository.search(query);
      final raw = payload['gifs'];
      if (mounted) setState(() {
        _results = raw is List
            ? raw.whereType<Map>().map((item) =>
                item.map((key, value) => MapEntry(key.toString(), value)))
                .toList(growable: false)
            : const <Map<String, dynamic>>[];
        _searching = false;
      });
    } catch (error) {
      if (mounted) setState(() { _searching = false; _error = error.toString(); });
    }
  }

  Future<void> _importAndSend(Map<String, dynamic> result) async {
    final id = (result['id'] ?? '').toString();
    if (id.isEmpty) return;
    try {
      final imported = await _repository.importTenor(id);
      final uploadId = int.tryParse((imported['upload_id'] ?? '').toString()) ?? 0;
      if (uploadId <= 0) throw StateError('GIF import returned no upload ID');
      await _repository.save(uploadId);
      await _loadSaved();
      if (mounted) widget.onSelectedMedia(uploadId.toString(), 'GIF_SAVED');
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not import GIF. Try again.')),
      );
    }
  }

  Future<void> _remove(ZenoraGif gif) async {
    try {
      await _repository.remove(gif.uploadId);
      if (mounted) setState(() => _saved =
        _saved.where((item) => item.uploadId != gif.uploadId).toList(growable: false));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not remove saved GIF.')),
      );
    }
  }

  Widget _gifTile({
    required Widget child,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
  }) {
    return Material(
      color: Palette.secondary,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: AspectRatio(aspectRatio: 1, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final showingSearch = _searchController.text.trim().isNotEmpty;
    final visible = showingSearch ? _results : const <Map<String, dynamic>>[];
    return Container(
      color: Palette.trinary,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _search(),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Search GIFs',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: IconButton(
                      tooltip: 'Search',
                      onPressed: _searching ? null : _search,
                      icon: const Icon(Icons.arrow_forward_rounded),
                    ),
                    isDense: true,
                    filled: true,
                    fillColor: Palette.secondary,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Refresh saved GIFs',
                onPressed: _loading ? null : _loadSaved,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ]),
          ),
          Expanded(
            child: _loading
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : _error != null && _saved.isEmpty && visible.isEmpty
                ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.cloud_off_outlined, color: Palette.accentText),
                    const SizedBox(height: 8),
                    const Text('Could not load GIFs'),
                    TextButton(onPressed: _loadSaved, child: const Text('Retry')),
                  ]))
                : showingSearch
                  ? _searching
                    ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                    : visible.isEmpty
                      ? const Center(child: Text('No GIFs found'))
                      : GridView.builder(
                          padding: const EdgeInsets.all(8),
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 3, crossAxisSpacing: 7, mainAxisSpacing: 7),
                          itemCount: visible.length,
                          itemBuilder: (context, index) {
                            final item = visible[index];
                            final url = (item['preview_url'] ?? item['gif_url'] ?? '').toString();
                            return _gifTile(
                              onTap: () => _importAndSend(item),
                              child: Image.network(url, fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined)),
                            );
                          },
                        )
                  : _saved.isEmpty
                    ? const Center(child: Text('No saved GIFs yet. Search and add one.'))
                    : GridView.builder(
                        padding: const EdgeInsets.all(8),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3, crossAxisSpacing: 7, mainAxisSpacing: 7),
                        itemCount: _saved.length,
                        itemBuilder: (context, index) {
                          final gif = _saved[index];
                          return _gifTile(
                            onTap: () => widget.onSelectedMedia(gif.uploadId.toString(), 'GIF_SAVED'),
                            onLongPress: () => _remove(gif),
                            child: Stack(fit: StackFit.expand, children: [
                              StickerMediaPreview(url: gif.url, animated: gif.isVideo, fit: BoxFit.cover),
                              Positioned(
                                right: 4, top: 4,
                                child: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(.48),
                                    shape: BoxShape.circle),
                                  child: const Icon(Icons.more_horiz, size: 15, color: Colors.white),
                                ),
                              ),
                            ]),
                          );
                        },
                      ),
          ),
          if (!_loading && !showingSearch && _saved.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text('Tap to send · Long press to remove',
                style: TextStyle(fontSize: 10, color: Palette.accentText.withOpacity(.7))),
            ),
        ],
      ),
    );
  }
}
