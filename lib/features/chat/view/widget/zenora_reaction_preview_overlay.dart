import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/theme/zenora_avatar_accent.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_overlay_avatar_loader.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_reaction_emoji_preview.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/home/repository/home_remote_repository.dart';

/// Telegram-inspired reaction preview. Every surface is positioned relative
/// to the pressed emoji anchor rather than to the centre of the display.
class ZenoraReactionPreviewOverlay extends ConsumerStatefulWidget {
  const ZenoraReactionPreviewOverlay({
    super.key,
    required this.messageId,
    required this.emoji,
    required this.anchorRect,
    this.emojiAnchorRect,
    required this.onDismiss,
    this.identitiesHidden = false,
    this.detailsLoader,
    this.avatarLoader,
  });

  final int messageId;
  final String emoji;
  /// Full reaction capsule bounds; this is the fixed surface anchor.
  final Rect anchorRect;

  /// Original emoji slot bounds; only the enlarged emoji animation uses this.
  final Rect? emojiAnchorRect;
  final VoidCallback onDismiss;
  final bool identitiesHidden;
  final Future<Map<String, dynamic>> Function()? detailsLoader;
  final ZenoraOverlayAvatarLoader? avatarLoader;

  static void show({
    required BuildContext context,
    required int messageId,
    required String emoji,
    BuildContext? emojiContext,
    bool identitiesHidden = false,
    Future<Map<String, dynamic>> Function()? detailsLoader,
    ZenoraOverlayAvatarLoader? avatarLoader,
  }) {
    if (messageId <= 0 || emoji.trim().isEmpty) return;
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayObject = overlay.context.findRenderObject();
    final anchorObject = context.findRenderObject();
    if (overlayObject is! RenderBox || anchorObject is! RenderBox) return;

    final anchorTopLeft = anchorObject.localToGlobal(
      Offset.zero,
      ancestor: overlayObject,
    );
    final anchorRect = anchorTopLeft & anchorObject.size;

    final emojiObject = emojiContext?.findRenderObject();
    final emojiAnchorRect = emojiObject is RenderBox
        ? emojiObject.localToGlobal(
              Offset.zero,
              ancestor: overlayObject,
            ) &
            emojiObject.size
        : anchorRect;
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
        emojiAnchorRect: emojiAnchorRect,
        identitiesHidden: identitiesHidden,
        detailsLoader: detailsLoader,
        avatarLoader: avatarLoader,
        onDismiss: removeEntry,
      ),
    );
    overlay.insert(entry);
  }

  @override
  ConsumerState<ZenoraReactionPreviewOverlay> createState() =>
      _ZenoraReactionPreviewOverlayState();
}

