import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:path_provider/path_provider.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/chat/models/sticker_models.dart';
import 'package:telware_cross_platform/features/chat/models/gif_models.dart';
import 'package:telware_cross_platform/features/chat/repository/sticker_repository.dart';
import 'package:telware_cross_platform/features/chat/repository/gif_repository.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_media_preview.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_pack_sheet.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_picker_media_preview.dart';

enum EmojiPickerTab { emoji, stickers, gif }

extension EmojiPickerTabPresentation on EmojiPickerTab {
  IconData get composerIcon {
    switch (this) {
      case EmojiPickerTab.emoji:
        return Icons.emoji_emotions_outlined;
      case EmojiPickerTab.stickers:
        return Icons.sticky_note_2_outlined;
      case EmojiPickerTab.gif:
        return Icons.gif_box_outlined;
    }
  }

  String get composerLabel {
    switch (this) {
      case EmojiPickerTab.emoji:
        return 'Emoji';
      case EmojiPickerTab.stickers:
        return 'Stickers';
      case EmojiPickerTab.gif:
        return 'GIF';
    }
  }
}

class EmojiPickerWidget extends StatefulWidget {
  const EmojiPickerWidget({
    super.key,
    required this.textEditingController,
    required this.emojiShowing,
    required this.onSelectedMedia,
    required this.onStickerSelected,
    required this.onGifSelected,
    this.onEmojiSelected,
    this.onBackspacePressed,
    this.initialTabIndex = 0,
    this.panelHeight = 280,
    this.onTabChanged,
  });

  final TextEditingController textEditingController;
  final bool emojiShowing;
  final void Function(Category? category, Emoji? emoji)? onEmojiSelected;
  final void Function(String filePath, String type) onSelectedMedia;
  final Future<bool> Function(String stickerName) onStickerSelected;
  final Future<bool> Function(GifItem gif) onGifSelected;
  final void Function()? onBackspacePressed;
  final int initialTabIndex;
  final double panelHeight;
  final ValueChanged<int>? onTabChanged;

  @override
  State<EmojiPickerWidget> createState() => _EmojiPickerWidgetState();
}

