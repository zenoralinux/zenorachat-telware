import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

class FloatingMenuOverlay extends StatefulWidget {
  final VoidCallback onDismiss;
  final VoidCallback onReply;
  final VoidCallback onCopy;
  final VoidCallback? onSaveGif;
  final VoidCallback onForward;
  final VoidCallback onPin;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final bool showDelete;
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
    this.onSaveGif,
    required this.onForward,
    required this.onPin,
    required this.onEdit,
    required this.onDelete,
    this.showDelete = true,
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

  @override
  State<FloatingMenuOverlay> createState() => _FloatingMenuOverlayState();
}

class _FloatingMenuOverlayState extends State<FloatingMenuOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _progress;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 205),
      reverseDuration: const Duration(milliseconds: 155),
    );
    _progress = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _invoke(VoidCallback action) async {
    if (_closing) return;
    _closing = true;
    await _controller.reverse();
    if (!mounted) return;
    action();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final anchor = widget.anchorRect ??
            Rect.fromCenter(
              center: Offset(size.width / 2, size.height / 2),
              width: 1,
              height: 1,
            );
        final mediaPadding = MediaQuery.paddingOf(context);
        final safeTop = (mediaPadding.top + 8.0)
            .clamp(8.0, math.max(8.0, size.height - 8))
            .toDouble();
        final safeBottom = (size.height - mediaPadding.bottom - 8.0)
            .clamp(safeTop, size.height)
            .toDouble();

        final showQuick = widget.quickReactions.isNotEmpty &&
            widget.onQuickReact != null;
        final capsuleHeight = showQuick ? 48.0 : 0.0;
        const capsuleMenuGap = 8.0;
        const messageGap = 10.0;

        final menuRows = 4 +
            (widget.onSaveGif != null ? 1 : 0) +
            (widget.showCopy ? 1 : 0) +
            (widget.isSentByMe ? 1 : 0) +
            (widget.showGroupReaders && widget.onViewReaders != null ? 1 : 0);
        final desiredMenuHeight =
            (menuRows * 48.0 + 14.0).clamp(190.0, 420.0).toDouble();
        final desiredGroupHeight =
            capsuleHeight + (showQuick ? capsuleMenuGap : 0) + desiredMenuHeight;

        final spaceAbove = math.max(0.0, anchor.top - safeTop - messageGap);
        final spaceBelow =
            math.max(0.0, safeBottom - anchor.bottom - messageGap);
        // Keep the capsule above the action panel in both placements. Move
        // the complete pair together when the message is close to an edge.
        final placeAbove = spaceAbove >= desiredGroupHeight ||
            spaceAbove >= spaceBelow;
        final availableSpace = placeAbove ? spaceAbove : spaceBelow;
        final menuRoom =
            availableSpace - capsuleHeight - (showQuick ? capsuleMenuGap : 0);
        final menuHeight = menuRoom >= desiredMenuHeight
            ? desiredMenuHeight
            : menuRoom.clamp(96.0, desiredMenuHeight).toDouble();
        final groupHeight =
            capsuleHeight + (showQuick ? capsuleMenuGap : 0) + menuHeight;

        final proposedTop = placeAbove
            ? anchor.top - messageGap - groupHeight
            : anchor.bottom + messageGap;
        final maxTop = math.max(safeTop, safeBottom - groupHeight);
        final groupTop = proposedTop.clamp(safeTop, maxTop).toDouble();

        final menuWidth =
            math.min(236.0, math.max(0.0, size.width - 24.0)).toDouble();
        final quickReactionCount = math.min(widget.quickReactions.length, 5);
        const quickHorizontalPadding = 14.0;
        const quickEmojiButtonWidth = 43.0;
        const quickMoreButtonWidth = 40.0;
        final desiredQuickWidth = quickHorizontalPadding +
            (quickReactionCount * quickEmojiButtonWidth) +
            (widget.onMoreReactions != null ? quickMoreButtonWidth : 0.0);
        final quickWidth = math
            .min(desiredQuickWidth, math.max(0.0, size.width - 24.0))
            .toDouble();
        final menuLeft = (anchor.center.dx - menuWidth / 2)
            .clamp(8.0, math.max(8.0, size.width - menuWidth - 8.0))
            .toDouble();
        final quickLeft = (anchor.center.dx - quickWidth / 2)
            .clamp(12.0, math.max(12.0, size.width - quickWidth - 12.0))
            .toDouble();
        final menuTop =
            groupTop + capsuleHeight + (showQuick ? capsuleMenuGap : 0);

        return AnimatedBuilder(
          animation: _progress,
          builder: (context, _) {
            final value = _progress.value;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _invoke(widget.onDismiss),
                    child: ColoredBox(
                      color: Colors.black.withOpacity(0.28 * value),
                    ),
                  ),
                ),
                if (showQuick)
                  Positioned(
                    top: groupTop,
                    left: quickLeft,
                    width: quickWidth,
                    height: capsuleHeight,
                    child: IgnorePointer(
                      ignoring: value < 0.98,
                      child: Opacity(
                        opacity: value,
                        child: Transform.translate(
                          offset: Offset(0, -5 * (1 - value)),
                          child: Transform.scale(
                            scale: 0.94 + (0.06 * value),
                            alignment: Alignment.bottomCenter,
                            child: Material(
                              key: const ValueKey<String>('quick-reaction-capsule'),
                              color: Palette.secondary,
                              elevation: 16,
                              shadowColor: Colors.black.withOpacity(.28),
                              borderRadius: BorderRadius.circular(26),
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 7),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: SingleChildScrollView(
                                        scrollDirection: Axis.horizontal,
                                        physics:
                                            const BouncingScrollPhysics(),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            for (final emoji
                                                in widget.quickReactions
                                                    .take(5))
                                              SizedBox(
                                                width: 43,
                                                height: 44,
                                                child: Material(
                                                  color: Colors.transparent,
                                                  child: InkWell(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            22),
                                                    onTap: () => unawaited(
                                                      _invoke(() => widget
                                                          .onQuickReact!(emoji)),
                                                    ),
                                                    child: Center(
                                                      child: Text(
                                                        emoji,
                                                        style: const TextStyle(
                                                          fontSize: 25,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    if (widget.onMoreReactions != null)
                                      SizedBox(
                                        width: 40,
                                        height: 44,
                                        child: IconButton(
                                          tooltip: 'More reactions',
                                          visualDensity:
                                              VisualDensity.compact,
                                          padding: EdgeInsets.zero,
                                          onPressed: () => unawaited(
                                            _invoke(
                                                widget.onMoreReactions!),
                                          ),
                                          icon: const Icon(
                                            Icons.add_circle_outline,
                                            size: 22,
                                            color: Palette.accentText,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  top: menuTop,
                  left: menuLeft,
                  width: menuWidth,
                  child: IgnorePointer(
                    ignoring: value < 0.98,
                    child: Opacity(
                      opacity: value,
                      child: Transform.translate(
                        offset: Offset(0, 7 * (1 - value)),
                        child: Transform.scale(
                          scale: 0.96 + (0.04 * value),
                          alignment: Alignment.topCenter,
                          child: Material(
                            color: Palette.secondary,
                            elevation: 18,
                            shadowColor: Colors.black.withOpacity(.30),
                            borderRadius: BorderRadius.circular(16),
                            clipBehavior: Clip.antiAlias,
                            child: ConstrainedBox(
                              constraints:
                                  BoxConstraints(maxHeight: menuHeight),
                              child: SingleChildScrollView(
                                physics: const BouncingScrollPhysics(),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (widget.showGroupReaders &&
                                        widget.onViewReaders != null)
                                      ListTile(
                                        dense: true,
                                        minVerticalPadding: 1,
                                        leading: const Icon(
                                          Icons.done_all,
                                          color: Color(0xFF4DA3FF),
                                        ),
                                        title: const Text('Read by'),
                                        trailing: Text(
                                            widget.readByCount.toString()),
                                        onTap: () => unawaited(
                                          _invoke(widget.onViewReaders!),
                                        ),
                                      ),
                                    ListTile(
                                      dense: true,
                                      minVerticalPadding: 1,
                                      leading: const Icon(Icons.reply),
                                      title: const Text('Reply'),
                                      onTap: () =>
                                          unawaited(_invoke(widget.onReply)),
                                    ),
                                    if (widget.showCopy)
                                      ListTile(
                                        dense: true,
                                        minVerticalPadding: 1,
                                        leading: const Icon(Icons.copy),
                                        title: const Text('Copy'),
                                        onTap: () =>
                                            unawaited(_invoke(widget.onCopy)),
                                      ),
                                    ListTile(
                                      dense: true,
                                      minVerticalPadding: 1,
                                      leading: const Icon(
                                          FontAwesomeIcons.share),
                                      title: const Text('Forward'),
                                      onTap: () => unawaited(
                                          _invoke(widget.onForward)),
                                    ),
                                    if (widget.onSaveGif != null)
                                      ListTile(
                                        dense: true,
                                        minVerticalPadding: 1,
                                        leading: const Icon(Icons.gif_box_outlined),
                                        title: const Text('Save GIF'),
                                        onTap: () => unawaited(
                                          _invoke(widget.onSaveGif!),
                                        ),
                                      ),
                                    ListTile(
                                      dense: true,
                                      minVerticalPadding: 1,
                                      leading: const Icon(
                                          Icons.push_pin_outlined),
                                      title: Text(
                                          widget.pinned ? 'Unpin' : 'Pin'),
                                      onTap: () =>
                                          unawaited(_invoke(widget.onPin)),
                                    ),
                                    if (widget.isSentByMe)
                                      ListTile(
                                        dense: true,
                                        minVerticalPadding: 1,
                                        leading: const Icon(Icons.edit),
                                        title: const Text('Edit'),
                                        onTap: () =>
                                            unawaited(_invoke(widget.onEdit)),
                                      ),
                                    if (widget.showDelete)
                                      ListTile(
                                        dense: true,
                                        minVerticalPadding: 1,
                                        leading: const Icon(Icons.delete),
                                        title: const Text('Delete'),
                                        onTap: () => unawaited(
                                            _invoke(widget.onDelete)),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
