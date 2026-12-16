import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

/// Telegram-style swipe action used by existing chat rows. The child keeps its
/// original widget tree; only the row's horizontal position is animated.
class ChatArchiveSwipeAction extends StatefulWidget {
  const ChatArchiveSwipeAction({
    super.key,
    required this.child,
    required this.isArchived,
    required this.onAction,
    this.enabled = true,
  });

  final Widget child;
  final bool isArchived;
  final bool enabled;
  final Future<void> Function() onAction;

  @override
  State<ChatArchiveSwipeAction> createState() => _ChatArchiveSwipeActionState();
}

class _ChatArchiveSwipeActionState extends State<ChatArchiveSwipeAction> {
  static const double _actionWidth = 108;
  static const Duration _snapDuration = Duration(milliseconds: 190);

  double _offset = 0;
  bool _committing = false;
  double _availableWidth = 0;

  void _updateDrag(DragUpdateDetails details) {
    if (!widget.enabled || _committing) return;
    setState(() {
      _offset = (_offset + details.delta.dx).clamp(-_actionWidth, 0).toDouble();
    });
  }

  void _finishDrag(DragEndDetails details) {
    if (!widget.enabled || _committing) return;
    final velocity = details.primaryVelocity ?? 0;
    if (_offset <= -_actionWidth * .82 || velocity < -850) {
      _commit();
      return;
    }
    setState(() {
      _offset = _offset <= -_actionWidth * .42 ? -_actionWidth : 0;
    });
  }

