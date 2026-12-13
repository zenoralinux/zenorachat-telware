import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

class FloatingMenuOverlay extends StatelessWidget {
  final Rect targetRect;
  final VoidCallback onDismiss;
  final VoidCallback onReply;
  final VoidCallback onCopy;
  final VoidCallback onForward;
  final VoidCallback onPin;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final bool isSentByMe;
  final bool pinned;
  final bool showGroupReaders;
  final int readByCount;
  final VoidCallback? onViewReaders;
  final List<String> quickReactions;
  final ValueChanged<String>? onQuickReact;
  final VoidCallback? onMoreReactions;

  const FloatingMenuOverlay({
    super.key,
    required this.targetRect,
    required this.onDismiss,
    required this.onReply,
    required this.onCopy,
    required this.onForward,
    required this.onPin,
    required this.onEdit,
    required this.onDelete,
    required this.isSentByMe,
    required this.pinned,
    this.showGroupReaders = false,
    this.readByCount = 0,
    this.onViewReaders,
    this.quickReactions = const <String>[],
    this.onQuickReact,
    this.onMoreReactions,
  });

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final screenSize = media.size;
    final safeTop = media.padding.top + 8.0;
    final safeBottom = media.padding.bottom + 8.0;
    final availableHeight =
        math.max(220.0, screenSize.height - safeTop - safeBottom);

    final visibleReactions = quickReactions.take(6).toList(growable: false);
    final hasReactionCapsule =
        visibleReactions.isNotEmpty && onQuickReact != null;
    const capsuleHeight = 48.0;
    const capsuleGap = 8.0;

    final actionCount = 5 +
        (isSentByMe ? 1 : 0) +
        (showGroupReaders && onViewReaders != null ? 1 : 0);
    final naturalMenuHeight = actionCount * 49.0 + 8.0;
    final menuHeight = math.min(naturalMenuHeight, availableHeight * 0.58);
    final groupHeight = menuHeight +
        (hasReactionCapsule ? capsuleHeight + capsuleGap : 0.0);

    // Keep the selected bubble visible: place the complete capsule + menu
    // above it when there is room, otherwise open below and clamp to safe area.
    final roomForGroupAbove = targetRect.top >= safeTop + groupHeight + capsuleGap;
    final rawGroupTop = roomForGroupAbove
        ? targetRect.top - groupHeight - capsuleGap
        : targetRect.bottom + capsuleGap;
    final latestAllowedTop =
        math.max(safeTop, screenSize.height - safeBottom - groupHeight);
    final groupTop = rawGroupTop.clamp(safeTop, latestAllowedTop).toDouble();
    final menuTop =
        groupTop + (hasReactionCapsule ? capsuleHeight + capsuleGap : 0.0);

    final menuWidth = math.min(292.0, screenSize.width - 20.0);
    final menuMaxLeft = math.max(10.0, screenSize.width - menuWidth - 10.0);
    final rawMenuLeft =
        isSentByMe ? targetRect.right - menuWidth : targetRect.left;
    final menuLeft = rawMenuLeft.clamp(10.0, menuMaxLeft).toDouble();

    final capsuleWidth = math.min(
      screenSize.width - 20.0,
      visibleReactions.length * 40.0 + (onMoreReactions != null ? 48.0 : 12.0),
    );
    final capsuleMaxLeft = math.max(10.0, screenSize.width - capsuleWidth - 10.0);
    final capsuleLeft =
        (targetRect.center.dx - capsuleWidth / 2)
            .clamp(10.0, capsuleMaxLeft)
            .toDouble();

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onDismiss,
            child: Container(color: Colors.black.withOpacity(0.28)),
          ),
        ),

        // Independent reaction capsule: visually separate from the action
        // menu, anchored to the selected message just like Telegram.
        if (hasReactionCapsule)
          Positioned(
            top: groupTop,
            left: capsuleLeft,
            width: capsuleWidth,
            height: capsuleHeight,
            child: Material(
              color: Palette.secondary,
              elevation: 12,
              shadowColor: Colors.black.withOpacity(0.24),
              borderRadius: BorderRadius.circular(26),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        physics: const BouncingScrollPhysics(),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final emoji in visibleReactions)
                              SizedBox(
                                width: 39,
                                height: 40,
                                child: Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(20),
                                    onTap: () => onQuickReact!(emoji),
                                    child: Center(
                                      child: Text(
                                        emoji,
                                        style: const TextStyle(fontSize: 25),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (onMoreReactions != null)
                      SizedBox(
                        width: 36,
                        height: 36,
                        child: Material(
                          color: Palette.trinary,
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: onMoreReactions,
                            child: const Icon(
                              Icons.add_rounded,
                              size: 22,
                              color: Palette.accentText,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),

        // Context actions remain a separate surface from the reaction capsule.
        Positioned(
          top: menuTop,
          left: menuLeft,
          width: menuWidth,
          child: Material(
            color: Palette.secondary,
            elevation: 14,
            shadowColor: Colors.black.withOpacity(0.25),
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: menuHeight),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (showGroupReaders && onViewReaders != null)
                      _action(
                        icon: Icons.done_all,
                        title: 'Read by',
                        trailing: readByCount.toString(),
                        onTap: onViewReaders!,
                        iconColor: const Color(0xFF4DA3FF),
                      ),
                    _action(
                      icon: Icons.reply_rounded,
                      title: 'Reply',
                      onTap: onReply,
                    ),
                    _action(
                      icon: Icons.copy_rounded,
                      title: 'Copy',
                      onTap: onCopy,
                    ),
                    _action(
                      icon: FontAwesomeIcons.share,
                      title: 'Forward',
                      onTap: onForward,
                    ),
                    _action(
                      icon: Icons.push_pin_outlined,
                      title: pinned ? 'Unpin' : 'Pin',
                      onTap: onPin,
                    ),
                    if (isSentByMe)
                      _action(
                        icon: Icons.edit_outlined,
                        title: 'Edit',
                        onTap: onEdit,
                      ),
                    _action(
                      icon: Icons.delete_outline_rounded,
                      title: 'Delete',
                      onTap: onDelete,
                      destructive: true,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _action({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
    String? trailing,
    Color? iconColor,
    bool destructive = false,
  }) {
    final color = destructive ? const Color(0xFFE45B62) : Palette.primaryText;
    return SizedBox(
      height: 49,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Icon(icon, size: 19, color: iconColor ?? color),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: color,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (trailing != null)
                Text(
                  trailing,
                  style: const TextStyle(
                    color: Palette.accentText,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
