import 'dart:async';

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  final Set<int> _busyItems = <int>{};
  List<GifItem> _saved = <GifItem>[];
  bool _loading = true;
  bool _refreshing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSaved());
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
      debugPrint('Saved GIF library load failed: $error');
    }
  }

  Future<void> _sendSaved(GifItem gif) async {
    if (gif.uploadId <= 0 || !_busyItems.add(gif.uploadId)) return;
    setState(() {});
    try {
      final sent = await widget.onGifSelected(gif.uploadId);
      if (!mounted) return;
      if (!sent) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not send this GIF. Please try again.')),
        );
      }
    } finally {
      _busyItems.remove(gif.uploadId);
      if (mounted) setState(() {});
    }
  }

  Future<void> _removeSaved(GifItem gif) async {
    if (gif.uploadId <= 0 || !_busyItems.add(gif.uploadId)) return;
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
      debugPrint('Saved GIF removal failed: $error');
    } finally {
      _busyItems.remove(gif.uploadId);
      if (mounted) setState(() {});
    }
  }

  Future<void> _showGifActions(GifItem gif) async {
    HapticFeedback.selectionClick();
    final remove = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Palette.secondary,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetContext) => SafeArea(
        child: ListTile(
          leading: const Icon(Icons.bookmark_remove_outlined, color: Palette.accentText),
          title: const Text('Remove from GIFs'),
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
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (description != null) ...[
              const SizedBox(height: 6),
              Text(
                description,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Palette.accentText.withOpacity(.72),
                  fontSize: 12,
                ),
              ),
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

  Widget _buildGrid() {
    return RefreshIndicator(
      onRefresh: _loadSaved,
      child: GridView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 14),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: 7,
          mainAxisSpacing: 7,
          childAspectRatio: 1,
        ),
        itemCount: _saved.length,
        itemBuilder: (context, index) {
          final gif = _saved[index];
          final busy = _busyItems.contains(gif.uploadId);
          final preview = gif.previewUrl.isNotEmpty ? gif.previewUrl : gif.url;
          final isOriginal = preview == gif.url;
          return ClipRRect(
            borderRadius: BorderRadius.circular(13),
            child: Material(
              color: Palette.secondary,
              child: InkWell(
                onTap: busy ? null : () => _sendSaved(gif),
                onLongPress: busy ? null : () => _showGifActions(gif),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    GifMediaPreview(
                      url: preview,
                      mime: isOriginal ? gif.mime : '',
                      fileName: isOriginal ? gif.name : '',
                      fit: BoxFit.cover,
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
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Palette.trinary,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'GIFs',
                    style: TextStyle(
                      color: Palette.accentText,
                      fontSize: 13,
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
          Expanded(
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : _error != null && _saved.isEmpty
                    ? _emptyState(
                        icon: Icons.cloud_off_outlined,
                        title: 'Could not load GIFs.',
                        description: 'Check your connection and try again.',
                        onRetry: _loadSaved,
                      )
                    : _saved.isEmpty
                        ? _emptyState(
                            icon: Icons.gif_box_outlined,
                            title: 'No saved GIFs yet.',
                            description: 'Save a GIF from a chat message to keep it here.',
                          )
                        : _buildGrid(),
          ),
        ],
      ),
    );
  }
}
