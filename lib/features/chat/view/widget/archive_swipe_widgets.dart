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

/// The Archive folder itself can be swiped away without changing server state.
/// Pulling down from the top of the main list reveals it again.
class ArchiveFolderTile extends StatefulWidget {
  const ArchiveFolderTile({
    super.key,
    required this.chatCount,
    required this.unreadCount,
    required this.onTap,
    required this.onHide,
  });

  final int chatCount;
  final int unreadCount;
  final VoidCallback onTap;
  final VoidCallback onHide;

  @override
  State<ArchiveFolderTile> createState() => _ArchiveFolderTileState();
}

class _ArchiveFolderTileState extends State<ArchiveFolderTile> {
  static const double _actionWidth = 94;
  double _offset = 0;

  void _updateDrag(DragUpdateDetails details) {
    setState(() {
      _offset = (_offset + details.delta.dx).clamp(-_actionWidth, 0).toDouble();
    });
  }

  void _finishDrag(DragEndDetails details) {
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
    return ClipRect(
      child: SizedBox(
        height: 76,
        width: double.infinity,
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
                          Icon(Icons.visibility_off_outlined,
                              color: Palette.primaryText, size: 21),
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
              transform: Matrix4.translationValues(_offset, 0, 0),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onTap,
                onHorizontalDragUpdate: _updateDrag,
                onHorizontalDragEnd: _finishDrag,
                onHorizontalDragCancel: () {
                  if (mounted) setState(() => _offset = 0);
                },
                child: Container(
                  height: 76,
                  color: Palette.secondary,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: Palette.accent.withOpacity(.14),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.archive_outlined,
                          color: Palette.accent,
                          size: 27,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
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
                          constraints: const BoxConstraints(minWidth: 24),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 4),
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
                        const Icon(Icons.chevron_right_rounded,
                            color: Palette.accentText, size: 22),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
