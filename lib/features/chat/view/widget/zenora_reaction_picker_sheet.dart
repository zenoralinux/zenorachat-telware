import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_reaction_theme.dart';
import 'package:telware_cross_platform/features/chat/models/zenora_reaction_policy.dart';

class ZenoraReactionPickerSheet extends StatefulWidget {
  const ZenoraReactionPickerSheet({
    super.key,
    required this.policy,
    required this.onSelected,
  });

  final ZenoraReactionPolicy policy;
  final ValueChanged<String> onSelected;

  static Future<void> show(
    BuildContext context, {
    required ZenoraReactionPolicy policy,
    required ValueChanged<String> onSelected,
  }) {
    if (!policy.enabled || !policy.canReact) return Future<void>.value();
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Palette.secondary,
      showDragHandle: true,
      dragHandleColor: Palette.accentText,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => Theme(
        data: zenoraReactionTheme(Theme.of(sheetContext)),
        child: ZenoraReactionPickerSheet(
          policy: policy,
          onSelected: (emoji) {
            Navigator.of(sheetContext).pop();
            onSelected(emoji);
          },
        ),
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

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
                const Expanded(
                  child: Text(
                    'Choose a reaction',
                    style: TextStyle(
                      color: Palette.primaryText,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close, color: Palette.accentText),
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
                  fillColor: Palette.trinary,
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
              child: EmojiPicker(
                textEditingController: _searchController,
                onEmojiSelected: (category, emoji) =>
                    widget.onSelected(emoji.emoji),
                config: const Config(
                  checkPlatformCompatibility: true,
                  emojiViewConfig: EmojiViewConfig(
                    emojiSizeMax: 28,
                    backgroundColor: Palette.secondary,
                  ),
                  categoryViewConfig: CategoryViewConfig(
                    backgroundColor: Palette.secondary,
                    dividerColor: Palette.trinary,
                    iconColor: Palette.accentText,
                    extraTab: CategoryExtraTab.SEARCH,
                  ),
                  bottomActionBarConfig: BottomActionBarConfig(
                    backgroundColor: Palette.secondary,
                    buttonColor: Palette.trinary,
                    buttonIconColor: Palette.accentText,
                    showSearchViewButton: false,
                  ),
                  searchViewConfig: SearchViewConfig(
                    backgroundColor: Palette.secondary,
                    buttonIconColor: Palette.accentText,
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
      return const Center(
        child: Text(
          'No matching reactions',
          style: TextStyle(color: Palette.accentText),
        ),
      );
    }
    return GridView.builder(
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
          color: Palette.trinary,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => widget.onSelected(emoji),
            child: Center(
              child: Text(emoji, style: const TextStyle(fontSize: 27)),
            ),
          ),
        );
      },
    );
  }
}
