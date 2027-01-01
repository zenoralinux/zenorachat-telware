
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:telware_cross_platform/core/constants/keys.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/chat/models/gif_models.dart';
import 'package:telware_cross_platform/features/chat/media_picker/presentation/gif_picker/gif_picker_view.dart';
import 'package:telware_cross_platform/features/chat/media_picker/presentation/sticker_picker/sticker_picker_view.dart';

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

    return TickerMode(
      enabled: widget.emojiShowing,
      child: Offstage(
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
                    onStickerSelected: widget.onStickerSelected,
                  ),
                  _GifPickerPanel(onGifSelected: widget.onGifSelected),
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
      ),
    );
  }
}


/// Dedicated native sticker picker. Emoji tab and the shared composer shell
/// remain unchanged; GIF and Sticker implementations own separate state.
class _StickerPickerPanel extends StatelessWidget {
  const _StickerPickerPanel({required this.onStickerSelected});

  final Future<bool> Function(String stickerName) onStickerSelected;

  @override
  Widget build(BuildContext context) {
    return StickerPickerView(onStickerSelected: onStickerSelected);
  }
}

class _GifPickerPanel extends StatelessWidget {
  const _GifPickerPanel({required this.onGifSelected});

  final Future<bool> Function(GifItem gif) onGifSelected;

  @override
  Widget build(BuildContext context) {
    return GifPickerView(onGifSelected: onGifSelected);
  }
}
