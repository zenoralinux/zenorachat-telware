import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/models/sticker_models.dart';
import 'package:telware_cross_platform/features/chat/models/gif_models.dart';
import 'package:telware_cross_platform/features/chat/repository/sticker_repository.dart';
import 'package:telware_cross_platform/features/chat/repository/gif_repository.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_media_preview.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_pack_sheet.dart';
import 'package:telware_cross_platform/features/chat/view/widget/gif_media_preview.dart';

class EmojiPickerWidget extends StatelessWidget {
  EmojiPickerWidget({
    super.key,
    required this.textEditingController,
    required this.emojiShowing,
    required this.onSelectedMedia,
    required this.onStickerSelected,
    required this.onGifSelected,
    this.onEmojiSelected,
    this.onBackspacePressed,
  });

  final TextEditingController textEditingController;
  final bool emojiShowing;
  final void Function(Category? category, Emoji? emoji)? onEmojiSelected;
  final void Function(String filePath, String type) onSelectedMedia;
  final Future<bool> Function(String stickerName) onStickerSelected;
  final Future<bool> Function(int uploadId) onGifSelected;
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
                    _GifPickerPanel(onGifSelected: onGifSelected),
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
  final ScrollController _contentScrollController = ScrollController();
  final ScrollController _selectorScrollController = ScrollController();
  final Map<String, GlobalKey> _sectionKeys = <String, GlobalKey>{};
  final GlobalKey _viewportKey = GlobalKey();
  StickerCatalog? _catalog;
  StickerPreferences _preferences = const StickerPreferences();
  String _collection = 'recent';
  List<String> _sectionOrder = <String>[];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  GlobalKey _keyFor(String sectionId) =>
      _sectionKeys.putIfAbsent(sectionId, () => GlobalKey());

  @override
  void initState() {
    super.initState();
    _contentScrollController.addListener(_syncActiveCollection);
    unawaited(_load());
  }