  Future<void> _commit() async {
    if (!widget.enabled || _committing) return;
    setState(() {
      _committing = true;
      _offset = -(_availableWidth > 0 ? _availableWidth : _actionWidth * 3);
    });
    HapticFeedback.mediumImpact();
    try {
      await widget.onAction();
      // A successful server refresh removes this row from the current folder.
      // If it remains mounted, reset rather than leave stale content off-screen.
      if (mounted) {
        setState(() {
          _committing = false;
          _offset = 0;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _committing = false;
          _offset = 0;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.isArchived ? 'Restore' : 'Archive';
    final icon = widget.isArchived
        ? Icons.unarchive_outlined
        : Icons.archive_outlined;

    return LayoutBuilder(
      builder: (context, constraints) {
        _availableWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;

        return ClipRect(
          child: SizedBox(
            width: double.infinity,
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                Positioned.fill(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: SizedBox(
                      width: _actionWidth,
                      child: Material(
                        color: Palette.accent,
                        child: InkWell(
                          onTap: _commit,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(icon, color: Colors.white, size: 23),
                              const SizedBox(height: 3),
                              Text(
                                label,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                AnimatedContainer(
                  duration: _snapDuration,
                  curve: Curves.easeOutCubic,
                  width: double.infinity,
                  transform: Matrix4.translationValues(_offset, 0, 0),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: _updateDrag,
                    onHorizontalDragEnd: _finishDrag,
                    onHorizontalDragCancel: () {
                      if (mounted && !_committing) {
                        setState(() => _offset = 0);
                      }
                    },
                    child: SizedBox(
                      width: double.infinity,
                      child: widget.child,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Telegram-style archive avatar. The 56dp diameter matches chat-row avatars.
class ArchiveFolderAvatar extends StatelessWidget {
  const ArchiveFolderAvatar({super.key});

  static const double diameter = 56;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: diameter,
      height: diameter,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Palette.accent.withOpacity(.16),
          shape: BoxShape.circle,
        ),
        child: CustomPaint(
          size: const Size.square(diameter),
          painter: _ArchiveAvatarPainter(Palette.accent),
        ),
      ),
    );
  }
}

class _ArchiveAvatarPainter extends CustomPainter {
  const _ArchiveAvatarPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / ArchiveFolderAvatar.diameter;
    final center = Offset(size.width / 2, size.height / 2);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2 * scale
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Archive tray and its lid.
    final tray = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        center.dx - 12 * scale,
        center.dy - 2 * scale,
        24 * scale,
        15 * scale,
      ),
      Radius.circular(3 * scale),
    );
    canvas.drawRRect(tray, stroke);
    canvas.drawLine(
      Offset(center.dx - 12 * scale, center.dy + 2 * scale),
      Offset(center.dx + 12 * scale, center.dy + 2 * scale),
      stroke,
    );
    canvas.drawLine(
      Offset(center.dx - 4 * scale, center.dy + 2 * scale),
      Offset(center.dx + 4 * scale, center.dy + 2 * scale),
      stroke,
    );

    // The opposing arrows are the distinctive archive-folder mark used by
    // Telegram, rather than a generic Material archive glyph.
    canvas.drawLine(
      Offset(center.dx - 7 * scale, center.dy - 13 * scale),
      Offset(center.dx - 7 * scale, center.dy - 6 * scale),
      stroke,
    );
    canvas.drawLine(
      Offset(center.dx - 10 * scale, center.dy - 9 * scale),
      Offset(center.dx - 7 * scale, center.dy - 6 * scale),
      stroke,
    );
    canvas.drawLine(
      Offset(center.dx - 4 * scale, center.dy - 9 * scale),
      Offset(center.dx - 7 * scale, center.dy - 6 * scale),
      stroke,
    );

    canvas.drawLine(
      Offset(center.dx + 7 * scale, center.dy - 6 * scale),
      Offset(center.dx + 7 * scale, center.dy - 13 * scale),
      stroke,
    );
    canvas.drawLine(
      Offset(center.dx + 4 * scale, center.dy - 10 * scale),
      Offset(center.dx + 7 * scale, center.dy - 13 * scale),
      stroke,
    );
    canvas.drawLine(
      Offset(center.dx + 10 * scale, center.dy - 10 * scale),
      Offset(center.dx + 7 * scale, center.dy - 13 * scale),
      stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _ArchiveAvatarPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// The Archive folder itself can be swiped away without changing server state.
/// Its height collapses after Hide and expands when the pull gesture reveals it.
class ArchiveFolderTile extends StatefulWidget {
  const ArchiveFolderTile({
    super.key,
    required this.chatCount,
    required this.unreadCount,
    required this.onTap,
    required this.onHide,
    this.isHidden = false,
  });

  final int chatCount;
  final int unreadCount;
  final VoidCallback onTap;
  final VoidCallback onHide;
  final bool isHidden;

  @override
  State<ArchiveFolderTile> createState() => _ArchiveFolderTileState();
}

class _ArchiveFolderTileState extends State<ArchiveFolderTile> {
  static const double _actionWidth = 94;
  static const double _rowHeight = 72;
  double _offset = 0;

  @override
  void didUpdateWidget(covariant ArchiveFolderTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isHidden && widget.isHidden) {
      _offset = 0;
    }
  }

  void _updateDrag(DragUpdateDetails details) {
    if (widget.isHidden) return;
    setState(() {
      _offset = (_offset + details.delta.dx)
          .clamp(-_actionWidth, 0)
          .toDouble();
    });
  }

  void _finishDrag(DragEndDetails details) {
    if (widget.isHidden) return;
    final velocity = details.primaryVelocity ?? 0;
    if (_offset <= -_actionWidth * .72 || velocity < -750) {
      HapticFeedback.mediumImpact();
      widget.onHide();
      return;
    }
    setState(() {
      _offset = _offset <= -_actionWidth * .42 ? -_actionWidth : 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final unread = widget.unreadCount;
    return AnimatedSize(
      duration: const Duration(milliseconds: 230),
      curve: Curves.easeInOutCubic,
      alignment: Alignment.topCenter,
      child: SizedBox(
        width: double.infinity,
        height: widget.isHidden ? 0 : _rowHeight,
        child: ClipRect(
          child: IgnorePointer(
            ignoring: widget.isHidden,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 170),
              curve: Curves.easeOut,
              opacity: widget.isHidden ? 0 : 1,
              child: SizedBox(
                height: _rowHeight,
                child: ClipRect(
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: SizedBox(
                            width: _actionWidth,
                            child: Material(
                              color: Palette.quaternary,
                              child: InkWell(
                                onTap: widget.onHide,
                                child: const Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.visibility_off_outlined,
                                      color: Palette.primaryText,
                                      size: 21,
                                    ),
                                    SizedBox(height: 3),
                                    Text(
                                      'Hide',
                                      style: TextStyle(
                                        color: Palette.primaryText,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 190),
                        curve: Curves.easeOutCubic,
                        width: double.infinity,
                        height: _rowHeight,
                        transform: Matrix4.translationValues(_offset, 0, 0),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: widget.onTap,
                          onHorizontalDragUpdate: _updateDrag,
                          onHorizontalDragEnd: _finishDrag,
                          onHorizontalDragCancel: () {
                            if (mounted && !widget.isHidden) {
                              setState(() => _offset = 0);
                            }
                          },
                          child: Container(
                            height: _rowHeight,
                            color: Palette.secondary,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                const ArchiveFolderAvatar(),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Archived Chats',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Palette.primaryText,
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '${widget.chatCount} chats',
                                        style: const TextStyle(
                                          color: Palette.accentText,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (unread > 0)
                                  Container(
                                    constraints:
                                        const BoxConstraints(minWidth: 24),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Palette.accent,
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                    child: Text(
                                      unread > 99 ? '99+' : unread.toString(),
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  )
                                else
                                  const Icon(
                                    Icons.chevron_right_rounded,
                                    color: Palette.accentText,
                                    size: 22,
                                  ),
                              ],
                            ),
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
    );
  }
}
