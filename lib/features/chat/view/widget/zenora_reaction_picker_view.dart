import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_reaction_emoji_preview.dart';

/// Custom renderer for emoji_picker_flutter 3.1.x. It retains the package's
/// complete category data, search index and selection callbacks while
/// replacing the Unicode cell artwork with an animated visual.
class ZenoraReactionPickerView extends EmojiPickerView {
  const ZenoraReactionPickerView(
    Config config,
    EmojiViewState state,
    VoidCallback showSearchBar, {
    Key? key,
  }) : super(config, state, showSearchBar, key: key);

  @override
  State<ZenoraReactionPickerView> createState() =>
      _ZenoraReactionPickerViewState();
}

class _ZenoraReactionPickerViewState extends State<ZenoraReactionPickerView>
    with SingleTickerProviderStateMixin, SkinToneOverlayStateMixin {
  late final TabController _tabController;
  late final PageController _pageController;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    var initialIndex = widget.state.categoryEmoji.indexWhere(
      (entry) =>
          entry.category == widget.config.categoryViewConfig.initCategory,
    );
    if (initialIndex < 0) initialIndex = 0;

    _tabController = TabController(
      initialIndex: initialIndex,
      length: widget.state.categoryEmoji.length,
      vsync: this,
    );
    _pageController = PageController(initialPage: initialIndex)
      ..addListener(closeSkinToneOverlay);
    _scrollController.addListener(closeSkinToneOverlay);
    super.initState();
  }

  @override
  void dispose() {
    closeSkinToneOverlay();
    _pageController.dispose();
    _scrollController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final emojiSize =
            widget.config.emojiViewConfig.getEmojiSize(constraints.maxWidth);
        final emojiBoxSize =
            widget.config.emojiViewConfig.getEmojiBoxSize(constraints.maxWidth);

        return EmojiContainer(
          color: widget.config.emojiViewConfig.backgroundColor,
          buttonMode: widget.config.emojiViewConfig.buttonMode,
          child: ClipRect(
            child: Column(
              children: [
                widget.config.viewOrderConfig.top,
                widget.config.viewOrderConfig.middle,
                widget.config.viewOrderConfig.bottom,
              ].map((item) {
                switch (item) {
                  case EmojiPickerItem.categoryBar:
                    return _buildCategoryBar();
                  case EmojiPickerItem.emojiView:
                    return _buildEmojiPages(emojiSize, emojiBoxSize);
                  case EmojiPickerItem.searchBar:
                    return _buildBottomBar();
                }
              }).toList(),
            ),
          ),
        );
      },
    );
  }

  Widget _buildCategoryBar() {
    return widget.config.categoryViewConfig.customCategoryView != null
        ? widget.config.categoryViewConfig.customCategoryView!(
            widget.config,
            widget.state,
            _tabController,
            _pageController,
          )
        : DefaultCategoryView(
            widget.config,
            widget.state,
            _tabController,
            _pageController,
          );
  }

  Widget _buildBottomBar() {
    if (!widget.config.bottomActionBarConfig.enabled) {
      return const SizedBox.shrink();
    }
    return widget.config.bottomActionBarConfig.customBottomActionBar != null
        ? widget.config.bottomActionBarConfig.customBottomActionBar!(
            widget.config,
            widget.state,
            widget.showSearchBar,
          )
        : DefaultBottomActionBar(
            widget.config,
            widget.state,
            widget.showSearchBar,
          );
  }

  Widget _buildEmojiPages(double emojiSize, double emojiBoxSize) {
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
        },
        itemBuilder: (context, index) => _buildPage(
          emojiSize,
          emojiBoxSize,
          widget.state.categoryEmoji[index],
        ),
      ),
    );
  }

  Widget _buildPage(
    double emojiSize,
    double emojiBoxSize,
    CategoryEmoji categoryEmoji,
  ) {
    if (categoryEmoji.category == Category.RECENT &&
        categoryEmoji.emoji.isEmpty) {
      return Center(child: widget.config.emojiViewConfig.noRecents);
    }

    return GridView.builder(
      key: Key('zenora-reaction-category-${categoryEmoji.category.name}'),
      controller: _scrollController,
      primary: false,
      padding: widget.config.emojiViewConfig.gridPadding,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: widget.config.emojiViewConfig.columns,
        mainAxisSpacing: widget.config.emojiViewConfig.verticalSpacing,
        crossAxisSpacing: widget.config.emojiViewConfig.horizontalSpacing,
      ),
      itemCount: categoryEmoji.emoji.length,
      itemBuilder: (context, index) {
        final emoji = categoryEmoji.emoji[index];
        final linkKey = categoryEmoji.category.name + emoji.emoji;
        return addSkinToneTargetIfAvailable(
          hasSkinTone: emoji.hasSkinTone,
          linkKey: linkKey,
          child: Builder(
            builder: (cellContext) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onLongPress: emoji.hasSkinTone
                  ? () => _openSkinToneDialog(
                        cellContext,
                        emoji,
                        emojiSize,
                        categoryEmoji,
                        linkKey,
                      )
                  : closeSkinToneOverlay,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => widget.state.onEmojiSelected(
                    categoryEmoji.category,
                    emoji,
                  ),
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
            ),
          ),
        );
      },
    );
  }

  void _openSkinToneDialog(
    BuildContext cellContext,
    Emoji emoji,
    double emojiSize,
    CategoryEmoji categoryEmoji,
    String linkKey,
  ) {
    final renderObject = cellContext.findRenderObject();
    final offset = renderObject is RenderBox
        ? renderObject.localToGlobal(Offset.zero)
        : Offset.zero;
    showSkinToneOverlay(
      offset,
      emoji,
      emojiSize,
      categoryEmoji,
      widget.config,
      _onSkinTonedEmojiSelected,
      links[linkKey]!,
    );
  }

  void _onSkinTonedEmojiSelected(Category? category, Emoji emoji) {
    widget.state.onEmojiSelected(category, emoji);
    closeSkinToneOverlay();
  }
}

