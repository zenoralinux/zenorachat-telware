
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:intl/intl.dart' show DateFormat;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_overlay_avatar_loader.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_reaction_emoji_preview.dart';
class FloatingMenuOverlay extends StatefulWidget {
  final VoidCallback onDismiss;
  final VoidCallback onReply;
  final VoidCallback onCopy;
  final VoidCallback? onSaveGif;
  final VoidCallback? onSaveToSavedMessages;
  final VoidCallback? onSaveToGallery;
  final VoidCallback? onSaveToDownloads;
  final VoidCallback? onSaveMusic;
  final VoidCallback? onToggleFavoriteSticker;
  final VoidCallback? onViewProfile;
  final VoidCallback? onStartPrivateChat;
  final VoidCallback? onSelectMessage;
  final VoidCallback onForward;
  final VoidCallback onPin;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final bool showDelete;
  final bool showReply;
  final bool showForward;
  final bool showPin;
  final bool showEdit;
  final bool isSentByMe;
  final bool pinned;
  final bool? stickerFavorite;
  final bool showCopy;
  final bool showGroupReaders;
  final int readByCount;
  final Future<Map<String, dynamic>> Function()? onLoadReaders;
  final ZenoraOverlayAvatarLoader? onLoadReaderAvatar;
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
    this.onSaveToSavedMessages,
    this.onSaveToGallery,
    this.onSaveToDownloads,
    this.onSaveMusic,
    this.onToggleFavoriteSticker,
    this.onViewProfile,
    this.onStartPrivateChat,
    this.onSelectMessage,
    required this.onForward,
    required this.onPin,
    required this.onEdit,
    required this.onDelete,
    this.showDelete = true,
    this.showReply = true,
    this.showForward = true,
    this.showPin = true,
    this.showEdit = true,
    required this.isSentByMe,
    required this.pinned,
    this.stickerFavorite,
    this.showCopy = true,
    this.showGroupReaders = false,
    this.readByCount = 0,
    this.onLoadReaders,
    this.onLoadReaderAvatar,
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
  bool _showingReaders = false;
  bool _readersLoading = false;
  String? _readersError;
  Map<String, dynamic>? _readerPayload;
  int _readerRequestGeneration = 0;
  final Map<String, Future<Uint8List?>> _readerAvatarFutures =
      <String, Future<Uint8List?>>{};


  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 235),
      reverseDuration: const Duration(milliseconds: 165),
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

  double _measureMenuWidth(BuildContext context, List<String> labels) {
    final style = Theme.of(context).textTheme.bodyMedium ??
        TextStyle(fontSize: 14, fontWeight: FontWeight.w500);
    final direction = Directionality.of(context);
    var widest = 0.0;
    for (final label in labels) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: direction,
        maxLines: 1,
      )..layout();
      if (painter.width > widest) widest = painter.width;
    }
    return (widest + 22 + 10 + 26 + 18)
        .clamp(194.0, 252.0)
        .toDouble();
  }

  Widget _actionTile({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
    Color? foreground,
    Widget? trailing,
    bool closeOnTap = true,
  }) {
    final color = foreground ?? ZenoraThemeColors.of(context).primaryText;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: closeOnTap ? () => unawaited(_invoke(onTap)) : onTap,
        child: SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: Icon(icon, size: 19, color: color),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      height: 1,
                    ),
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 8),
                  trailing,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionDivider() => Container(
        height: 1,
        margin: const EdgeInsets.symmetric(horizontal: 12),
        color: ZenoraThemeColors.of(context).primaryText.withOpacity(.09),
      );

  Future<void> _enterReaders() async {
    final loader = widget.onLoadReaders;
    if (_showingReaders || _closing || loader == null) return;
    final generation = ++_readerRequestGeneration;
    setState(() {
      _showingReaders = true;
      _readersLoading = true;
      _readersError = null;
      _readerPayload = null;
      _readerAvatarFutures.clear();
    });
    try {
      final result = await loader();
      if (!mounted || generation != _readerRequestGeneration) return;
      setState(() {
        _readerPayload = result;
        _readersLoading = false;
        _readersError = null;
      });
    } catch (error) {
      if (!mounted || generation != _readerRequestGeneration) return;
      setState(() {
        _readersLoading = false;
        _readersError = error.toString();
      });
    }
  }

  Future<void> _retryReaders() async {
    if (_readersLoading || widget.onLoadReaders == null) return;
    final generation = ++_readerRequestGeneration;
    setState(() {
      _readersLoading = true;
      _readersError = null;
    });
    try {
      final result = await widget.onLoadReaders!();
      if (!mounted || generation != _readerRequestGeneration) return;
      setState(() {
        _readerPayload = result;
        _readersLoading = false;
        _readersError = null;
      });
    } catch (error) {
      if (!mounted || generation != _readerRequestGeneration) return;
      setState(() {
        _readersLoading = false;
        _readersError = error.toString();
      });
    }
  }

  void _leaveReaders() {
    _readerRequestGeneration++;
    setState(() {
      _showingReaders = false;
      _readersLoading = false;
      _readersError = null;
      _readerPayload = null;
      _readerAvatarFutures.clear();
    });
  }

  int _asReaderInt(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse((value ?? '').toString()) ?? 0;
  }

  int _readerCount() => math.max(
        widget.readByCount,
        _asReaderInt(_readerPayload?['reader_count']),
      );

  List<Map<String, dynamic>> _readerRows() {
    final raw = _readerPayload?['readers'];
    if (raw is! List) return <Map<String, dynamic>>[];
    return raw
        .whereType<Map>()
        .map((row) => row.map(
              (key, value) => MapEntry(key.toString(), value),
            ))
        .toList(growable: false);
  }

  String _readerTime(dynamic rawValue) {
    final unix = _asReaderInt(rawValue);
    if (unix <= 0) return 'Read';
    final date = DateTime.fromMillisecondsSinceEpoch(unix * 1000).toLocal();
    final now = DateTime.now();
    if (date.year == now.year &&
        date.month == now.month &&
        date.day == now.day) {
      return 'Today at ' + DateFormat('h:mm a').format(date);
    }
    return DateFormat('MMM d, h:mm a').format(date);
  }

  Future<Uint8List?> _readerAvatar(String userId, String rawPath) {
    final id = userId.trim();
    final path = rawPath.trim();
    final cacheKey = '${id.isEmpty ? 'unknown' : id}|$path';
    return _readerAvatarFutures.putIfAbsent(cacheKey, () {
      final loader = widget.onLoadReaderAvatar;
      if (loader != null) {
        return loader(
          userId: id,
          avatarSource: path,
          isReactionThumbnail: false,
        );
      }
      if (path.isEmpty) return Future<Uint8List?>.value(null);
      return ZenoraApiClient.instance.downloadAvatarBytes(path);
    });
  }

  Widget _readerSkeleton() {
    final color = ZenoraThemeColors.of(context).surfaceSecondary;
    return ListView.builder(
      key: const ValueKey<String>('readers-skeleton'),
      physics: const NeverScrollableScrollPhysics(),
      itemCount: 4,
      itemBuilder: (context, index) => SizedBox(
        height: 55,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              CircleAvatar(radius: 18, backgroundColor: color),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 110 + (index.isEven ? 28 : 0),
                      height: 9,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: 78,
                      height: 7,
                      decoration: BoxDecoration(
                        color: color.withOpacity(.7),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _readerBody() {
    if (_readersLoading) return _readerSkeleton();
    if (_readersError != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_outlined,
                color: ZenoraThemeColors.of(context).secondaryText),
            const SizedBox(height: 8),
            Text(
              'Could not load readers.',
              style: TextStyle(
                color: ZenoraThemeColors.of(context).primaryText,
              ),
            ),
            TextButton(
              onPressed: _retryReaders,
              child: const Text('Try again'),
            ),
          ],
        ),
      );
    }
    if (_readerPayload?['readers_available'] == false) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.groups_outlined,
                  color: ZenoraThemeColors.of(context).secondaryText,
                  size: 30),
              const SizedBox(height: 9),
              Text(
                'Read by ' + _readerCount().toString() + ' members',
                style: TextStyle(
                  color: ZenoraThemeColors.of(context).primaryText,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                'Individual reader details are available for groups with up to 100 members.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: ZenoraThemeColors.of(context).secondaryText,
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      );
    }
    final readers = _readerRows();
    if (readers.isEmpty) {
      return Center(
        child: Text(
          'No reader details are currently available.',
          style: TextStyle(
            color: ZenoraThemeColors.of(context).secondaryText,
            fontSize: 12,
          ),
        ),
      );
    }
    return ListView.separated(
      key: const ValueKey<String>('readers-list'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: readers.length,
      separatorBuilder: (_, __) => Divider(
        height: 1,
        indent: 58,
        color: ZenoraThemeColors.of(context).surfaceSecondary,
      ),
      itemBuilder: (context, index) {
        final user = readers[index];
        final display = (user['display_name'] ?? '').toString().trim();
        final username = (user['username'] ?? '').toString().trim();
        final name = display.isNotEmpty
            ? display
            : username.isNotEmpty
                ? username
                : 'ZenoraChat user';
        final userId =
            (user['user_id'] ?? user['id'] ?? '').toString().trim();
        final avatarFuture = _readerAvatar(
          userId,
          (user['avatar_path'] ?? '').toString(),
        );
        final reaction = (user['reaction_emoji'] ?? '').toString().trim();
        return SizedBox(
          height: 55,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                FutureBuilder<Uint8List?>(
                  future: avatarFuture,
                  builder: (context, snapshot) {
                    final bytes = snapshot.data;
                    return CircleAvatar(
                      radius: 18,
                      backgroundColor:
                          ZenoraThemeColors.of(context).surfaceSecondary,
                      backgroundImage:
                          bytes == null ? null : MemoryImage(bytes),
                      child: bytes == null
                          ? Text(
                              name.isNotEmpty
                                  ? name.characters.first.toUpperCase()
                                  : '?',
                              style: TextStyle(
                                color:
                                    ZenoraThemeColors.of(context).primaryText,
                                fontSize: 12,
                              ),
                            )
                          : null,
                    );
                  },
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ZenoraThemeColors.of(context).primaryText,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Icon(
                            Icons.favorite_border_rounded,
                            size: 12,
                            color: ZenoraThemeColors.of(context).secondaryText,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              _readerTime(user['read_at_unix']),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ZenoraThemeColors.of(context)
                                    .secondaryText,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (reaction.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(reaction, style: const TextStyle(fontSize: 20)),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _readerView(double height) {
    return SizedBox(
      key: const ValueKey<String>('reader-view'),
      height: height,
      child: Column(
        children: [
          SizedBox(
            height: 48,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 4, end: 12),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Back to actions',
                    visualDensity: VisualDensity.compact,
                    onPressed: _leaveReaders,
                    icon: Icon(
                      Icons.arrow_back_rounded,
                      size: 20,
                      color: ZenoraThemeColors.of(context).primaryText,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      'Read by',
                      style: TextStyle(
                        color: ZenoraThemeColors.of(context).primaryText,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    _readerCount().toString(),
                    style: TextStyle(
                      color: ZenoraThemeColors.of(context).secondaryText,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Divider(
            height: 1,
            color: ZenoraThemeColors.of(context).surfaceSecondary,
          ),
          Expanded(child: _readerBody()),
        ],
      ),
    );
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
        const capsuleHeight = 48.0;
        const capsuleMenuGap = 8.0;
        const anchorGap = 8.0;

        final menuLabels = <String>[
          if (widget.showGroupReaders && widget.onLoadReaders != null)
            'Read by ${widget.readByCount}',
          if (widget.onSelectMessage != null) 'Select message',
          if (widget.showReply) 'Reply',
          if (widget.showCopy) 'Copy',
          if (widget.onSaveToSavedMessages != null) 'Save to Saved Messages',
          if (widget.onSaveToGallery != null) 'Save to Gallery',
          if (widget.onSaveToDownloads != null) 'Save to Downloads',
          if (widget.onSaveMusic != null) 'Save Music',
          if (widget.onSaveGif != null) 'Save GIF',
          if (widget.showForward) 'Forward',
          if (widget.onToggleFavoriteSticker != null)
            widget.stickerFavorite == null
                ? 'Toggle Favorite'
                : widget.stickerFavorite!
                    ? 'Remove from Favorites'
                    : 'Add to Favorites',
          if (widget.onViewProfile != null) 'View Profile',
          if (widget.onStartPrivateChat != null) 'Start Private Chat',
          if (widget.showPin) widget.pinned ? 'Unpin' : 'Pin',
          if (widget.showEdit) 'Edit',
          if (widget.showDelete) 'Delete',
        ];
        final menuRows = menuLabels.length;
        final desiredMenuHeight =
            (menuRows * 44.0 + 12.0).clamp(96.0, 560.0).toDouble();
        final capsuleBlock = showQuick ? capsuleHeight + capsuleMenuGap : 0.0;
        final desiredGroupHeight = desiredMenuHeight + capsuleBlock;

        final spaceAbove = math.max(0.0, anchor.top - safeTop - anchorGap);
        final spaceBelow =
            math.max(0.0, safeBottom - anchor.bottom - anchorGap);
        final canFitBelow = spaceBelow >= desiredGroupHeight;
        final canFitAbove = spaceAbove >= desiredGroupHeight;
        final placeAbove = !canFitBelow &&
            (canFitAbove || spaceAbove >= spaceBelow);
        final availableSpace = placeAbove ? spaceAbove : spaceBelow;
        final availableMenuHeight =
            math.max(96.0, availableSpace - capsuleBlock);
        final menuHeight = math
            .min(desiredMenuHeight, availableMenuHeight)
            .clamp(96.0, desiredMenuHeight)
            .toDouble();
        final groupHeight = menuHeight + capsuleBlock;

        final proposedTop = placeAbove
            ? anchor.top - anchorGap - groupHeight
            : anchor.bottom + anchorGap;
        final maxTop = math.max(safeTop, safeBottom - groupHeight);
        final groupTop = proposedTop.clamp(safeTop, maxTop).toDouble();

        final maxWidth = math.max(0.0, size.width - 16.0);
        final menuWidth =
            math.min(_measureMenuWidth(context, menuLabels), maxWidth)
                .toDouble();
        final quickReactionCount = math.min(widget.quickReactions.length, 5);
        const quickHorizontalPadding = 14.0;
        const quickEmojiButtonWidth = 43.0;
        const quickMoreButtonWidth = 40.0;
        final desiredQuickWidth = quickHorizontalPadding +
            (quickReactionCount * quickEmojiButtonWidth) +
            (widget.onMoreReactions != null ? quickMoreButtonWidth : 0.0);
        final quickWidth =
            math.min(desiredQuickWidth, math.max(0.0, size.width - 24.0))
                .toDouble();
        final menuLeft = (anchor.center.dx - menuWidth / 2)
            .clamp(8.0, math.max(8.0, size.width - menuWidth - 8.0))
            .toDouble();
        final quickLeft = (anchor.center.dx - quickWidth / 2)
            .clamp(12.0, math.max(12.0, size.width - quickWidth - 12.0))
            .toDouble();
        final menuTop = groupTop + (showQuick ? capsuleBlock : 0.0);
        // Keep the true source point even when it sits just outside the
        // popup: the reveal circle should travel from the user's tap into it.
        final revealOrigin = Offset(
          anchor.center.dx - menuLeft,
          anchor.center.dy - menuTop,
        );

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
                        child: Transform.scale(
                          scale: 0.94 + (0.06 * value),
                          alignment: Alignment.bottomCenter,
                          child: Material(
                            key: const ValueKey<String>('quick-reaction-capsule'),
                            color: ZenoraThemeColors.of(context).surface,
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
                                              in widget.quickReactions.take(5))
                                            SizedBox(
                                              width: 43,
                                              height: 44,
                                              child: Material(
                                                color: Colors.transparent,
                                                child: InkWell(
                                                  borderRadius:
                                                      BorderRadius.circular(22),
                                                  onTap: () => unawaited(
                                                    _invoke(() => widget
                                                        .onQuickReact!(emoji)),
                                                  ),
                                                  child: Center(
                                                    child: ZenoraReactionEmojiPreview(
                                                      emoji: emoji,
                                                      size: 28,
                                                      repeat: false,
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
                                        visualDensity: VisualDensity.compact,
                                        padding: EdgeInsets.zero,
                                        onPressed: () => unawaited(
                                          _invoke(widget.onMoreReactions!),
                                        ),
                                        icon: Icon(
                                          Icons.add_circle_outline,
                                          size: 22,
                                          color: ZenoraThemeColors.of(context).secondaryText,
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
                Positioned(
                  top: menuTop,
                  left: menuLeft,
                  width: menuWidth,
                  child: IgnorePointer(
                    ignoring: value < 0.98,
                    child: Opacity(
                      opacity: value,
                      child: ClipPath(
                        clipper: _CircularRevealClipper(
                          progress: value,
                          origin: revealOrigin,
                        ),
                        child: Material(
                          key: const ValueKey<String>('message-action-menu'),
                          color: ZenoraThemeColors.of(context).surface,
                          elevation: 18,
                          shadowColor: Colors.black.withOpacity(.30),
                          borderRadius: BorderRadius.circular(15),
                          clipBehavior: Clip.antiAlias,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxHeight: menuHeight),
                            child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            transitionBuilder: (child, animation) {
                              final offset = Tween<Offset>(
                                begin: const Offset(.12, 0),
                                end: Offset.zero,
                              ).animate(animation);
                              return FadeTransition(
                                opacity: animation,
                                child: SlideTransition(
                                  position: offset,
                                  child: child,
                                ),
                              );
                            },
                            child: _showingReaders
                                ? _readerView(menuHeight)
                                : SingleChildScrollView(
                              physics: const BouncingScrollPhysics(),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (widget.showGroupReaders &&
                                      widget.onLoadReaders != null) ...[
                                    _actionTile(
                                      icon: Icons.done_all,
                                      title: 'Read by',
                                      foreground: const Color(0xFF4DA3FF),
                                      trailing: Text(
                                        widget.readByCount.toString(),
                                        style: TextStyle(
                                          color: ZenoraThemeColors.of(context).primaryText,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      closeOnTap: false,
                                      onTap: () => unawaited(_enterReaders()),
                                    ),
                                    _sectionDivider(),
                                  ],
                                  if (widget.onSelectMessage != null)
                                    _actionTile(
                                      icon: Icons.check_box_outlined,
                                      title: 'Select message',
                                      onTap: widget.onSelectMessage!,
                                    ),
                                  if (widget.showReply)
                                    _actionTile(
                                      icon: Icons.reply_rounded,
                                      title: 'Reply',
                                      onTap: widget.onReply,
                                    ),
                                  if (widget.showCopy)
                                    _actionTile(
                                      icon: Icons.copy_rounded,
                                      title: 'Copy',
                                      onTap: widget.onCopy,
                                    ),
                                  if (widget.onSaveToSavedMessages != null)
                                    _actionTile(
                                      icon: Icons.bookmark_border_rounded,
                                      title: 'Save to Saved Messages',
                                      onTap: widget.onSaveToSavedMessages!,
                                    ),
                                  if (widget.onSaveToGallery != null)
                                    _actionTile(
                                      icon: Icons.save_alt_rounded,
                                      title: 'Save to Gallery',
                                      onTap: widget.onSaveToGallery!,
                                    ),
                                  if (widget.onSaveToDownloads != null)
                                    _actionTile(
                                      icon: Icons.download_rounded,
                                      title: 'Save to Downloads',
                                      onTap: widget.onSaveToDownloads!,
                                    ),
                                  if (widget.onSaveMusic != null)
                                    _actionTile(
                                      icon: Icons.music_note_rounded,
                                      title: 'Save Music',
                                      onTap: widget.onSaveMusic!,
                                    ),
                                  if (widget.onSaveGif != null)
                                    _actionTile(
                                      icon: Icons.gif_box_outlined,
                                      title: 'Save GIF',
                                      onTap: widget.onSaveGif!,
                                    ),
                                  if (widget.showForward)
                                    _actionTile(
                                      icon: FontAwesomeIcons.share,
                                      title: 'Forward',
                                      onTap: widget.onForward,
                                    ),
                                  if (widget.onToggleFavoriteSticker != null)
                                    _actionTile(
                                      icon: widget.stickerFavorite == true
                                          ? Icons.star_rounded
                                          : Icons.star_border_rounded,
                                      title: widget.stickerFavorite == null
                                          ? 'Toggle Favorite'
                                          : widget.stickerFavorite!
                                              ? 'Remove from Favorites'
                                              : 'Add to Favorites',
                                      onTap: widget.onToggleFavoriteSticker!,
                                    ),
                                  if (widget.onViewProfile != null)
                                    _actionTile(
                                      icon: Icons.person_outline_rounded,
                                      title: 'View Profile',
                                      onTap: widget.onViewProfile!,
                                    ),
                                  if (widget.onStartPrivateChat != null)
                                    _actionTile(
                                      icon: Icons.chat_bubble_outline_rounded,
                                      title: 'Start Private Chat',
                                      onTap: widget.onStartPrivateChat!,
                                    ),
                                  if (widget.showPin)
                                    _actionTile(
                                      icon: Icons.push_pin_outlined,
                                      title: widget.pinned ? 'Unpin' : 'Pin',
                                      onTap: widget.onPin,
                                    ),
                                  if (widget.showEdit)
                                    _actionTile(
                                      icon: Icons.edit_outlined,
                                      title: 'Edit',
                                      onTap: widget.onEdit,
                                    ),
                                  if (widget.showDelete)
                                    _actionTile(
                                      icon: Icons.delete_outline_rounded,
                                      title: 'Delete',
                                      foreground: const Color(0xFFFF6B6B),
                                      onTap: widget.onDelete,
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

class _CircularRevealClipper extends CustomClipper<Path> {
  const _CircularRevealClipper({
    required this.progress,
    required this.origin,
  });

  final double progress;
  final Offset origin;

  @override
  Path getClip(Size childSize) {
    final radius = <Offset>[
      Offset.zero,
      Offset(childSize.width, 0),
      Offset(0, childSize.height),
      Offset(childSize.width, childSize.height),
    ].map((corner) => (corner - origin).distance)
        .reduce((a, b) => a > b ? a : b);
    return Path()
      ..addOval(
        Rect.fromCircle(
          center: origin,
          radius: radius * progress.clamp(0.0, 1.0).toDouble(),
        ),
      );
  }

  @override
  bool shouldReclip(covariant _CircularRevealClipper oldClipper) =>
      oldClipper.progress != progress || oldClipper.origin != origin;
}
