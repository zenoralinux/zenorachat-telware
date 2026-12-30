import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_reaction_emoji_preview.dart';

/// Custom renderer for emoji_picker_flutter. It keeps the package's complete
/// category/search data source and selection callbacks, replacing only the
/// visual cell with an animated reaction preview.
class ZenoraReactionPickerView extends EmojiPickerView {
  const ZenoraReactionPickerView(
    super.config,
    super.state,
    super.showSearchBar, {
    super.key,
  });

  @override
  State<ZenoraReactionPickerView> createState() =>
      _ZenoraReactionPickerViewState();
}

class _ZenoraReactionPickerViewState extends State<ZenoraReactionPickerView>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  late final PageController _pageController;
  final EmojiPickerUtils _utils = EmojiPickerUtils();
  String? _rememberedSkinTone;

  @override
  void initState() {
    super.initState();
    final categories = widget.state.categoryEmoji;
    final preferredCategory = widget.state.currentCategory ??
        widget.config.categoryViewConfig.initCategory;
    var initialIndex = categories.indexWhere(
      (entry) => entry.category == preferredCategory,
    );
    if (initialIndex < 0) initialIndex = 0;
    _tabController = TabController(
      initialIndex: initialIndex,
      length: categories.length,
      vsync: this,
    );
    _pageController = PageController(initialPage: initialIndex);
    widget.state.categoryNavigationNotifier.addListener(
      _onCategoryNavigationChanged,
    );
    if (widget.config.skinToneConfig.rememberSkinTone) {
      _utils.getRememberedSkinTone().then((tone) {
        if (mounted && tone != null) {
          setState(() => _rememberedSkinTone = tone);
        }
      });
    }
  }

  @override
  void dispose() {
    widget.state.categoryNavigationNotifier.removeListener(
      _onCategoryNavigationChanged,
    );
    _pageController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  void _onCategoryNavigationChanged() {
    final target = widget.state.categoryNavigationNotifier.value;
    if (target == null) return;
    final index = widget.state.categoryEmoji.indexWhere(
      (entry) => entry.category == target,
    );
    if (index < 0 || !mounted) return;
    final current = _pageController.hasClients
        ? _pageController.page?.round()
        : null;
    if (current != index && _pageController.hasClients) {
      _pageController.jumpToPage(index);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final emojiSize = widget.config.emojiViewConfig.getEmojiSize(
          constraints.maxWidth,
        );
        final emojiBoxSize = widget.config.emojiViewConfig.getEmojiBoxSize(
          constraints.maxWidth,
        );
        return EmojiContainer(
          color: widget.config.emojiViewConfig.backgroundColor,
          buttonMode: widget.config.emojiViewConfig.buttonMode,
          child: ClipRect(
            child: Column(
              children: <Widget>[
                for (final item in <EmojiPickerItem>[
                  widget.config.viewOrderConfig.top,
                  widget.config.viewOrderConfig.middle,
                  widget.config.viewOrderConfig.bottom,
                ])
                  if (item == EmojiPickerItem.categoryBar)
                    _buildCategoryBar()
                  else if (item == EmojiPickerItem.emojiView)
                    _buildEmojiPages(emojiSize, emojiBoxSize)
                  else
                    _buildBottomBar(),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCategoryBar() => DefaultCategoryView(
        widget.config,
        widget.state,
        _tabController,
        _pageController,
      );

  Widget _buildBottomBar() {
    if (!widget.config.bottomActionBarConfig.enabled) {
      return const SizedBox.shrink();
    }
    return DefaultBottomActionBar(
      widget.config,
      widget.state,
      widget.showSearchBar,
    );
  }

  Widget _buildEmojiPages(double emojiSize, double emojiBoxSize) {
    if (widget.state.categoryEmoji.isEmpty) return const SizedBox.shrink();
    return Flexible(
      child: PageView.builder(
        controller: _pageController,
        itemCount: widget.state.categoryEmoji.length,
        onPageChanged: (index) {
          _tabController.animateTo(
            index,
            duration:
                widget.config.categoryViewConfig.tabIndicatorAnimDuration,
          );
          widget.state.onCategoryChanged?.call(
            widget.state.categoryEmoji[index].category,
          );
        },
        itemBuilder: (context, index) {
          final category = widget.state.categoryEmoji[index];
          if (category.category == Category.RECENT &&
              category.emoji.isEmpty) {
            return widget.config.emojiViewConfig.noRecents;
          }
          return GridView.builder(
            key: ValueKey<String>('zenora-reaction-category-${category.category.name}'),
            padding: widget.config.emojiViewConfig.gridPadding,
            primary: false,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: widget.config.emojiViewConfig.columns,
              mainAxisSpacing: widget.config.emojiViewConfig.verticalSpacing,
              crossAxisSpacing: widget.config.emojiViewConfig.horizontalSpacing,
            ),
            itemCount: category.emoji.length,
            itemBuilder: (context, emojiIndex) {
              final emoji = _utils.applyDisplaySkinTone(
                category.emoji[emojiIndex],
                widget.config.skinToneConfig,
                _rememberedSkinTone,
              );
              return _buildCell(
                emoji: emoji,
                category: category.category,
                emojiSize: emojiSize,
                emojiBoxSize: emojiBoxSize,
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildCell({
    required Emoji emoji,
    required Category? category,
    required double emojiSize,
    required double emojiBoxSize,
  }) {
    return GestureDetector(
      onLongPress: emoji.hasSkinTone
          ? () => _showSkinToneOptions(emoji, category)
          : null,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => widget.state.onEmojiSelected(category, emoji),
          child: SizedBox(
            width: emojiBoxSize,
            height: emojiBoxSize,
            child: Center(
              child: ZenoraReactionEmojiPreview(
                emoji: emoji.emoji,
                size: emojiSize,
                semanticsLabel: emoji.name,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showSkinToneOptions(Emoji emoji, Category? category) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (context) => Padding(
        padding: const EdgeInsets.all(20),
        child: Wrap(
          alignment: WrapAlignment.spaceEvenly,
          spacing: 18,
          runSpacing: 14,
          children: <String>['none', ...SkinTone.values].map((tone) {
            final option = tone == 'none'
                ? _utils.removeSkinTone(emoji)
                : _utils.applySkinTone(emoji, tone);
            return InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => Navigator.of(context).pop(tone),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Text(option.emoji, style: const TextStyle(fontSize: 28)),
              ),
            );
          }).toList(),
        ),
      ),
    );
    if (!mounted || selected == null) return;
    final toned = selected == 'none'
        ? _utils.removeSkinTone(emoji)
        : _utils.applySkinTone(emoji, selected);
    _rememberedSkinTone = selected == 'none' ? null : selected;
    await _utils.setRememberedSkinTone(_rememberedSkinTone);
    if (mounted) {
      setState(() {});
      widget.state.onEmojiSelected(category, toned);
    }
  }
}

/// Animated search results that use the same search index as
/// emoji_picker_flutter while keeping the result visuals animated.
class ZenoraReactionPickerSearchView extends StatefulWidget {
  const ZenoraReactionPickerSearchView({
    super.key,
    required this.config,
    required this.state,
    required this.onBack,
  });

  final Config config;
  final EmojiViewState state;
  final VoidCallback onBack;

  @override
  State<ZenoraReactionPickerSearchView> createState() =>
      _ZenoraReactionPickerSearchViewState();
}

class _ZenoraReactionPickerSearchViewState
    extends State<ZenoraReactionPickerSearchView> {
  final EmojiPickerUtils _utils = EmojiPickerUtils();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  List<Emoji> _results = const <Emoji>[];
  String? _rememberedSkinTone;
  int _searchRevision = 0;

  @override
  void initState() {
    super.initState();
    if (widget.config.skinToneConfig.rememberSkinTone) {
      _utils.getRememberedSkinTone().then((tone) {
        if (mounted && tone != null) {
          setState(() => _rememberedSkinTone = tone);
        }
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _search(String query) async {
    final revision = ++_searchRevision;
    if (query.trim().isEmpty) {
      if (mounted) setState(() => _results = const <Emoji>[]);
      return;
    }
    final results = await _utils.searchEmoji(
      query,
      widget.state.categoryEmoji,
      checkPlatformCompatibility:
          widget.config.checkPlatformCompatibility,
      includeEnglishKeywords:
          widget.config.searchViewConfig.includeEnglishKeywords,
    );
    if (mounted && revision == _searchRevision) {
      setState(() => _results = results);
    }
  }

  Widget _buildResultCell(Emoji rawEmoji, double size, double boxSize) {
    final emoji = _utils.applyDisplaySkinTone(
      rawEmoji,
      widget.config.skinToneConfig,
      _rememberedSkinTone,
    );
    return GestureDetector(
      onLongPress: emoji.hasSkinTone
          ? () => _showSkinToneOptions(emoji)
          : null,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => widget.state.onEmojiSelected(null, emoji),
          child: SizedBox(
            width: boxSize,
            height: boxSize,
            child: Center(
              child: ZenoraReactionEmojiPreview(
                emoji: emoji.emoji,
                size: size,
                semanticsLabel: emoji.name,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showSkinToneOptions(Emoji emoji) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (context) => Padding(
        padding: const EdgeInsets.all(20),
        child: Wrap(
          alignment: WrapAlignment.spaceEvenly,
          spacing: 18,
          runSpacing: 14,
          children: <String>['none', ...SkinTone.values].map((tone) {
            final option = tone == 'none'
                ? _utils.removeSkinTone(emoji)
                : _utils.applySkinTone(emoji, tone);
            return InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => Navigator.of(context).pop(tone),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Text(option.emoji, style: const TextStyle(fontSize: 28)),
              ),
            );
          }).toList(),
        ),
      ),
    );
    if (!mounted || selected == null) return;
    final toned = selected == 'none'
        ? _utils.removeSkinTone(emoji)
        : _utils.applySkinTone(emoji, selected);
    _rememberedSkinTone = selected == 'none' ? null : selected;
    await _utils.setRememberedSkinTone(_rememberedSkinTone);
    if (mounted) {
      setState(() {});
      widget.state.onEmojiSelected(null, toned);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final emojiSize = widget.config.emojiViewConfig.getEmojiSize(
          constraints.maxWidth,
        );
        final emojiBoxSize = widget.config.emojiViewConfig.getEmojiBoxSize(
          constraints.maxWidth,
        );
        return Container(
          color: widget.config.searchViewConfig.backgroundColor,
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Back to reactions',
                    onPressed: widget.onBack,
                    color: widget.config.searchViewConfig.buttonIconColor,
                    icon: const Icon(Icons.arrow_back),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      focusNode: _focusNode,
                      onChanged: _search,
                      style: widget.config.searchViewConfig.inputTextStyle,
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        hintText: widget.config.searchViewConfig.hintText,
                        hintStyle:
                            widget.config.searchViewConfig.hintTextStyle,
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 12),
                      ),
                    ),
                  ),
                ],
              ),
              Expanded(
                child: _results.isEmpty
                    ? Center(
                        child: Text(
                          _searchController.text.isEmpty
                              ? 'Search reactions'
                              : 'No matching reactions',
                          style: TextStyle(
                            color: widget.config.searchViewConfig.buttonIconColor,
                          ),
                        ),
                      )
                    : GridView.builder(
                        padding: widget.config.emojiViewConfig.gridPadding,
                        gridDelegate:
                            SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount:
                              widget.config.emojiViewConfig.columns,
                          mainAxisSpacing:
                              widget.config.emojiViewConfig.verticalSpacing,
                          crossAxisSpacing:
                              widget.config.emojiViewConfig.horizontalSpacing,
                        ),
                        itemCount: _results.length,
                        itemBuilder: (context, index) => _buildResultCell(
                          _results[index],
                          emojiSize,
                          emojiBoxSize,
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
