import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/zenora_avatar_accent.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_overlay_avatar_loader.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_reaction_emoji_preview.dart';

/// Telegram-inspired reaction preview. Every surface is positioned relative
/// to the pressed emoji anchor rather than to the centre of the display.
class ZenoraReactionPreviewOverlay extends StatefulWidget {
  const ZenoraReactionPreviewOverlay({
    super.key,
    required this.messageId,
    required this.emoji,
    required this.anchorRect,
    required this.capsuleAnchorRect,
    required this.onDismiss,
    this.onUserTap,
    this.identitiesHidden = false,
    this.detailsLoader,
    this.avatarLoader,
  });

  final int messageId;
  final String emoji;
  /// Emoji slot used only by the enlarged one-shot emoji animation.
  final Rect anchorRect;
  /// Full reaction pill bounds; the compact preview capsule is anchored here.
  final Rect capsuleAnchorRect;
  final VoidCallback onDismiss;
  final ValueChanged<int>? onUserTap;
  final bool identitiesHidden;
  final Future<Map<String, dynamic>> Function()? detailsLoader;
  final ZenoraOverlayAvatarLoader? avatarLoader;

  static void show({
    required BuildContext context,
    required int messageId,
    required String emoji,
    required BuildContext pillContext,
    bool identitiesHidden = false,
    ValueChanged<int>? onUserTap,
    Future<Map<String, dynamic>> Function()? detailsLoader,
    ZenoraOverlayAvatarLoader? avatarLoader,
  }) {
    if (messageId <= 0 || emoji.trim().isEmpty) return;
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayObject = overlay.context.findRenderObject();
    final anchorObject = context.findRenderObject();
    if (overlayObject is! RenderBox || anchorObject is! RenderBox) return;

    final topLeft = anchorObject.localToGlobal(
      Offset.zero,
      ancestor: overlayObject,
    );
    final anchorRect = topLeft & anchorObject.size;
    final pillObject = pillContext.findRenderObject();
    if (pillObject is! RenderBox || !pillObject.hasSize) return;
    final pillTopLeft = pillObject.localToGlobal(
      Offset.zero,
      ancestor: overlayObject,
    );
    final capsuleAnchorRect = pillTopLeft & pillObject.size;
    late final OverlayEntry entry;
    var removed = false;
    void removeEntry() {
      if (removed) return;
      removed = true;
      entry.remove();
      entry.dispose();
    }

    entry = OverlayEntry(
      builder: (_) => ZenoraReactionPreviewOverlay(
        messageId: messageId,
        emoji: emoji,
        anchorRect: anchorRect,
        capsuleAnchorRect: capsuleAnchorRect,
        identitiesHidden: identitiesHidden,
        onUserTap: onUserTap,
        detailsLoader: detailsLoader,
        avatarLoader: avatarLoader,
        onDismiss: removeEntry,
      ),
    );
    overlay.insert(entry);
  }

  @override
  State<ZenoraReactionPreviewOverlay> createState() =>
      _ZenoraReactionPreviewOverlayState();
}

