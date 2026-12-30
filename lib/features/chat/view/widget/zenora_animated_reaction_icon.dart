import 'dart:ui' show Offset;

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_reaction_animation_controller.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_reaction_asset_catalog.dart';
import 'package:telware_cross_platform/features/chat/utils/zenora_reaction_layout.dart';

/// Telegram-style reaction icon: the main emoji plays once in its exact chip
/// slot, while the independent around/effect layer is allowed to extend just
/// beyond the chip without enlarging or moving the in-chip emoji.
class ZenoraAnimatedReactionIcon extends StatefulWidget {
  const ZenoraAnimatedReactionIcon({
    super.key,
    required this.messageId,
    required this.emoji,
    this.fontSize = 16,
    this.onAnchorContext,
  });

  final int messageId;
  final String emoji;
  final double fontSize;
  final ValueChanged<BuildContext>? onAnchorContext;

  @override
  State<ZenoraAnimatedReactionIcon> createState() =>
      _ZenoraAnimatedReactionIconState();
}

class _ZenoraAnimatedReactionIconState extends State<ZenoraAnimatedReactionIcon>
    with TickerProviderStateMixin {
  static const Duration _fallbackDuration = Duration(milliseconds: 360);
  static const Duration _aroundDuration = Duration(milliseconds: 900);
  static const double _aroundSize = 64;

  late final AnimationController _mainController;
  late final AnimationController _aroundController;
  bool _mainAssetLoaded = false;
  bool _pendingMainPlay = false;
  int _lastSequence = 0;
  OverlayEntry? _aroundEntry;
  final GlobalKey _anchorRenderKey = GlobalKey();

  String? get _mainAsset =>
      ZenoraReactionAssetCatalog.centerAnimationFor(widget.emoji);

  String? get _aroundAsset =>
      ZenoraReactionAssetCatalog.forEmoji(widget.emoji).effect;

  @override
  void initState() {
    super.initState();
    _mainAssetLoaded = _mainAsset == null;
    _mainController = AnimationController(
      vsync: this,
      duration: _fallbackDuration,
      value: 1,
    );
    _aroundController = AnimationController(
      vsync: this,
      duration: _aroundDuration,
    )..addStatusListener(_onAroundStatus);
    ZenoraReactionAnimationController.event.addListener(_onReactionEvent);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _onReactionEvent();
      _notifyAnchorContext();
    });
  }

  void _notifyAnchorContext() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final callback = widget.onAnchorContext;
      final anchorContext = _anchorRenderKey.currentContext;
      if (callback != null && anchorContext != null) {
        callback(anchorContext);
      }
    });
  }

  @override
  void didUpdateWidget(covariant ZenoraAnimatedReactionIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    _notifyAnchorContext();
    if (oldWidget.emoji != widget.emoji ||
        oldWidget.messageId != widget.messageId) {
      _mainController
        ..stop()
        ..value = 1;
      _lastSequence = 0;
      _pendingMainPlay = false;
      _mainAssetLoaded = _mainAsset == null;
      _removeAroundEntry();
      _aroundController.stop();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onReactionEvent();
      });
    }
  }

  @override
  void dispose() {
    ZenoraReactionAnimationController.event.removeListener(_onReactionEvent);
    _removeAroundEntry();
    _aroundController
      ..removeStatusListener(_onAroundStatus)
      ..dispose();
    _mainController.dispose();
    super.dispose();
  }

  RenderBox? _renderBoxOf(BuildContext context) {
    final object = context.findRenderObject();
    if (object is RenderBox && object.hasSize) return object;
    return null;
  }

  void _onMainLoaded(LottieComposition composition) {
    if (!mounted || _mainAssetLoaded) return;
    _mainAssetLoaded = true;
    _mainController.duration = composition.duration;
    if (_pendingMainPlay) {
      _pendingMainPlay = false;
      _mainController.forward(from: 0);
    } else {
      _mainController.value = 1;
    }
  }

  void _playMainAnimation() {
    _mainController.stop();
    if (_mainAsset == null) {
      _mainController.duration = _fallbackDuration;
      _mainAssetLoaded = true;
      _mainController.forward(from: 0);
      return;
    }
    if (!_mainAssetLoaded) {
      _pendingMainPlay = true;
      return;
    }
    _mainController.forward(from: 0);
  }

  void _onReactionEvent() {
    final event = ZenoraReactionAnimationController.event.value;
    if (!mounted ||
        event == null ||
        event.sequence == _lastSequence ||
        event.messageId != widget.messageId ||
        ZenoraReactionAssetCatalog.normalizeEmoji(event.emoji) !=
            ZenoraReactionAssetCatalog.normalizeEmoji(widget.emoji)) {
      return;
    }
    if (!ZenoraReactionAnimationController.claim(event)) return;
    _lastSequence = event.sequence;

    // The source pointer is intentionally not used for a large travelling
    // emoji. The main animation always stays anchored to the capsule icon.
    _playMainAnimation();
    _playAroundEffect();
  }

  void _playAroundEffect() {
    final asset = _aroundAsset;
    if (asset == null) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final targetBox = _renderBoxOf(context);
    if (overlay == null || targetBox == null) return;
    final overlayBox = _renderBoxOf(overlay.context);
    if (overlayBox == null) return;

    final targetGlobal = targetBox.localToGlobal(
      targetBox.size.center(Offset.zero),
    );
    final targetCenter = overlayBox.globalToLocal(targetGlobal);

    _removeAroundEntry();
    _aroundController
      ..stop()
      ..duration = _aroundDuration;
    _aroundEntry = OverlayEntry(
      builder: (_) => AnimatedBuilder(
        animation: _aroundController,
        builder: (context, child) {
          final progress = _aroundController.value;
          final eased = Curves.easeOutCubic.transform(progress);
          final scale = 0.84 + (0.16 * eased);
          final opacity = progress < 0.72
              ? 1.0
              : ((1.0 - progress) / 0.28).clamp(0.0, 1.0).toDouble();
          return Positioned(
            left: targetCenter.dx - (_aroundSize / 2),
            top: targetCenter.dy - (_aroundSize / 2),
            width: _aroundSize,
            height: _aroundSize,
            child: IgnorePointer(
              child: Opacity(
                opacity: opacity,
                child: Transform.scale(
                  scale: scale,
                  child: Lottie.asset(
                    asset,
                    key: ValueKey<String>(
                      'zenora-reaction-around-${widget.messageId}-${widget.emoji}',
                    ),
                    repeat: false,
                    fit: BoxFit.contain,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    overlay.insert(_aroundEntry!);
    _aroundController.forward(from: 0);
  }

  void _onAroundStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _removeAroundEntry();
  }

  void _removeAroundEntry() {
    _aroundEntry?.remove();
    _aroundEntry?.dispose();
    _aroundEntry = null;
  }

  @override
  Widget build(BuildContext context) {
    final asset = _mainAsset;
    return SizedBox(
      key: ValueKey<String>(
        'zenora-reaction-icon-${widget.messageId}-${widget.emoji}',
      ),
      width: ZenoraReactionLayout.emojiSlotSize,
      height: ZenoraReactionLayout.emojiSlotSize,
      child: ClipRect(
        key: _anchorRenderKey,
        child: Center(
          child: asset != null
              ? Lottie.asset(
                  asset,
                  controller: _mainController,
                  decoder: LottieComposition.decodeGZip,
                  repeat: false,
                  fit: BoxFit.contain,
                  onLoaded: _onMainLoaded,
                )
              : AnimatedBuilder(
                  animation: _mainController,
                  builder: (context, child) => Transform.scale(
                    scale: 0.84 + (_mainController.value * 0.16),
                    child: child,
                  ),
                  child: Text(
                    widget.emoji,
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: widget.fontSize,
                      height: 1,
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