  @override
  void dispose() {
    _contentScrollController.removeListener(_syncActiveCollection);
    _contentScrollController.dispose();
    _selectorScrollController.dispose();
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
        _refreshSectionOrder();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncActiveCollection());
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
    if (catalog == null) return const <StickerItem>[];
    final byName = <String, StickerItem>{
      for (final item in catalog.stickers) item.name: item,
    };
    return tokens
        .map((token) => byName[token])
        .whereType<StickerItem>()
        .where((item) => item.isSendable)
        .toList(growable: false);
  }

  List<_StickerSection> _sections() {
    final catalog = _catalog;
    if (catalog == null) return const <_StickerSection>[];
    final items = <_StickerSection>[
      _StickerSection(
        keyName: 'recent',
        title: 'Recent',
        stickers: _itemsForTokens(_preferences.recent),
        icon: Icons.access_time_rounded,
      ),
      _StickerSection(
        keyName: 'favorites',
        title: 'Favorites',
        stickers: _itemsForTokens(_preferences.favorites),
        icon: Icons.star_outline_rounded,
      ),
    ];
    for (final pack in catalog.installedPacks) {
      items.add(_StickerSection(
        keyName: 'pack:' + pack.slug,
        title: pack.title,
        stickers: pack.sendableStickers,
        icon: Icons.sticky_note_2_outlined,
        preview: pack.previewSticker,
      ));
    }
    return items;
  }

  void _refreshSectionOrder() {
    _sectionOrder = _sections().map((section) => section.keyName).toList();
    for (final sectionId in _sectionOrder) {
      _keyFor(sectionId);
    }
    if (!_sectionOrder.contains(_collection)) {
      _collection = _sectionOrder.isEmpty ? 'recent' : _sectionOrder.first;
    }
  }

  void _syncActiveCollection() {
    if (!mounted || !_contentScrollController.hasClients) return;
    final viewport = _viewportKey.currentContext?.findRenderObject();
    if (viewport is! RenderBox || !viewport.hasSize) return;
    final activationY = viewport.localToGlobal(Offset.zero).dy + 18;
    String? visibleSection;
    var nearestTop = double.negativeInfinity;
    for (final sectionId in _sectionOrder) {
      final renderObject = _sectionKeys[sectionId]?.currentContext?.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.hasSize) continue;
      final top = renderObject.localToGlobal(Offset.zero).dy;
      if (top <= activationY && top > nearestTop) {
        nearestTop = top;
        visibleSection = sectionId;
      }
    }
    visibleSection ??= _sectionOrder.isEmpty ? 'recent' : _sectionOrder.first;
    if (visibleSection != _collection) {
      setState(() => _collection = visibleSection!);
      _ensureSelectorVisible(visibleSection);
    }
  }

  void _ensureSelectorVisible(String sectionId) {
    final index = _sectionOrder.indexOf(sectionId);
    if (index < 0 || !_selectorScrollController.hasClients) return;
    final target = (index * 51.0).clamp(
      0.0,
      _selectorScrollController.position.maxScrollExtent,
    ).toDouble();
    _selectorScrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _jumpToSection(String sectionId) async {
    final targetContext = _sectionKeys[sectionId]?.currentContext;
    setState(() => _collection = sectionId);
    if (targetContext != null) {
      await Scrollable.ensureVisible(
        targetContext,
        alignment: 0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeInOutCubic,
      );
    } else {
      // Lazy slivers outside the viewport do not have a BuildContext yet.
      // Estimate the pack offset from the same four-column layout, scroll
      // close to it, then use ensureVisible for the exact final position.
      final targetIndex = _sectionOrder.indexOf(sectionId);
      final viewportObject = _viewportKey.currentContext?.findRenderObject();
      final viewportWidth = viewportObject is RenderBox
          ? viewportObject.size.width
          : MediaQuery.of(context).size.width;
      final tileWidth = ((viewportWidth - 37.0) / 4).clamp(1.0, viewportWidth).toDouble();
      var estimatedOffset = 0.0;
      final sections = _sections();
      for (var index = 0; index < targetIndex && index < sections.length; index++) {
        final rows = (sections[index].stickers.length + 3) ~/ 4;
        estimatedOffset += 33.0 + (rows * (tileWidth + 5.0)) + 12.0;
      }
      if (_contentScrollController.hasClients) {
        final maxScroll = _contentScrollController.position.maxScrollExtent;
        await _contentScrollController.animateTo(
          estimatedOffset.clamp(0.0, maxScroll).toDouble(),
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeInOutCubic,
        );
        await WidgetsBinding.instance.endOfFrame;
        final resolvedContext = _sectionKeys[sectionId]?.currentContext;
        if (resolvedContext != null && mounted) {
          await Scrollable.ensureVisible(
            resolvedContext,
            alignment: 0,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
          );
        }
      }
    }
    _ensureSelectorVisible(sectionId);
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
      if (mounted) {
        setState(() {
          _preferences = saved;
          _refreshSectionOrder();
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update favorites. Please try again.')),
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
      _refreshSectionOrder();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncActiveCollection());
  }

  Widget _selectorButton(_StickerSection section) {
    final active = _collection == section.keyName;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Tooltip(
        message: section.title,
        child: Material(
          color: active ? Palette.accent.withOpacity(.16) : Palette.secondary,
          borderRadius: BorderRadius.circular(13),
          child: InkWell(
            borderRadius: BorderRadius.circular(13),
            onTap: () => _jumpToSection(section.keyName),
            child: SizedBox(
              width: 43,
              height: 43,
              child: section.preview != null
                  ? Padding(
                      padding: const EdgeInsets.all(5),
                      child: StickerMediaPreview(
                        url: section.preview!.url,
                        animated: section.preview!.isAnimatedVideo,
                      ),
                    )
                  : Icon(
                      section.icon,
                      color: active ? Palette.accent : Palette.accentText,
                      size: 20,
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _stickerGrid(_StickerSection section) {
    final favorites = _preferences.favorites.toSet();
    if (section.stickers.isEmpty) {
      final label = section.keyName == 'recent'
          ? 'No recently used stickers.'
          : section.keyName == 'favorites'
              ? 'No favorite stickers yet.'
              : 'No sendable stickers in this pack.';
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 18),
          child: Text(
            label,
            style: TextStyle(
              color: Palette.accentText.withOpacity(.75),
              fontSize: 12,
            ),
          ),
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 12),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          crossAxisSpacing: 7,
          mainAxisSpacing: 5,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final sticker = section.stickers[index];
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
                        color: favorite
                            ? Palette.accent
                            : Palette.accentText.withOpacity(.75),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
          childCount: section.stickers.length,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sections = _sections();
    if (_sectionOrder.length != sections.length ||
        !_sectionOrder.every((key) => sections.any((section) => section.keyName == key))) {
      _refreshSectionOrder();
    }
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
                    controller: _selectorScrollController,
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    children: [
                      for (final section in sections)
                        _selectorButton(section),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Manage Sticker Packs',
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
                    : CustomScrollView(
                        key: _viewportKey,
                        controller: _contentScrollController,
                        slivers: <Widget>[
                          for (final section in sections) ...<Widget>[
                            SliverToBoxAdapter(
                              child: Padding(
                                key: _keyFor(section.keyName),
                                padding: const EdgeInsets.fromLTRB(14, 8, 14, 5),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        section.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      section.stickers.length.toString(),
                                      style: TextStyle(
                                        color: Palette.accentText.withOpacity(.72),
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            _stickerGrid(section),
                          ],
                        ],
                      ),
          ),
        ],
      ),
    );
  }
}

class _StickerSection {
  final String keyName;
  final String title;
  final List<StickerItem> stickers;
  final IconData icon;
  final StickerItem? preview;

  const _StickerSection({
    required this.keyName,
    required this.title,
    required this.stickers,
    required this.icon,
    this.preview,
  });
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
          const SnackBar(content: Text('Could not update the pack. Check your connection.')),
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
  const _GifPickerPanel({required this.onGifSelected});

  final Future<bool> Function(int uploadId) onGifSelected;

  @override
  State<_GifPickerPanel> createState() => _GifPickerPanelState();
}

class _GifPickerPanelState extends State<_GifPickerPanel> {
  final GifRepository _repository = GifRepository();
  final ScrollController _gridScrollController = ScrollController();
  final Set<String> _busyItems = <String>{};

  List<GifItem> _saved = <GifItem>[];
  List<GifItem> _recent = <GifItem>[];
  bool _loading = true;
  bool _refreshing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSaved());
  }

  @override
  void dispose() {
    _gridScrollController.dispose();
    super.dispose();
  }

  String _busyKey(GifItem gif) => gif.uploadId > 0
      ? 'upload-' + gif.uploadId.toString()
      : 'tenor-' + gif.tenorId;

  Future<File> _recentCacheFile() async {
    final directory = await getApplicationDocumentsDirectory();
    return File(directory.path + '/zenora-gif-recent.json');
  }

  Future<List<GifItem>> _readRecentCache() async {
    try {
      final file = await _recentCacheFile();
      if (!await file.exists()) return <GifItem>[];
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return <GifItem>[];
      final seen = <int>{};
      return decoded
          .whereType<Map>()
          .map((item) => GifItem.fromSavedMap(
                item.map((key, value) => MapEntry(key.toString(), value)),
              ))
          .where((item) => item.uploadId > 0 && seen.add(item.uploadId))
          .take(20)
          .toList(growable: false);
    } catch (error) {
      debugPrint('Recent GIF cache read failed: ' + error.toString());
      return <GifItem>[];
    }
  }

  Future<void> _persistRecentCache() async {
    try {
      final file = await _recentCacheFile();
      final payload = _recent.map((gif) => <String, dynamic>{
        'upload_id': gif.uploadId,
        'url': gif.url,
        'thumbnail_url': gif.previewUrl,
        'download_url': gif.downloadUrl,
        'stored_name': gif.storedName,
        'name': gif.name,
        'mime': gif.mime,
        'width': gif.width,
        'height': gif.height,
        'size_bytes': gif.sizeBytes,
        'duration': gif.duration,
      }).toList(growable: false);
      await file.writeAsString(jsonEncode(payload), flush: true);
    } catch (error) {
      debugPrint('Recent GIF cache write failed: ' + error.toString());
    }
  }

  Future<void> _loadSaved() async {
    if (!mounted) return;
    setState(() {
      _loading = _saved.isEmpty && _recent.isEmpty;
      _refreshing = _saved.isNotEmpty || _recent.isNotEmpty;
      _error = null;
    });
    try {
      final cachedRecent = await _readRecentCache();
      final items = await _repository.loadSavedGifs();
      final savedById = <int, GifItem>{
        for (final item in items) item.uploadId: item,
      };
      final recent = <GifItem>[];
      for (final cached in cachedRecent) {
        final current = savedById[cached.uploadId];
        if (current == null) continue;
        recent.add(current.copyWith(
          previewUrl: cached.previewUrl.isNotEmpty
              ? cached.previewUrl
              : current.previewUrl,
          width: cached.width > 0 ? cached.width : current.width,
          height: cached.height > 0 ? cached.height : current.height,
          sizeBytes: cached.sizeBytes > 0 ? cached.sizeBytes : current.sizeBytes,
          duration: cached.duration > 0 ? cached.duration : current.duration,
        ));
      }
      if (!mounted) return;
      setState(() {
        _saved = items;
        _recent = recent;
        _loading = false;
        _refreshing = false;
      });
      unawaited(_persistRecentCache());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
        _refreshing = false;
      });
      debugPrint('Saved GIF library load failed: ' + error.toString());
    }
  }

  Future<void> _sendGif(GifItem gif) async {
    final key = _busyKey(gif);
    if (!_busyItems.add(key)) return;
    if (mounted) setState(() {});
    try {
      final imported =
          gif.uploadId > 0 ? gif : await _repository.importGif(gif.tenorId);
      if (imported.uploadId <= 0) {
        throw const FormatException('GIF import did not return an upload ID');
      }
      _recent.removeWhere((item) => item.uploadId == imported.uploadId);
      _recent.insert(0, imported);
      if (_recent.length > 20) _recent.removeRange(20, _recent.length);
      unawaited(_persistRecentCache());

      final sent = await widget.onGifSelected(imported.uploadId);
      if (!mounted) return;
      if (!sent) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not send this GIF. Please try again.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not load this GIF. Please try again.')),
        );
      }
      debugPrint('GIF import/send failed: ' + error.toString());
    } finally {
      _busyItems.remove(key);
      if (mounted) setState(() {});
    }
  }

  Future<void> _removeSaved(GifItem gif) async {
    final key = _busyKey(gif);
    if (!_busyItems.add(key)) return;
    setState(() {});
    try {
      await _repository.removeSavedGif(gif.uploadId);
      if (!mounted) return;
      setState(() {
        _saved.removeWhere((item) => item.uploadId == gif.uploadId);
        _recent.removeWhere((item) => item.uploadId == gif.uploadId);
      });
      unawaited(_persistRecentCache());
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not remove this GIF. Please try again.')),
        );
      }
      debugPrint('Saved GIF removal failed: ' + error.toString());
    } finally {
      _busyItems.remove(key);
      if (mounted) setState(() {});
    }
  }

  Future<void> _showSavedGifActions(GifItem gif) async {
    HapticFeedback.selectionClick();
    final remove = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Palette.trinary,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListTile(
          leading: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
          title: const Text('Remove from saved GIFs'),
          onTap: () => Navigator.of(sheetContext).pop(true),
        ),
      ),
    );
    if (remove == true && mounted) await _removeSaved(gif);
  }

  Widget _emptyState({
    required IconData icon,
    required String title,
    String? description,
    VoidCallback? onRetry,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 38, color: Palette.accentText.withOpacity(.72)),
            const SizedBox(height: 12),
            Text(title, textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w600)),
            if (description != null) ...[
              const SizedBox(height: 6),
              Text(description, textAlign: TextAlign.center,
                  style: TextStyle(color: Palette.accentText.withOpacity(.72), fontSize: 12)),
            ],
            if (onRetry != null) ...[
              const SizedBox(height: 10),
              TextButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ],
        ),
      ),
    );
  }

  double _aspectRatio(GifItem gif) {
    if (gif.width <= 0 || gif.height <= 0) return 1.18;
    final ratio = gif.width / gif.height;
    return ratio.isFinite && ratio > 0 ? ratio : 1.18;
  }

  Widget _gifTile(
    GifItem gif, {
    required bool isSaved,
    required double width,
  }) {
    final key = _busyKey(gif);
    final busy = _busyItems.contains(key);
    final ratio = _aspectRatio(gif);
    final height = width / ratio;
    final preview = gif.previewUrl.isNotEmpty ? gif.previewUrl : gif.url;
    final isOriginal = preview == gif.url;
    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: Material(
          color: Palette.secondary,
          child: InkWell(
            onTap: busy ? null : () => _sendGif(gif),
            onLongPress: isSaved ? () => _showSavedGifActions(gif) : null,
            child: Stack(
              fit: StackFit.expand,
              children: [
                GifMediaPreview(
                  url: preview,
                  mime: isOriginal ? gif.mime : 'image/gif',
                  fileName: isOriginal ? gif.name : '',
                  downloadUrl: isOriginal ? gif.downloadUrl : null,
                  previewUrl: isOriginal ? null : preview,
                  uploadId: gif.uploadId,
                  fit: BoxFit.contain,
                ),
                if (busy)
                  ColoredBox(
                    color: Colors.black.withOpacity(.34),
                    child: const Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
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

  Widget _buildGridSection(
    List<GifItem> items, {
    required bool isSaved,
  }) {
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (context, rowIndex) {
          final start = rowIndex * 3;
          final rowItems = items.skip(start).take(3).toList(growable: false);
          return LayoutBuilder(
            builder: (context, constraints) {
              const horizontalPadding = 8.0;
              const spacing = 7.0;
              final tileWidth =
                  (constraints.maxWidth - (horizontalPadding * 2) - (spacing * 2)) / 3;
              final rowHeight = rowItems
                  .map((gif) => tileWidth / _aspectRatio(gif))
                  .fold<double>(0, (current, value) => value > current ? value : current);
              return Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: SizedBox(
                  height: rowHeight,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var index = 0; index < rowItems.length; index++) ...[
                        if (index > 0) const SizedBox(width: spacing),
                        _gifTile(
                          rowItems[index],
                          isSaved: isSaved,
                          width: tileWidth,
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          );
        },
        childCount: (items.length / 3).ceil(),
      ),
    );
  }

  Widget _buildSections(
    List<GifItem> recentItems,
    List<GifItem> savedItems,
  ) {
    return RefreshIndicator(
      onRefresh: _loadSaved,
      child: CustomScrollView(
        controller: _gridScrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (recentItems.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                child: Text(
                  'Recent',
                  style: TextStyle(
                    color: Palette.accentText,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            _buildGridSection(recentItems, isSaved: true),
          ],
          if (savedItems.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(12, recentItems.isEmpty ? 12 : 5, 12, 8),
                child: Text(
                  'Saved GIFs',
                  style: TextStyle(
                    color: Palette.accentText,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            _buildGridSection(savedItems, isSaved: true),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final recentIds = _recent.map((item) => item.uploadId).toSet();
    final recentItems = _recent;
    final savedItems = _saved
        .where((item) => !recentIds.contains(item.uploadId))
        .toList(growable: false);
    final hasItems = recentItems.isNotEmpty || savedItems.isNotEmpty;

    Widget content;
    if (_loading && !hasItems) {
      content = const Center(child: CircularProgressIndicator(strokeWidth: 2));
    } else if (_error != null && !hasItems) {
      content = _emptyState(
        icon: Icons.cloud_off_outlined,
        title: 'Could not load GIFs.',
        description: 'Check your connection and try again.',
        onRetry: _loadSaved,
      );
    } else if (!hasItems) {
      content = _emptyState(
        icon: Icons.gif_box_outlined,
        title: 'No saved GIFs yet.',
        description: 'Save a GIF from a chat message to see it here.',
      );
    } else {
      content = _buildSections(recentItems, savedItems);
    }

    return Container(
      color: Palette.trinary,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 5),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'GIFs',
                    style: TextStyle(
                      color: Palette.accentText,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (_refreshing)
                  const Padding(
                    padding: EdgeInsets.all(10),
                    child: SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(strokeWidth: 1.8),
                    ),
                  )
                else
                  IconButton(
                    tooltip: 'Refresh GIFs',
                    visualDensity: VisualDensity.compact,
                    onPressed: _loading ? null : _loadSaved,
                    icon: const Icon(Icons.refresh_rounded, size: 20),
                    color: Palette.accentText,
                  ),
              ],
            ),
          ),
          Expanded(child: content),
        ],
      ),
    );
  }
}
  final GifRepository _repository = GifRepository();
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _gridScrollController = ScrollController();
  final Set<String> _busyItems = <String>{};

  List<GifItem> _saved = <GifItem>[];
  List<GifItem> _recent = <GifItem>[];
  List<GifItem> _searchResults = <GifItem>[];
  bool _loading = true;
  bool _refreshing = false;
  bool _searchLoading = false;
  bool _searchMoreLoading = false;
  String _query = '';
  String _nextCursor = '';
  String? _error;
  String? _searchError;
  Timer? _searchDebounce;
  int _searchGeneration = 0;

  @override
  void initState() {
    super.initState();
    _gridScrollController.addListener(_onGridScroll);
    unawaited(_loadSaved());
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _gridScrollController.removeListener(_onGridScroll);
    _gridScrollController.dispose();
    super.dispose();
  }

  String _busyKey(GifItem gif) => gif.uploadId > 0
      ? 'upload-' + gif.uploadId.toString()
      : 'tenor-' + gif.tenorId;

  void _onGridScroll() {
    if (_query.isEmpty ||
        _searchLoading ||
        _searchMoreLoading ||
        _nextCursor.isEmpty ||
        !_gridScrollController.hasClients) {
      return;
    }
    final position = _gridScrollController.position;
    if (position.maxScrollExtent - position.pixels < 220) {
      unawaited(_loadMoreSearch());
    }
  }

  Future<void> _loadSaved() async {
    if (!mounted) return;
    setState(() {
      _loading = _saved.isEmpty;
      _refreshing = _saved.isNotEmpty;
      _error = null;
    });
    try {
      final items = await _repository.loadSavedGifs();
      if (!mounted) return;
      setState(() {
        _saved = items;
        _loading = false;
        _refreshing = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
        _refreshing = false;
      });
      debugPrint('Saved GIF library load failed: ' + error.toString());
    }
  }

  void _onSearchChanged(String value) {
    final query = value.trim();
    if (query == _query) return;
    _searchDebounce?.cancel();
    _query = query;
    final generation = ++_searchGeneration;

    if (query.isEmpty) {
      setState(() {
        _searchResults = <GifItem>[];
        _nextCursor = '';
        _searchLoading = false;
        _searchMoreLoading = false;
        _searchError = null;
      });
      return;
    }

    setState(() {
      _searchResults = <GifItem>[];
      _nextCursor = '';
      _searchLoading = true;
      _searchMoreLoading = false;
      _searchError = null;
    });
    _searchDebounce = Timer(
      const Duration(milliseconds: 350),
      () => _fetchSearchPage(query, generation),
    );
  }

  Future<void> _fetchSearchPage(String query, int generation) async {
    try {
      final page = await _repository.searchGifs(query: query, limit: 24);
      if (!mounted || generation != _searchGeneration || query != _query) return;
      setState(() {
        _searchResults = page.gifs;
        _nextCursor = page.next;
        _searchLoading = false;
        _searchError = null;
      });
    } catch (error) {
      if (!mounted || generation != _searchGeneration || query != _query) return;
      setState(() {
        _searchLoading = false;
        _searchError = error.toString();
      });
      debugPrint('GIF search failed: ' + error.toString());
    }
  }

  Future<void> _refreshSearch() async {
    if (_query.isEmpty) {
      await _loadSaved();
      return;
    }
    _searchDebounce?.cancel();
    final generation = ++_searchGeneration;
    setState(() {
      _searchLoading = true;
      _searchError = null;
      _nextCursor = '';
      _searchResults = <GifItem>[];
    });
    await _fetchSearchPage(_query, generation);
  }

  Future<void> _loadMoreSearch() async {
    if (_query.isEmpty ||
        _nextCursor.isEmpty ||
        _searchLoading ||
        _searchMoreLoading) {
      return;
    }
    final query = _query;
    final generation = _searchGeneration;
    final cursor = _nextCursor;
    setState(() => _searchMoreLoading = true);
    try {
      final page = await _repository.searchGifs(
        query: query,
        cursor: cursor,
        limit: 24,
      );
      if (!mounted || generation != _searchGeneration || query != _query) return;
      final seen = _searchResults.map((item) => item.tenorId).toSet();
      final additions = page.gifs.where((item) => seen.add(item.tenorId)).toList();
      setState(() {
        _searchResults = <GifItem>[..._searchResults, ...additions];
        _nextCursor = page.next;
        _searchMoreLoading = false;
      });
    } catch (error) {
      if (!mounted || generation != _searchGeneration || query != _query) return;
      setState(() {
        _searchMoreLoading = false;
        _searchError = error.toString();
      });
    }
  }

  Future<void> _sendGif(GifItem gif) async {
    final key = _busyKey(gif);
    if (!_busyItems.add(key)) return;
    if (mounted) setState(() {});
    try {
      final imported =
          gif.uploadId > 0 ? gif : await _repository.importGif(gif.tenorId);
      if (imported.uploadId <= 0) {
        throw const FormatException('GIF import did not return an upload ID');
      }
      _recent.removeWhere((item) => item.uploadId == imported.uploadId);
      _recent.insert(0, imported);
      if (_recent.length > 20) _recent.removeRange(20, _recent.length);

      final sent = await widget.onGifSelected(imported.uploadId);
      if (!mounted) return;
      if (!sent) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not send this GIF. Please try again.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not load this GIF. Please try again.')),
        );
      }
      debugPrint('GIF import/send failed: ' + error.toString());
    } finally {
      _busyItems.remove(key);
      if (mounted) setState(() {});
    }
  }

  Future<void> _removeSaved(GifItem gif) async {
    final key = _busyKey(gif);
    if (!_busyItems.add(key)) return;
    setState(() {});
    try {
      await _repository.removeSavedGif(gif.uploadId);
      if (!mounted) return;
      setState(() {
        _saved.removeWhere((item) => item.uploadId == gif.uploadId);
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not remove this GIF. Please try again.')),
        );
      }
      debugPrint('Saved GIF removal failed: ' + error.toString());
    } finally {
      _busyItems.remove(key);
      if (mounted) setState(() {});
    }
  }

  Future<void> _showSavedGifActions(GifItem gif) async {
    HapticFeedback.selectionClick();
    final remove = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Palette.trinary,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListTile(
          leading: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
          title: const Text('Remove from saved GIFs'),
          onTap: () => Navigator.of(sheetContext).pop(true),
        ),
      ),
    );
    if (remove == true && mounted) await _removeSaved(gif);
  }

  Widget _emptyState({
    required IconData icon,
    required String title,
    String? description,
    VoidCallback? onRetry,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 38, color: Palette.accentText.withOpacity(.72)),
            const SizedBox(height: 12),
            Text(title, textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w600)),
            if (description != null) ...[
              const SizedBox(height: 6),
              Text(description, textAlign: TextAlign.center,
                  style: TextStyle(color: Palette.accentText.withOpacity(.72), fontSize: 12)),
            ],
            if (onRetry != null) ...[
              const SizedBox(height: 10),
              TextButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ],
        ),
      ),
    );
  }

  double _aspectRatio(GifItem gif) {
    if (gif.width <= 0 || gif.height <= 0) return 1.18;
    return (gif.width / gif.height).clamp(.62, 1.95).toDouble();
  }

  Widget _gifTile(GifItem gif, {required bool searchResult}) {
    final key = _busyKey(gif);
    final busy = _busyItems.contains(key);
    final preview = gif.previewUrl.isNotEmpty ? gif.previewUrl : gif.url;
    final isOriginal = preview == gif.url;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: Material(
          color: Palette.secondary,
          child: InkWell(
            onTap: busy ? null : () => _sendGif(gif),
            onLongPress: !searchResult &&
                    _saved.any((item) => item.uploadId == gif.uploadId)
                ? () => _showSavedGifActions(gif)
                : null,
            child: Stack(
              children: [
                AspectRatio(
                  aspectRatio: _aspectRatio(gif),
                  child: GifMediaPreview(
                    url: preview,
                    mime: isOriginal ? gif.mime : 'image/gif',
                    fileName: isOriginal ? gif.name : '',
                    downloadUrl: isOriginal ? gif.downloadUrl : null,
                    previewUrl: isOriginal ? null : preview,
                    uploadId: gif.uploadId,
                    fit: BoxFit.contain,
                  ),
                ),
                if (busy)
                  Positioned.fill(
                    child: ColoredBox(
                      color: Colors.black.withOpacity(.34),
                      child: const Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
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

  Widget _buildMasonry(List<GifItem> items, {required bool searchResult}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = <List<GifItem>>[<GifItem>[], <GifItem>[]];
        final heights = <double>[0, 0];
        final width = ((constraints.maxWidth - 8) / 2).clamp(1.0, 500.0).toDouble();
        for (final gif in items) {
          final column = heights[0] <= heights[1] ? 0 : 1;
          columns[column].add(gif);
          heights[column] += width / _aspectRatio(gif) + 8;
        }
        return RefreshIndicator(
          onRefresh: searchResult ? _refreshSearch : _loadSaved,
          child: SingleChildScrollView(
            controller: _gridScrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    children: columns[0]
                        .map((gif) => _gifTile(gif, searchResult: searchResult))
                        .toList(),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    children: columns[1]
                        .map((gif) => _gifTile(gif, searchResult: searchResult))
                        .toList(),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  List<GifItem> _defaultItems() {
    final recentIds = _recent.map((item) => item.uploadId).toSet();
    return <GifItem>[
      ..._recent,
      ..._saved.where((item) => !recentIds.contains(item.uploadId)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final searching = _query.isNotEmpty;
    final items = searching ? _searchResults : _defaultItems();
    Widget content;

    if (!searching && _loading) {
      content = const Center(child: CircularProgressIndicator(strokeWidth: 2));
    } else if (!searching && _error != null && _saved.isEmpty) {
      content = _emptyState(
        icon: Icons.cloud_off_outlined,
        title: 'Could not load GIFs.',
        description: 'Check your connection and try again.',
        onRetry: _loadSaved,
      );
    } else if (searching && _searchLoading && _searchResults.isEmpty) {
      content = const Center(child: CircularProgressIndicator(strokeWidth: 2));
    } else if (searching && _searchError != null && _searchResults.isEmpty) {
      content = _emptyState(
        icon: Icons.cloud_off_outlined,
        title: 'GIF search failed.',
        description: 'Check your connection and try again.',
        onRetry: _refreshSearch,
      );
    } else if (items.isEmpty) {
      content = _emptyState(
        icon: searching ? Icons.search_off_rounded : Icons.gif_box_outlined,
        title: searching ? 'No GIFs found.' : 'No saved GIFs yet.',
        description: searching
            ? 'Try another search phrase.'
            : 'Search above or save a GIF from a chat message.',
      );
    } else {
      content = _buildMasonry(items, searchResult: searching);
    }

    return Container(
      color: Palette.trinary,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 7, 8, 5),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    onChanged: _onSearchChanged,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Search GIFs',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                _onSearchChanged('');
                              },
                            ),
                      isDense: true,
                      filled: true,
                      fillColor: Palette.secondary.withOpacity(.45),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(22),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                if (_refreshing || _searchMoreLoading)
                  const Padding(
                    padding: EdgeInsets.all(10),
                    child: SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(strokeWidth: 1.8),
                    ),
                  )
                else if (_query.isEmpty)
                  IconButton(
                    tooltip: 'Refresh GIFs',
                    visualDensity: VisualDensity.compact,
                    onPressed: _loading ? null : _loadSaved,
                    icon: const Icon(Icons.refresh_rounded, size: 20),
                    color: Palette.accentText,
                  ),
              ],
            ),
          ),
          Expanded(child: content),
        ],
      ),
    );
  }
}