/// Search-view adapter built on the public 3.1.x SearchViewState API. Search
/// results keep the package's English keyword matching and recent-search
/// behavior, while their cells use the same animated renderer as categories.
class ZenoraReactionPickerSearchView extends SearchView {
  const ZenoraReactionPickerSearchView(
    Config config,
    EmojiViewState state,
    VoidCallback showEmojiView, {
    Key? key,
  }) : super(config, state, showEmojiView, key: key);

  @override
  State<ZenoraReactionPickerSearchView> createState() =>
      _ZenoraReactionPickerSearchViewState();
}

class _ZenoraReactionPickerSearchViewState
    extends SearchViewState<ZenoraReactionPickerSearchView> {
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final emojiSize =
            widget.config.emojiViewConfig.getEmojiSize(constraints.maxWidth);
        final emojiBoxSize =
            widget.config.emojiViewConfig.getEmojiBoxSize(constraints.maxWidth);

        return Container(
          color: widget.config.searchViewConfig.backgroundColor,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Back to reactions',
                    onPressed: () {
                      closeSkinToneOverlay();
                      widget.showEmojiView();
                    },
                    color: widget.config.searchViewConfig.buttonIconColor,
                    icon: const Icon(Icons.arrow_back),
                  ),
                  Expanded(
                    child: TextField(
                      onChanged: onTextInputChanged,
                      focusNode: focusNode,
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
                child: results.isEmpty
                    ? Center(
                        child: Text(
                          'Search reactions',
                          style: TextStyle(
                            color:
                                widget.config.searchViewConfig.buttonIconColor,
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
                        itemCount: results.length,
                        itemBuilder: (context, index) => _buildSearchCell(
                          results[index],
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

  Widget _buildSearchCell(
    Emoji emoji,
    double emojiSize,
    double emojiBoxSize,
  ) {
    return addSkinToneTargetIfAvailable(
      hasSkinTone: emoji.hasSkinTone,
      linkKey: emoji.emoji,
      child: Builder(
        builder: (cellContext) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: emoji.hasSkinTone
              ? () => _openSearchSkinToneDialog(cellContext, emoji, emojiSize)
              : closeSkinToneOverlay,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => widget.state.onEmojiSelected(null, emoji),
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
        ),
      ),
    );
  }

  void _openSearchSkinToneDialog(
    BuildContext cellContext,
    Emoji emoji,
    double emojiSize,
  ) {
    final renderObject = cellContext.findRenderObject();
    final offset = renderObject is RenderBox
        ? renderObject.localToGlobal(Offset.zero)
        : Offset.zero;
    showSkinToneOverlay(
      offset,
      emoji,
      emojiSize,
      null,
      widget.config,
      _onSearchSkinTonedEmojiSelected,
      links[emoji.emoji]!,
    );
  }

  void _onSearchSkinTonedEmojiSelected(Category? category, Emoji emoji) {
    widget.state.onEmojiSelected(category, emoji);
    closeSkinToneOverlay();
  }
}
