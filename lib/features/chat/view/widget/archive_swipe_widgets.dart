import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/chat/view/widget/unread_count_badge.dart';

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

  bool _canStartSwipe(PointerDownEvent _) =>
      widget.enabled && !_committing;

  bool get _isRtl => Directionality.of(context) == TextDirection.rtl;

  // Keep the action offset logical (negative means "revealed") and mirror
  // only the physical translation. This makes Restore/Archive direction-aware.
  double get _physicalOffset => _offset * (_isRtl ? -1 : 1);

  void _cancelDrag() {
    if (mounted && !_committing) {
      setState(() => _offset = 0);
    }
  }

  void _updateDrag(DragUpdateDetails details) {
    if (!widget.enabled || _committing) return;
    final logicalDelta = details.delta.dx * (_isRtl ? -1 : 1);
    setState(() {
      _offset =
          (_offset + logicalDelta).clamp(-_actionWidth, 0).toDouble();
    });
  }

  void _finishDrag(DragEndDetails details) {
    if (!widget.enabled || _committing) return;
    final velocity =
        (details.primaryVelocity ?? 0) * (_isRtl ? -1 : 1);
    final shouldCommit = widget.isArchived
        ? _offset <= -_actionWidth * .72 ||
            (_offset <= -_actionWidth * .55 && velocity < -1100)
        : _offset <= -_actionWidth * .82 || velocity < -850;
    if (shouldCommit) {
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
    final isRtl = _isRtl;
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
                    alignment:
                        isRtl ? Alignment.centerLeft : Alignment.centerRight,
                    child: SizedBox(
                      width: _actionWidth,
                      child: Material(
                        color: ZenoraThemeColors.of(context).primaryAccent,
                        child: InkWell(
                          onTap: _commit,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(icon, color: Colors.white, size: 23),
                              const SizedBox(height: 3),
                              Text(
                                label,
                                style: TextStyle(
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
                  transform:
                      Matrix4.translationValues(_physicalOffset, 0, 0),
                  child: RawGestureDetector(
                    behavior: HitTestBehavior.opaque,
                    gestures: <Type, GestureRecognizerFactory>{
                      _ArchiveRowHorizontalDragGestureRecognizer:
                          GestureRecognizerFactoryWithHandlers<
                              _ArchiveRowHorizontalDragGestureRecognizer>(
                        () => _ArchiveRowHorizontalDragGestureRecognizer(
                          shouldAcceptPointer: _canStartSwipe,
                          isRtl: isRtl,
                        ),
                        (recognizer) {
                          recognizer
                            ..onUpdate = _updateDrag
                            ..onEnd = _finishDrag
                            ..onCancel = _cancelDrag;
                        },
                      ),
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

/// The row owns only the swipe that reveals its Archive/Restore action.
///
/// A backward drag is rejected as soon as its horizontal intent is clear, so
/// the route-level back recognizer can win from anywhere on the row. This is
/// direction-aware: Restore is leftward in LTR and rightward in RTL.
class _ArchiveRowHorizontalDragGestureRecognizer
    extends HorizontalDragGestureRecognizer {
  _ArchiveRowHorizontalDragGestureRecognizer({
    required this.shouldAcceptPointer,
    required this.isRtl,
  });

  final bool Function(PointerDownEvent event) shouldAcceptPointer;
  final bool isRtl;
  final Map<int, Offset> _pointerDownPositions = <int, Offset>{};

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (!shouldAcceptPointer(event)) return;
    _pointerDownPositions[event.pointer] = event.position;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) {
      final start = _pointerDownPositions[event.pointer];
      if (start != null) {
        final delta = event.position - start;
        const horizontalTouchSlop = 18.0;
        final isHorizontal =
            delta.dx.abs() >= horizontalTouchSlop &&
            delta.dx.abs() > delta.dy.abs();
        final isBackDirection = isRtl ? delta.dx < 0 : delta.dx > 0;
        if (isHorizontal && isBackDirection) {
          _pointerDownPositions.remove(event.pointer);
          resolvePointer(event.pointer, GestureDisposition.rejected);
          return;
        }
      }
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _pointerDownPositions.remove(event.pointer);
    }

    super.handleEvent(event);
  }
}

/// Telegram-style archive folder row, integrated into the chat-list surface.
class ArchiveFolderTile extends StatefulWidget {
  const ArchiveFolderTile({
    super.key,
    required this.chatCount,
    required this.unreadCount,
    required this.previewText,
    required this.onTap,
    required this.onHide,
  });

  final int chatCount;
  final int unreadCount;
  final String previewText;
  final VoidCallback onTap;
  final VoidCallback onHide;

  @override
  State<ArchiveFolderTile> createState() => _ArchiveFolderTileState();
}

class _ArchiveFolderTileState extends State<ArchiveFolderTile> {
  static const Duration _slideDuration = Duration(milliseconds: 170);
  static const double _hideThreshold = 0.52;
  static const double _minimumFlingDistance = 0.34;

  double _logicalOffset = 0;
  double _availableWidth = 0;
  bool _isDragging = false;
  bool _isHiding = false;
  bool _thresholdFeedbackSent = false;

  bool get _isRtl => Directionality.of(context) == TextDirection.rtl;
  double get _directionSign => _isRtl ? -1 : 1;

  void _updateDrag(DragUpdateDetails details) {
    if (_isHiding) return;
    final width = _availableWidth > 0
        ? _availableWidth
        : MediaQuery.sizeOf(context).width;
    final next = (_logicalOffset + details.delta.dx * _directionSign)
        .clamp(-width, 0.0)
        .toDouble();
    if (!_thresholdFeedbackSent && next.abs() >= width * _hideThreshold) {
      _thresholdFeedbackSent = true;
      HapticFeedback.selectionClick();
    }
    setState(() {
      _isDragging = true;
      _logicalOffset = next;
    });
  }

  void _finishDrag(DragEndDetails details) {
    if (_isHiding) return;
    final logicalVelocity = (details.primaryVelocity ?? 0) * _directionSign;
    final width = _availableWidth > 0
        ? _availableWidth
        : MediaQuery.sizeOf(context).width;
    final reachedDistance = _logicalOffset.abs() >= width * _hideThreshold;
    final deliberateFling = _logicalOffset.abs() >=
            width * _minimumFlingDistance &&
        logicalVelocity < -1250;
    if (reachedDistance || deliberateFling) {
      _hideFolder();
      return;
    }
    setState(() {
      _isDragging = false;
      _logicalOffset = 0;
      _thresholdFeedbackSent = false;
    });
  }

  Future<void> _hideFolder() async {
    if (_isHiding) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _isDragging = false;
      _isHiding = true;
      _logicalOffset = -_availableWidth;
    });
    await Future<void>.delayed(_slideDuration);
    if (mounted) widget.onHide();
  }

  void _cancelDrag() {
    if (!mounted || _isHiding) return;
    setState(() {
      _isDragging = false;
      _logicalOffset = 0;
      _thresholdFeedbackSent = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final unread = widget.unreadCount;
    final directionSign = _directionSign;

    return LayoutBuilder(
      builder: (context, constraints) {
        _availableWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        return ClipRect(
          child: SizedBox(
            height: 73,
            width: double.infinity,
            child: Stack(
              children: [
                Positioned.fill(
                  child: Container(
                    color: ZenoraThemeColors.of(context).divider.withOpacity(0.24),
                    alignment: _isRtl
                        ? Alignment.centerLeft
                        : Alignment.centerRight,
                    padding: const EdgeInsetsDirectional.only(
                      start: 22,
                      end: 22,
                    ),
                    child: Icon(
                      Icons.visibility_off_outlined,
                      color: ZenoraThemeColors.of(context).secondaryText,
                      size: 22,
                    ),
                  ),
                ),
                AnimatedContainer(
                  duration: _isDragging ? Duration.zero : _slideDuration,
                  curve: Curves.easeOutCubic,
                  width: double.infinity,
                  transform: Matrix4.translationValues(
                    _logicalOffset * directionSign,
                    0,
                    0,
                  ),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragUpdate: _updateDrag,
                    onHorizontalDragEnd: _finishDrag,
                    onHorizontalDragCancel: _cancelDrag,
                    child: Material(
                      color: ZenoraThemeColors.of(context).surface,
                      child: InkWell(
                        onTap: _isHiding ? null : widget.onTap,
                        child: Semantics(
                          label: 'Archived Chats, ${widget.chatCount} chats',
                          button: true,
                          child: Column(
                            children: [
                              Expanded(
                                child: Row(
                                  children: [
                                    const Padding(
                                      padding:
                                          EdgeInsetsDirectional.only(
                                        start: 12,
                                        end: 12,
                                        top: 8,
                                        bottom: 8,
                                      ),
                                      child: _ArchiveFolderAvatar(),
                                    ),
                                    Expanded(
                                      child: Padding(
                                        padding:
                                            const EdgeInsetsDirectional.only(
                                          end: 14,
                                        ),
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Archived Chats',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: ZenoraThemeColors.of(context).primaryText,
                                                fontSize: 16,
                                                fontWeight: FontWeight.w500,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    widget.previewText,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: ZenoraThemeColors.of(context).secondaryText,
                                                      fontSize: 14,
                                                    ),
                                                  ),
                                                ),
                                                if (unread > 0)
                                                  UnreadCountBadge(
                                                    count: unread,
                                                    isMuted: true,
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Divider(
                                height: 1,
                                thickness: 0.6,
                                indent: 80,
                                color: ZenoraThemeColors.of(context).divider,
                              ),
                            ],
                          ),
                        ),
                      ),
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

class _ArchiveFolderAvatar extends StatelessWidget {
  const _ArchiveFolderAvatar();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: ZenoraThemeColors.of(context).primaryAccent.withOpacity(0.16),
      ),
      child: CustomPaint(
        painter: _ArchiveFolderGlyphPainter(ZenoraThemeColors.of(context).primaryAccent),
      ),
    );
  }
}

class _ArchiveFolderGlyphPainter extends CustomPainter {
  const _ArchiveFolderGlyphPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final tray = RRect.fromRectAndRadius(
      Rect.fromLTWH(15, 25, 26, 17),
      const Radius.circular(3),
    );
    canvas.drawRRect(tray, paint);
    canvas.drawLine(const Offset(13, 24), const Offset(43, 24), paint);
    canvas.drawLine(const Offset(18, 19), const Offset(38, 19), paint);

    final arrow = Path()
      ..moveTo(28, 8)
      ..lineTo(28, 31)
      ..moveTo(22, 25)
      ..lineTo(28, 31)
      ..lineTo(34, 25);
    canvas.drawPath(arrow, paint);
  }

  @override
  bool shouldRepaint(covariant _ArchiveFolderGlyphPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Pull-to-reveal strip shown while the chat list is pulled down at its top.
/// Its geometry follows the finger; the parent animates only on release.
class ArchivePullRevealBanner extends StatelessWidget {
  const ArchivePullRevealBanner({
    super.key,
    required this.height,
  });

  static const double maxHeight = 72;

  final double height;

  @override
  Widget build(BuildContext context) {
    final visibleHeight = height.clamp(0.0, maxHeight).toDouble();
    final railVisible = visibleHeight >= 28;

    return ClipRect(
      child: SizedBox(
        key: const ValueKey<String>('archive-pull-reveal-banner'),
        height: visibleHeight,
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Color(0xFF788DD5),
          ),
          child: Stack(
            children: [
              if (railVisible)
                Positioned(
                  left: 28,
                  top: 8,
                  bottom: 8,
                  child: SizedBox(
                    width: 20,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.28),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.arrow_upward_rounded,
                            color: Color(0xFF788DD5),
                            size: 14,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (visibleHeight >= 48)
                const Positioned.fill(
                  child: Center(
                    child: Text(
                      'Release for archive',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