class _EmojiPickerWidgetState extends State<EmojiPickerWidget>
    with SingleTickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();
  late final TabController _tabController;
  late int _lastReportedTab;

  @override
  void initState() {
    super.initState();
    _lastReportedTab = widget.initialTabIndex.clamp(0, 2).toInt();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: _lastReportedTab,
    )..addListener(_handleTabChanged);
  }

  @override
  void didUpdateWidget(covariant EmojiPickerWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final requestedIndex = widget.initialTabIndex.clamp(0, 2).toInt();
    if (requestedIndex != _tabController.index &&
        !_tabController.indexIsChanging) {
      _tabController.animateTo(requestedIndex);
    }
  }

  void _handleTabChanged() {
    if (_tabController.indexIsChanging) return;
    final index = _tabController.index;
    if (index == _lastReportedTab) return;
    _lastReportedTab = index;
    if (mounted) setState(() {});
    widget.onTabChanged?.call(index);
  }

  @override
  void dispose() {
    _tabController
      ..removeListener(_handleTabChanged)
      ..dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Widget _tab(String label, IconData icon) => Tab(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    // Match the last measured soft-keyboard height. Replacing the IME with a
    // panel of the same height keeps the message composer at the same Y offset.
    final themeColors = ZenoraThemeColors.of(context);
    final panelHeight = widget.panelHeight.isFinite
        ? widget.panelHeight.clamp(200.0, 460.0).toDouble()
        : 280.0;

    return Offstage(
      offstage: !widget.emojiShowing,
      child: SizedBox(
        height: panelHeight,
        child: Column(
          children: [
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  EmojiPicker(
                    key: GlobalKeyCategoryManager.addKey('emojiPicker'),
                    textEditingController: widget.textEditingController,
                    scrollController: _scrollController,
                    config: Config(
                      checkPlatformCompatibility: true,
                      emojiViewConfig: EmojiViewConfig(
                        emojiSizeMax: 28,
                        backgroundColor: themeColors.composerSurface,
                      ),
                      categoryViewConfig: CategoryViewConfig(
                        backgroundColor: themeColors.composerSurface,
                        dividerColor: themeColors.composerSurface,
                        iconColor: themeColors.composerSecondaryText,
                        extraTab: CategoryExtraTab.SEARCH,
                      ),
                      bottomActionBarConfig: BottomActionBarConfig(
                        backgroundColor: themeColors.composerSurface,
                        buttonColor: themeColors.composerSurface,
                        buttonIconColor: themeColors.composerSecondaryText,
                        showSearchViewButton: false,
                      ),
                      searchViewConfig: SearchViewConfig(
                        backgroundColor: themeColors.composerSurface,
                        buttonIconColor: themeColors.composerSecondaryText,
                      ),
                    ),
                    onEmojiSelected: widget.onEmojiSelected,
                  ),
                  _StickerPickerPanel(
                    isActive: widget.emojiShowing && _tabController.index == 1,
                    onStickerSelected: widget.onStickerSelected,
                  ),
                  _GifPickerPanel(
                    isActive: widget.emojiShowing && _tabController.index == 2,
                    onGifSelected: widget.onGifSelected,
                  ),
                ],
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: ZenoraThemeColors.of(context).composerSurface,
                border: Border(
                  top: BorderSide(color: ZenoraThemeColors.of(context).composerSecondaryText.withOpacity(.12)),
                ),
              ),
              child: TabBar(
                key: GlobalKeyCategoryManager.addKey('emojiPickerTabBar'),
                controller: _tabController,
                dividerHeight: 0,
                labelColor: Theme.of(context).colorScheme.primary,
                unselectedLabelColor: ZenoraThemeColors.of(context).composerSecondaryText.withOpacity(.68),
                indicatorColor: Theme.of(context).colorScheme.primary,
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
    );
  }
}

class _StickerPickerPanel extends StatefulWidget {
  const _StickerPickerPanel({
    required this.isActive,
    required this.onStickerSelected,
  });

  final bool isActive;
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
  final Map<String, StickerItem> _stickerByName = <String, StickerItem>{};
  List<_StickerSection>? _cachedSections;
  StickerPreferences _preferences = const StickerPreferences();
  String _collection = 'recent';
  List<String> _sectionOrder = <String>[];
  bool _showingManager = false;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  bool get _mediaActive => widget.isActive && !_showingManager;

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
        _stickerByName
          ..clear()
          ..addEntries(catalog.stickers.map((item) => MapEntry(item.name, item)));
        _preferences = catalog.preferences;
        _cachedSections = null;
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
    return tokens
        .map((token) => _stickerByName[token])
        .whereType<StickerItem>()
        .where((item) => item.isSendable)
        .toList(growable: false);
  }

  List<_StickerSection> _sections() {
    final cached = _cachedSections;
    if (cached != null) return cached;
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
    _cachedSections = List<_StickerSection>.unmodifiable(items);
    return _cachedSections!;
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
          _cachedSections = null;
          _refreshSectionOrder();
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update favorites. Please try again.')),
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
    setState(() {
      _preferences = _preferences.copyWith(recent: recent);
      _cachedSections = null;
      _refreshSectionOrder();
    });
  }

  Future<void> _openPackManager() async {
    final catalog = _catalog;
    if (catalog == null || _saving) return;
    setState(() => _showingManager = true);
    StickerPreferences? saved;
    try {
      saved = await showModalBottomSheet<StickerPreferences>(
        context: context,
        isScrollControlled: true,
        backgroundColor: ZenoraThemeColors.of(context).composerSurface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (context) => _StickerPackManagerSheet(
          catalog: catalog,
          preferences: _preferences,
          repository: _repository,
        ),
      );
    } finally {
      if (mounted) setState(() => _showingManager = false);
    }
    if (!mounted || saved == null) return;
    setState(() {
      _preferences = saved!;
      _cachedSections = null;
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
          color: active ? Theme.of(context).colorScheme.primary.withOpacity(.16) : ZenoraThemeColors.of(context).composerSurface,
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
                        isActive: _mediaActive,
                        posterOnly: true,
                        placeholderUrl: section.preview!.previewUrl,
                        cacheKey: 'sticker-pack-icon:' + section.preview!.name,
                        maxPixelDimension: 96,
                      ),
                    )
                  : Icon(
                      section.icon,
                      color: active ? Theme.of(context).colorScheme.primary : ZenoraThemeColors.of(context).composerSecondaryText,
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
              color: ZenoraThemeColors.of(context).composerSecondaryText.withOpacity(.75),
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
                      onLongPress: () async {
                        setState(() => _showingManager = true);
                        try {
                          await StickerPackSheet.show(
                            context: context,
                            stickerName: sticker.name,
                            catalog: _catalog,
                            onSendSticker: widget.onStickerSelected,
                          );
                        } finally {
                          if (mounted) setState(() => _showingManager = false);
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(7),
                        child: StickerMediaPreview(
                          url: sticker.url,
                          animated: sticker.isAnimatedVideo,
                          isActive: _mediaActive,
                          placeholderUrl: sticker.previewUrl,
                          cacheKey: 'sticker:' + sticker.name,
                          maxPixelDimension: 176,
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
                            ? Theme.of(context).colorScheme.primary
                            : ZenoraThemeColors.of(context).composerSecondaryText.withOpacity(.75),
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
      color: ZenoraThemeColors.of(context).composerSurface,
      child: Column(
        children: [
          SizedBox(
            height: 56,
            child: Row(
              children: [
                Expanded(
                  child: ListView.builder(
                    controller: _selectorScrollController,
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    itemCount: sections.length,
                    itemBuilder: (context, index) =>
                        _selectorButton(sections[index]),
                  ),
                ),
                IconButton(
                  tooltip: 'Manage Sticker Packs',
                  onPressed: _loading || _saving ? null : _openPackManager,
                  icon: Icon(Icons.add_circle_outline_rounded),
                  color: Theme.of(context).colorScheme.primary,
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
                            Icon(Icons.cloud_off_outlined, color: ZenoraThemeColors.of(context).composerSecondaryText),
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
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      section.stickers.length.toString(),
                                      style: TextStyle(
                                        color: ZenoraThemeColors.of(context).composerSecondaryText.withOpacity(.72),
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
          SnackBar(content: Text('Could not update the pack. Check your connection.')),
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
                color: ZenoraThemeColors.of(context).composerSecondaryText.withOpacity(.35),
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
                    icon: Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: widget.catalog.packs.length,
                separatorBuilder: (_, __) =>
                    Divider(color: ZenoraThemeColors.of(context).composerSecondaryText.withOpacity(.10), height: 1),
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
                          ? Icon(Icons.sticky_note_2_outlined)
                          : StickerMediaPreview(
                              url: preview.url,
                              animated: preview.isAnimatedVideo,
                              isActive: true,
                              placeholderUrl: preview.previewUrl,
                              cacheKey: 'sticker-manager:' + preview.name,
                              maxPixelDimension: 96,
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
                              color: isEnabled ? ZenoraThemeColors.of(context).composerSecondaryText : Theme.of(context).colorScheme.primary,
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
  const _GifPickerPanel({
    required this.isActive,
    required this.onGifSelected,
  });

  final bool isActive;
  final Future<bool> Function(GifItem gif) onGifSelected;

  @override
  State<_GifPickerPanel> createState() => _GifPickerPanelState();
}

class _GifPickerPanelState extends State<_GifPickerPanel> {
  final GifRepository _repository = GifRepository();
  final ScrollController _gridScrollController = ScrollController();
  final Set<String> _busyItems = <String>{};
  final Map<int, String> _downloadedPaths = <int, String>{};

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
        'file_path': _downloadedPaths[gif.uploadId] ?? gif.filePath,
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
          filePath: cached.filePath.isNotEmpty ? cached.filePath : current.filePath,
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

      final localPath = _downloadedPaths[imported.uploadId] ?? imported.filePath;
      final sent = await widget.onGifSelected(
        imported.copyWith(filePath: localPath),
      );
      if (!mounted) return;
      if (!sent) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not send this GIF. Please try again.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not load this GIF. Please try again.')),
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
          SnackBar(content: Text('Could not remove this GIF. Please try again.')),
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
      backgroundColor: ZenoraThemeColors.of(context).composerSurface,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListTile(
          leading: Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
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
            Icon(icon, size: 38, color: ZenoraThemeColors.of(context).composerSecondaryText.withOpacity(.72)),
            const SizedBox(height: 12),
            Text(title, textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w600)),
            if (description != null) ...[
              const SizedBox(height: 6),
              Text(description, textAlign: TextAlign.center,
                  style: TextStyle(color: ZenoraThemeColors.of(context).composerSecondaryText.withOpacity(.72), fontSize: 12)),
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
  }) {
    final key = _busyKey(gif);
    final mediaCacheKey = gif.uploadId > 0
        ? 'gif-' + gif.uploadId.toString()
        : 'gif-' + gif.tenorId;
    final busy = _busyItems.contains(key);
    final ratio = _aspectRatio(gif);
    final preview = gif.previewUrl.isNotEmpty ? gif.previewUrl : gif.url;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : (MediaQuery.sizeOf(context).width - 32) / 3;
        return SizedBox(
          height: width / ratio,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: Material(
              color: ZenoraThemeColors.of(context).composerSurface,
              child: InkWell(
                onTap: busy ? null : () => _sendGif(gif),
                onLongPress: isSaved ? () => _showSavedGifActions(gif) : null,
                child: gif.isVideo
                    ? ZenoraPickerVideoPreview(
                        url: gif.url,
                        filePath: gif.filePath,
                        previewUrl: preview != gif.url ? preview : null,
                        downloadUrl: gif.downloadUrl,
                        fileName: gif.name,
                        uploadId: gif.uploadId,
                        cacheKey: mediaCacheKey,
                        isActive: widget.isActive,
                        fit: BoxFit.cover,
                        maxTexturePixels: 256,
                        priority: 20,
                        placeholder: const ColoredBox(
                          color: Color(0xFF24262C),
                        ),
                      )
                    : ZenoraPickerImagePreview(
                        url: gif.url,
                        filePath: gif.filePath,
                        previewUrl: preview != gif.url ? preview : null,
                        downloadUrl: gif.downloadUrl,
                        fileName: gif.name,
                        uploadId: gif.uploadId,
                        cacheKey: mediaCacheKey,
                        isActive: widget.isActive,
                        isAnimated: true,
                        maxPixelDimension: 256,
                        fit: BoxFit.cover,
                        placeholder: const ColoredBox(
                          color: Color(0xFF24262C),
                        ),
                      ),
              ),
            ),
          ),
        );
      },
    );
  }

  String _gifStableKey(GifItem gif) => gif.uploadId > 0
      ? 'upload:${gif.uploadId}'
      : 'tenor:${gif.tenorId}';

  Widget _buildGridSection(
    List<GifItem> items, {
    required bool isSaved,
    required String sectionId,
  }) {
    final childIndexes = <String, int>{
      for (var index = 0; index < items.length; index++)
        _gifStableKey(items[index]): index,
    };
    return SliverPadding(
      key: ValueKey<String>('gif-section-padding-$sectionId'),
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 12),
      sliver: SliverMasonryGrid.count(
        key: ValueKey<String>('gif-section-grid-$sectionId'),
        crossAxisCount: 3,
        mainAxisSpacing: 7,
        crossAxisSpacing: 7,
        childCount: items.length,
        findChildIndexCallback: (key) {
          if (key is! ValueKey<String>) return null;
          return childIndexes[key.value];
        },
        itemBuilder: (context, index) => KeyedSubtree(
          key: ValueKey<String>(_gifStableKey(items[index])),
          child: _gifTile(items[index], isSaved: isSaved),
        ),
      ),
    );
  }

  Widget _buildSkeletonGrid() {
    const ratios = <double>[1.15, .82, 1.45, .95, 1.2, .72, 1.35, .9, 1.05, .78, 1.28, .88];
    return CustomScrollView(
      physics: const NeverScrollableScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 12),
          sliver: SliverMasonryGrid.count(
            crossAxisCount: 3,
            mainAxisSpacing: 7,
            crossAxisSpacing: 7,
            childCount: ratios.length,
            itemBuilder: (context, index) => LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                return Skeletonizer(
                  enabled: true,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: Container(
                      height: width / ratios[index],
                      color: ZenoraThemeColors.of(context).composerSurface,
                      alignment: Alignment.center,
                      child: const Text('GIF'),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSections(
    List<GifItem> recentItems,
    List<GifItem> savedItems,
  ) {
    return RefreshIndicator(
      onRefresh: _loadSaved,
      child: CustomScrollView(
        key: const PageStorageKey<String>('zenora-gif-picker-sections'),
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
                    color: ZenoraThemeColors.of(context).composerSecondaryText,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            _buildGridSection(
              recentItems,
              isSaved: true,
              sectionId: 'recent',
            ),
          ],
          if (savedItems.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(12, recentItems.isEmpty ? 12 : 5, 12, 8),
                child: Text(
                  'Saved GIFs',
                  style: TextStyle(
                    color: ZenoraThemeColors.of(context).composerSecondaryText,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            _buildGridSection(
              savedItems,
              isSaved: true,
              sectionId: 'saved',
            ),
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
      content = _buildSkeletonGrid();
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
      color: ZenoraThemeColors.of(context).composerSurface,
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
                      color: ZenoraThemeColors.of(context).composerSecondaryText,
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
                    icon: Icon(Icons.refresh_rounded, size: 20),
                    color: ZenoraThemeColors.of(context).composerSecondaryText,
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
