import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

class FloatingMenuOverlay extends StatelessWidget {
  final VoidCallback onDismiss;
  final VoidCallback onReply;
  final VoidCallback onCopy;
  final VoidCallback onForward;
  final VoidCallback onPin;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final bool isSentByMe;
  final bool pinned;
  final bool showCopy;
  final bool showGroupReaders;
  final int readByCount;
  final VoidCallback? onViewReaders;
  final List<String> quickReactions;
  final ValueChanged<String>? onQuickReact;
  final VoidCallback? onMoreReactions;
  final Rect? anchorRect;

  const FloatingMenuOverlay({
    super.key,
    required this.onDismiss,
    required this.onReply,
    required this.onCopy,
    required this.onForward,
    required this.onPin,
    required this.onEdit,
    required this.onDelete,
    required this.isSentByMe,
    required this.pinned,
    this.showCopy = true,
    this.showGroupReaders = false,
    this.readByCount = 0,
    this.onViewReaders,
    this.quickReactions = const <String>[],
    this.onQuickReact,
    this.onMoreReactions,
    this.anchorRect,
  });

  final textStyle = const TextStyle(fontSize: 14);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final anchor = anchorRect ??
            Rect.fromCenter(
              center: Offset(size.width / 2, size.height / 2),
              width: 1,
              height: 1,
            );
        final menuWidth = size.width < 260 ? size.width - 24 : 236.0;
        final menuLeft = (anchor.center.dx - menuWidth / 2)
            .clamp(12.0, size.width - menuWidth - 12.0)
            .toDouble();
        final desiredMenuHeight =
            (size.height * .58).clamp(220.0, 430.0).toDouble();
        final showQuick = quickReactions.isNotEmpty && onQuickReact != null;
        final quickWidth = (size.width - 24).clamp(180.0, 344.0).toDouble();
        final quickLeft = (anchor.center.dx - quickWidth / 2)
            .clamp(12.0, size.width - quickWidth - 12.0)
            .toDouble();
        final quickTop = (anchor.top - 58)
            .clamp(12.0, (size.height - 58).clamp(12.0, size.height))
            .toDouble();

        // Keep the action panel and reaction capsule in separate vertical
        // zones. The previous fixed-height fallback could overlap the two
        // surfaces when neither side of the message had 430 px available.
        final below = anchor.bottom + 8;
        final spaceBelow = (size.height - below - 12).clamp(0.0, size.height).toDouble();
        final aboveBoundary = showQuick ? quickTop - 8 : anchor.top - 8;
        final spaceAbove = (aboveBoundary - 12).clamp(0.0, size.height).toDouble();
        final placeBelow = spaceBelow >= spaceAbove;
        final availableMenuHeight = placeBelow ? spaceBelow : spaceAbove;
        final menuHeight = desiredMenuHeight < availableMenuHeight
            ? desiredMenuHeight
            : availableMenuHeight;
        final menuTop = placeBelow
            ? below
            : (aboveBoundary - menuHeight).clamp(12.0, size.height).toDouble();

        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onDismiss,
                child: Container(color: Colors.black.withOpacity(0.28)),
              ),
            ),
            if (showQuick)
              Positioned(
                top: quickTop,
                left: quickLeft,
                width: quickWidth,
                child: Material(
                  color: Palette.secondary,
                  elevation: 12,
                  shadowColor: Colors.black.withOpacity(.22),
                  borderRadius: BorderRadius.circular(28),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    child: Row(
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final emoji in quickReactions.take(8))
                                  InkWell(
                                    borderRadius: BorderRadius.circular(22),
                                    onTap: () => onQuickReact!(emoji),
                                    child: Padding(
                                      padding: const EdgeInsets.all(7),
                                      child: Text(emoji, style: const TextStyle(fontSize: 25)),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        if (onMoreReactions != null)
                          IconButton(
                            tooltip: 'More reactions',
                            visualDensity: VisualDensity.compact,
                            onPressed: onMoreReactions,
                            icon: const Icon(Icons.add, color: Palette.accentText),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            Positioned(
              top: menuTop,
              left: menuLeft,
              width: menuWidth,
              child: Material(
                color: Palette.secondary,
                elevation: 14,
                borderRadius: BorderRadius.circular(14),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: menuHeight),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (showGroupReaders && onViewReaders != null)
                          ListTile(
                            leading: const Icon(Icons.done_all, color: Color(0xFF4DA3FF)),
                            title: const Text('Read by'),
                            trailing: Text(readByCount.toString()),
                            onTap: onViewReaders,
                          ),
                        ListTile(
                          leading: const Icon(Icons.reply),
                          trailing: const Text('Reply'),
                          leadingAndTrailingTextStyle: textStyle,
                          onTap: onReply,
                        ),
                        if (showCopy)
                          ListTile(
                            leading: const Icon(Icons.copy),
                            trailing: const Text('Copy'),
                            leadingAndTrailingTextStyle: textStyle,
                            onTap: onCopy,
                          ),
                        ListTile(
                          leading: const Icon(FontAwesomeIcons.share),
                          trailing: const Text('Forward'),
                          leadingAndTrailingTextStyle: textStyle,
                          onTap: onForward,
                        ),
                        ListTile(
                          leading: const Icon(Icons.push_pin_outlined),
                          trailing: pinned ? const Text('Unpin') : const Text('Pin'),
                          leadingAndTrailingTextStyle: textStyle,
                          onTap: onPin,
                        ),
                        if (isSentByMe)
                          ListTile(
                            leading: const Icon(Icons.edit),
                            trailing: const Text('Edit'),
                            leadingAndTrailingTextStyle: textStyle,
                            onTap: onEdit,
                          ),
                        ListTile(
                          leading: const Icon(Icons.delete),
                          trailing: const Text('Delete'),
                          leadingAndTrailingTextStyle: textStyle,
                          onTap: onDelete,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