class _ZenoraReactionPreviewOverlayState
    extends State<ZenoraReactionPreviewOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _progress;
  bool _loading = true;
  bool _identitiesHidden = false;
  bool _closing = false;
  String? _error;
  int _total = 0;
  List<Map<String, dynamic>> _users = <Map<String, dynamic>>[];
  final Map<String, Future<Uint8List?>> _avatarFutures =
      <String, Future<Uint8List?>>{};

  @override
  void initState() {
    super.initState();
    _identitiesHidden = widget.identitiesHidden;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 255),
      reverseDuration: const Duration(milliseconds: 175),
    );
    _progress = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _controller.forward();
    _loadDetails();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  List<Map<String, dynamic>> _asMapList(dynamic value) {
    if (value is! List) return <Map<String, dynamic>>[];
    return value.map(_asMap).where((item) => item.isNotEmpty).toList();
  }

  int _asInt(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse((value ?? '').toString()) ?? 0;
  }

  Future<void> _loadDetails() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final payload = await (widget.detailsLoader?.call() ??
          ZenoraApiClient.instance.fetchMessageReactionDetails(
            messageId: widget.messageId,
            emoji: widget.emoji,
            limit: 50,
          ));
      if (!mounted) return;
      final hiddenValue = payload['identities_hidden'];
      final hidden = hiddenValue == true ||
          hiddenValue == 1 ||
          hiddenValue.toString() == '1';
      setState(() {
        _identitiesHidden = widget.identitiesHidden || hidden;
        _total = _asInt(payload['filtered_total'] ?? payload['total']);
        _users = _identitiesHidden
            ? <Map<String, dynamic>>[]
            : _asMapList(payload['users']);
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _dismiss() async {
    if (_closing) return;
    _closing = true;
    await _controller.reverse();
    if (mounted) widget.onDismiss();
  }

  Future<void> _openUserProfile(Map<String, dynamic> user) async {
    if (_closing) return;
    final userId = _asInt(
      user['id'] ?? user['user_id'] ?? user['userId'],
    );
    if (userId <= 0 || widget.onUserTap == null) return;
    await _dismiss();
    widget.onUserTap?.call(userId);
  }

  Future<Uint8List?> _avatar(String userId, String rawSource) {
    final id = userId.trim();
    final source = rawSource.trim();
    final cacheKey = '${id.isEmpty ? 'unknown' : id}|$source';
    return _avatarFutures.putIfAbsent(cacheKey, () {
      final loader = widget.avatarLoader;
      if (loader != null) {
        return loader(
          userId: id,
          avatarSource: source,
          isReactionThumbnail: true,
        );
      }
      if (source.isEmpty) return Future<Uint8List?>.value(null);
      return ZenoraApiClient.instance.downloadReactionAvatarBytes(source);
    });
  }

  String _reactionTime(dynamic value) {
    final raw = (value ?? '').toString().trim();
    if (raw.isEmpty) return 'Reacted';
    final parsed = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
    if (parsed == null) return 'Reacted';
    final date = parsed.toLocal();
    final now = DateTime.now();
    if (date.year == now.year &&
        date.month == now.month &&
        date.day == now.day) {
      return 'Today at ' + DateFormat('h:mm a').format(date);
    }
    return DateFormat('MMM d, h:mm a').format(date);
  }

  Widget _avatarCircle(Map<String, dynamic> user, double size) {
    final displayName =
        (user['display_name'] ?? user['username'] ?? 'User').toString().trim();
    final userId =
        (user['id'] ?? user['user_id'] ?? user['userId'] ?? '').toString().trim();
    final identity = userId.isNotEmpty ? 'user:$userId' : displayName;
    final rawSource =
        (user['avatar_url'] ?? user['avatar_path'] ?? '').toString();

    return FutureBuilder<Uint8List?>(
      future: _avatar(userId, rawSource),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        return CircleAvatar(
          radius: size / 2,
          backgroundColor: ZenoraAvatarAccent.forIdentityKey(identity),
          backgroundImage:
              bytes == null || bytes.isEmpty ? null : MemoryImage(bytes),
          child: bytes == null || bytes.isEmpty
              ? Text(
                  displayName.isNotEmpty
                      ? displayName.characters.first.toUpperCase()
                      : '?',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: size * .38,
                    fontWeight: FontWeight.w700,
                  ),
                )
              : null,
        );
      },
    );
  }

  Widget _skeleton() {
    final base = ZenoraThemeColors.of(context).surfaceSecondary;
    return ListView.builder(
      key: const ValueKey<String>('reaction-preview-skeleton'),
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: 2,
      itemBuilder: (context, index) => SizedBox(
        height: 52,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              CircleAvatar(radius: 17, backgroundColor: base),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 9,
                      width: 112 + (index % 2) * 36,
                      decoration: BoxDecoration(
                        color: base,
                        borderRadius: BorderRadius.circular(7),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 7,
                      width: 88,
                      decoration: BoxDecoration(
                        color: base.withOpacity(.70),
                        borderRadius: BorderRadius.circular(7),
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

  double _cardHeight(double maxHeight) {
    final boundedMax = math.max(0.0, maxHeight).toDouble();
    if (_loading) return math.min(112.0, boundedMax).toDouble();
    if (_error != null) return math.min(128.0, boundedMax).toDouble();
    if (_identitiesHidden || _users.isEmpty) return math.min(64.0, boundedMax).toDouble();

    const rowHeight = 52.0;
    const rowGap = 4.0;
    const verticalPadding = 8.0;
    final desired = verticalPadding +
        (_users.length * rowHeight) +
        (math.max(0, _users.length - 1) * rowGap);
    return math.min(desired, boundedMax).toDouble();
  }

  Widget _cardBody() {
    if (_loading) return _skeleton();
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.cloud_off_outlined,
                color: ZenoraThemeColors.of(context).secondaryText,
              ),
              const SizedBox(height: 6),
              Text(
                'Could not load reactions.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: ZenoraThemeColors.of(context).primaryText,
                  fontSize: 12,
                ),
              ),
              TextButton(
                onPressed: _loadDetails,
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    }
    if (_identitiesHidden) {
      return Center(
        child: Text(
          _total > 0 ? _total.toString() + ' reactions' : 'Reactions are private',
          style: TextStyle(
            color: ZenoraThemeColors.of(context).secondaryText,
            fontSize: 13,
          ),
        ),
      );
    }
    if (_users.isEmpty) {
      return Center(
        child: Text(
          'No reactions yet',
          style: TextStyle(
            color: ZenoraThemeColors.of(context).secondaryText,
            fontSize: 13,
          ),
        ),
      );
    }
    return ListView.separated(
      key: const ValueKey<String>('reaction-preview-users'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: _users.length,
      separatorBuilder: (_, __) => const SizedBox(height: 4),
      itemBuilder: (context, index) {
        final user = _users[index];
        final displayName = (user['display_name'] ?? '').toString().trim();
        final username = (user['username'] ?? '').toString().trim();
        final name = displayName.isNotEmpty
            ? displayName
            : username.isNotEmpty
                ? username
                : 'ZenoraChat user';
        return Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey<String>('reaction-preview-user-${user['id'] ?? user['user_id'] ?? index}'),
            onTap: _closing ? null : () => _openUserProfile(user),
            child: SizedBox(
              height: 52,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 13),
                child: Row(
              children: [
                _avatarCircle(user, 34),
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
                            color: ZenoraThemeColors.of(context).secondaryText,
                            size: 12,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              _reactionTime(user['reacted_at']),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ZenoraThemeColors.of(context).secondaryText,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                ],
              ),
            ),
          ),
          ),
        );
      },
    );
  }

  Widget _reactionCapsule() {
    final visibleUsers = _identitiesHidden
        ? const <Map<String, dynamic>>[]
        : _users.take(3).toList(growable: false);
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: ZenoraThemeColors.of(context).surface.withOpacity(.88),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: ZenoraThemeColors.of(context).primaryText.withOpacity(.10),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(.20),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ZenoraReactionEmojiPreview(
                emoji: widget.emoji,
                size: 25,
                repeat: false,
              ),
              if (_identitiesHidden && _total > 0) ...[
                const SizedBox(width: 6),
                Text(
                  _total.toString(),
                  style: TextStyle(
                    color: ZenoraThemeColors.of(context).primaryText,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (visibleUsers.isNotEmpty) ...[
                const SizedBox(width: 5),
                SizedBox(
                  height: 25,
                  width: 25 + (visibleUsers.length - 1) * 17,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (var index = 0; index < visibleUsers.length; index++)
                        Positioned(
                          left: index * 17,
                          child: Container(
                            padding: const EdgeInsets.all(1.5),
                            decoration: BoxDecoration(
                              color: ZenoraThemeColors.of(context).surface,
                              shape: BoxShape.circle,
                            ),
                            child: _avatarCircle(visibleUsers[index], 22),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final safePadding = MediaQuery.paddingOf(context);
    const desiredHeroSize = 88.0;
    const capsuleHeight = 44.0;
    final safeBottom = screen.height - safePadding.bottom - 12;
    final sourceSize = math.min(
      widget.anchorRect.width,
      widget.anchorRect.height,
    ).clamp(18.0, 34.0).toDouble();
    final sourceCenter = widget.anchorRect.center;

    // Preserve the exact emoji center throughout the transition. Only its
    // size may be reduced when the source sits very close to a screen edge.
    final horizontalClearance = math.min(
      sourceCenter.dx - 4,
      screen.width - sourceCenter.dx - 4,
    ).toDouble();
    final verticalClearance = math.min(
      sourceCenter.dy - 4,
      screen.height - sourceCenter.dy - 4,
    ).toDouble();
    final edgeClearance = math.max(
      12.0,
      math.min(horizontalClearance, verticalClearance),
    ).toDouble();
    final heroSize = math.min(
      desiredHeroSize,
      edgeClearance * 2,
    ).toDouble();

    final sourceRect = Rect.fromCenter(
      center: sourceCenter,
      width: sourceSize,
      height: sourceSize,
    );
    final targetRect = Rect.fromCenter(
      center: sourceCenter,
      width: heroSize,
      height: heroSize,
    );

    final cardWidth = math.min(280.0, screen.width - 24).toDouble();
    final cardLeft = (sourceCenter.dx - cardWidth / 2)
        .clamp(12.0, math.max(12.0, screen.width - cardWidth - 12))
        .toDouble();

    // The visual order is fixed: anchored animated emoji, user card, then
    // the compact reaction summary. The card never jumps above the emoji.
    final cardTop = targetRect.bottom + 12;
    final availableCardHeight = math.max(
      0.0,
      safeBottom - cardTop - capsuleHeight - 8,
    ).toDouble();
    final maxCardHeight = math.min(320.0, availableCardHeight).toDouble();
    final cardHeight = _cardHeight(maxCardHeight);
    // Keep the compact capsule attached to the original full reaction pill.
    // Its position is independent of the hero emoji and user-card height.
    final capsuleLeft = (widget.capsuleAnchorRect.center.dx - cardWidth / 2)
        .clamp(12.0, math.max(12.0, screen.width - cardWidth - 12))
        .toDouble();
    final capsuleTop = widget.capsuleAnchorRect.center.dy - capsuleHeight / 2;
    final showCapsule = capsuleTop >= safePadding.top &&
        capsuleTop + capsuleHeight <= safeBottom;

    return WillPopScope(
      onWillPop: () async {
        await _dismiss();
        return false;
      },
      child: AnimatedBuilder(
        animation: _progress,
        builder: (context, _) {
          final progress = _progress.value;
          final heroRect = Rect.lerp(sourceRect, targetRect, progress)!;
          final themeColors = ZenoraThemeColors.of(context);
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _dismiss,
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(
                      sigmaX: 13 * progress,
                      sigmaY: 13 * progress,
                    ),
                    child: ColoredBox(
                      color: Colors.black.withOpacity(.34 * progress),
                    ),
                  ),
                ),
              ),
              Positioned.fromRect(
                key: const ValueKey<String>('reaction-preview-hero'),
                rect: heroRect,
                child: IgnorePointer(
                  child: Opacity(
                    opacity: progress,
                    child: SizedBox(
                      key: const ValueKey<String>('reaction-preview-hero-emoji'),
                      width: heroRect.width,
                      height: heroRect.height,
                      child: ZenoraReactionEmojiPreview(
                        emoji: widget.emoji,
                        size: heroRect.width,
                        repeat: false,
                      ),
                    ),
                  ),
                ),
              ),
              AnimatedPositioned(
                key: const ValueKey<String>('reaction-preview-card'),
                duration: const Duration(milliseconds: 170),
                curve: Curves.easeOutCubic,
                top: cardTop + 8 * (1 - progress),
                left: cardLeft,
                width: cardWidth,
                height: cardHeight,
                child: Opacity(
                  opacity: progress,
                  child: Transform.translate(
                    offset: Offset(0, 8 * (1 - progress)),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {},
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: BackdropFilter(
                          filter: ui.ImageFilter.blur(
                            sigmaX: 18,
                            sigmaY: 18,
                          ),
                          child: Container(
                            key: const ValueKey<String>(
                              'reaction-preview-card-surface',
                            ),
                            decoration: BoxDecoration(
                              color: themeColors.surface.withOpacity(.88),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: themeColors.primaryText.withOpacity(.10),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(.22),
                                  blurRadius: 22,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: _cardBody(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (showCapsule)
                AnimatedPositioned(
                  key: const ValueKey<String>('reaction-preview-capsule'),
                  duration: const Duration(milliseconds: 170),
                  curve: Curves.easeOutCubic,
                  top: capsuleTop,
                  left: capsuleLeft,
                  width: cardWidth,
                  child: Center(
                    child: Opacity(
                      opacity: progress,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {},
                        child: _reactionCapsule(),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
