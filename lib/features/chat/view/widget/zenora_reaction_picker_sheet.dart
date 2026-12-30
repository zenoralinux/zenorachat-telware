import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/chat/models/zenora_reaction_policy.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_reaction_emoji_preview.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_reaction_picker_view.dart';

typedef ZenoraReactionSelected = void Function(
  String emoji,
  Offset? sourceGlobalPosition,
);

class ZenoraReactionPickerSheet extends StatefulWidget {
  const ZenoraReactionPickerSheet({
    super.key,
    required this.policy,
    required this.onSelected,
  });

  final ZenoraReactionPolicy policy;
  final ZenoraReactionSelected onSelected;

  static Future<void> show(
    BuildContext context, {
    required ZenoraReactionPolicy policy,
    required ZenoraReactionSelected onSelected,
  }) {
    if (!policy.enabled || !policy.canReact) return Future<void>.value();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: ZenoraThemeColors.of(context).surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => ZenoraReactionPickerSheet(
        policy: policy,
        onSelected: (emoji, sourceGlobalPosition) {
          if (!policy.allows(emoji)) return;
          Navigator.of(sheetContext).pop();
          onSelected(emoji, sourceGlobalPosition);
        },
      ),
    );
  }

  @override
  State<ZenoraReactionPickerSheet> createState() =>
      _ZenoraReactionPickerSheetState();
}

class _ZenoraReactionPickerSheetState
    extends State<ZenoraReactionPickerSheet> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  Offset? _lastSelectionGlobalPosition;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ZenoraThemeColors.of(context);
    final height = (MediaQuery.of(context).size.height * 0.58)
        .clamp(340.0, 620.0)
        .toDouble();
    return SizedBox(
      height: height,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Choose a reaction',
                    style: TextStyle(
                      color: colors.primaryText,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close, color: colors.secondaryText),
                ),
              ],
            ),
          ),
          if (widget.policy.isCustom) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: TextField(
                controller: _searchController,
                onChanged: (value) => setState(() => _query = value.trim()),
                decoration: InputDecoration(
                  hintText: 'Search allowed reactions',
                  prefixIcon: const Icon(Icons.search),
                  isDense: true,
                  filled: true,
                  fillColor: colors.surfaceSecondary,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            Expanded(child: _buildCustomGrid()),
          ] else
            Expanded(
              child: Listener(
                onPointerDown: (event) {
                  _lastSelectionGlobalPosition = event.position;
                },
                child: EmojiPicker(
                  onEmojiSelected: (category, emoji) => widget.onSelected(
                    emoji.emoji,
                    _lastSelectionGlobalPosition,
                  ),
                  customWidget: (config, state, showSearchBar) =>
                      ZenoraReactionPickerView(
                    config,
                    state,
                    showSearchBar,
                  ),
                  config: Config(
                    checkPlatformCompatibility: true,
                    emojiViewConfig: EmojiViewConfig(
                      emojiSizeMax: 28,
                      backgroundColor: colors.surface,
                    ),
                    categoryViewConfig: CategoryViewConfig(
                      backgroundColor: colors.surface,
                      dividerColor: colors.surfaceSecondary,
                      iconColor: colors.secondaryText,
                      extraTab: CategoryExtraTab.SEARCH,
                    ),
                    bottomActionBarConfig: BottomActionBarConfig(
                      backgroundColor: colors.surface,
                      buttonColor: colors.surfaceSecondary,
                      buttonIconColor: colors.secondaryText,
                      showSearchViewButton: false,
                    ),
                    searchViewConfig: SearchViewConfig(
                      backgroundColor: colors.surface,
                      buttonIconColor: colors.secondaryText,
                      customSearchView: (config, state, showEmojiView) =>
                          ZenoraReactionPickerSearchView(
                        config: config,
                        state: state,
                        onBack: showEmojiView,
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

  Widget _buildCustomGrid() {
    final query = _query.toLowerCase();
    final values = widget.policy.allowedEmojis
        .where((emoji) => query.isEmpty || emoji.toLowerCase().contains(query))
        .toList(growable: false);
    if (values.isEmpty) {
      return Center(
        child: Text(
          'No matching reactions',
          style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText),
        ),
      );
    }
    return Listener(
      onPointerDown: (event) {
        _lastSelectionGlobalPosition = event.position;
      },
      child: GridView.builder(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 22),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 7,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
        ),
        itemCount: values.length,
        itemBuilder: (context, index) {
          final emoji = values[index];
          return Material(
            color: ZenoraThemeColors.of(context).surfaceSecondary,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => widget.onSelected(
                emoji,
                _lastSelectionGlobalPosition,
              ),
              child: Center(
                child: ZenoraReactionEmojiPreview(
                  emoji: emoji,
                  size: 28,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