class _ZenoraReactionPreviewOverlayState
    extends ConsumerState<ZenoraReactionPreviewOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _progress;
  bool _loading = true;
  bool _identitiesHidden = false;
  bool _closing = false;
  String _openingUserId = '';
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

  Future<void> _openUserChat(Map<String, dynamic> user) async {
    if (_closing || _openingUserId.isNotEmpty) return;

    final userId =
        (user['id'] ?? user['user_id'] ?? user['userId'] ?? '').toString().trim();
    final currentUserId = ref.read(userProvider)?.id?.trim() ?? '';
    if (userId.isEmpty ||
        int.tryParse(userId) == null ||
        currentUserId.isEmpty ||
        userId == currentUserId) {
      return;
    }

    _openingUserId = userId;
    try {
      final chatsViewModel = ref.read(chatsViewModelProvider.notifier);
      final otherUser = await chatsViewModel.getUser(userId);
      if (!mounted) return;
      if (otherUser == null || otherUser.id == null) {
        throw StateError('Could not load this user.');
      }

      final openedChat = await ref
          .read(homeRemoteRepositoryProvider)
          .openDirectChat(
            currentUserId: currentUserId,
            otherUser: otherUser,
          );
      if (!mounted) return;

      final cachedChat = chatsViewModel.getChatById(openedChat.id ?? '');
      final chat = cachedChat ?? openedChat;
      if (cachedChat == null) {
        chatsViewModel.addChat(openedChat);
      }

      // Capture the router before removing this root-overlay entry. The
      // reaction preview closes first, then the selected private chat opens.
      final router = GoRouter.of(context);
      await _dismiss();
      router.push(
        Routes.chatScreen,
        extra: <dynamic>[chat, const <MessageModel>[]],
      );
    } catch (error) {
      if (!mounted) return;
      _openingUserId = '';
      debugPrint('Could not open reaction user chat: $error');
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Could not open private chat.')),
      );
    }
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
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _openUserChat(user),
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
    const cardGap = 10.0;
    final safeTop = safePadding.top + 12;
    final safeBottom = screen.height - safePadding.bottom - 12;
    final sourceCenter = widget.anchorRect.center;

    // The compact reaction capsule belongs to the original message reaction.
    // Keep its centre tied to that anchor; never derive it from the enlarged
    // emoji's animated target rectangle.
    final capsuleTop = (sourceCenter.dy - capsuleHeight / 2)
        .clamp(safeTop, math.max(safeTop, safeBottom - capsuleHeight))
        .toDouble();
    final capsuleBottom = capsuleTop + capsuleHeight;
    final capsuleCenter = Offset(
      sourceCenter.dx,
      capsuleTop + capsuleHeight / 2,
    );

    final emojiSourceRect = widget.emojiAnchorRect ?? widget.anchorRect;
    final emojiSourceCenter = emojiSourceRect.center;
    final sourceSize = math.min(
      emojiSourceRect.width,
      emojiSourceRect.height,
    ).clamp(18.0, 34.0).toDouble();

    final cardWidth = math.min(280.0, screen.width - 24).toDouble();
    final cardLeft = (sourceCenter.dx - cardWidth / 2)
        .clamp(12.0, math.max(12.0, screen.width - cardWidth - 12))
        .toDouble();

    // Place the details card on the side of the anchored capsule with more
    // usable room. This keeps the layout stable near both top and bottom edges.
    final belowCardTop = capsuleBottom + cardGap;
    final availableBelow = math.max(0.0, safeBottom - belowCardTop).toDouble();
    final availableAbove =
        math.max(0.0, capsuleTop - safeTop - cardGap).toDouble();
    final desiredCardHeight = _cardHeight(320.0);
    final placeCardBelow = availableBelow >= desiredCardHeight ||
        availableBelow >= availableAbove;
    final availableCardHeight =
        placeCardBelow ? availableBelow : availableAbove;
    final cardHeight =
        _cardHeight(math.min(320.0, availableCardHeight).toDouble());
    final cardTop = placeCardBelow
        ? belowCardTop
        : math.max(safeTop, capsuleTop - cardGap - cardHeight);

    // The enlarged emoji is a separate decorative layer. It animates away
    // from the fixed capsule, opposite the details card, so the two surfaces
    // never compete for the capsule's anchor position.
    final heroSpace = placeCardBelow
        ? math.max(0.0, capsuleTop - safeTop)
        : math.max(0.0, safeBottom - capsuleBottom);
    final horizontalClearance = math.min(
      sourceCenter.dx - 4,
      screen.width - sourceCenter.dx - 4,
    ).toDouble();
    final verticalClearance = math.min(
      sourceCenter.dy - safeTop,
      safeBottom - sourceCenter.dy,
    ).toDouble();
    final edgeClearance = math.max(
      12.0,
      math.min(horizontalClearance, verticalClearance),
    ).toDouble();
    final heroSize = math.min(
      desiredHeroSize,
      math.min(
        edgeClearance * 2,
        math.max(0.0, heroSpace - 8),
      ),
    ).toDouble();
    final showHero = heroSize >= 18.0;
    final heroOffset = capsuleHeight / 2 + heroSize / 2 + 8;
    final heroCenter = Offset(
      capsuleCenter.dx,
      capsuleCenter.dy + (placeCardBelow ? -heroOffset : heroOffset),
    );
    final sourceRect = Rect.fromCenter(
      center: emojiSourceCenter,
      width: sourceSize,
      height: sourceSize,
    );
    final targetRect = Rect.fromCenter(
      center: heroCenter,
      width: heroSize,
      height: heroSize,
    );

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
              if (showHero)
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
              Positioned(
                key: const ValueKey<String>('reaction-preview-capsule'),
                top: capsuleTop,
                left: cardLeft,
                width: cardWidth,
                child: Center(
                  child: Opacity(
                    opacity: progress,
                    child: _reactionCapsule(),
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
