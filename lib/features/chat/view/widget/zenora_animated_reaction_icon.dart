import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_reaction_animation_controller.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_reaction_asset_catalog.dart';

/// Static reaction chip glyph with a Telegram-style, asset-backed overlay.
class ZenoraAnimatedReactionIcon extends StatefulWidget {
  const ZenoraAnimatedReactionIcon({
    super.key,
    required this.messageId,
    required this.emoji,
    this.fontSize = 16,
  });

  final int messageId;
  final String emoji;
  final double fontSize;

  @override
  State<ZenoraAnimatedReactionIcon> createState() =>
      _ZenoraAnimatedReactionIconState();
}

class _ZenoraAnimatedReactionIconState extends State<ZenoraAnimatedReactionIcon>
    with SingleTickerProviderStateMixin {
  static const Duration _activationDuration = Duration(milliseconds: 1420);
  static const Duration _aroundDuration = Duration(milliseconds: 860);

  late final AnimationController _controller;
  OverlayEntry? _overlayEntry;
  int _lastSequence = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: _activationDuration,
    )..addStatusListener(_onAnimationStatus);
    ZenoraReactionAnimationController.event.addListener(_onReactionEvent);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onReactionEvent();
    });
  }

  @override
  void dispose() {
    ZenoraReactionAnimationController.event.removeListener(_onReactionEvent);
    _removeOverlay();
    _controller
      ..removeStatusListener(_onAnimationStatus)
      ..dispose();
    super.dispose();
  }

  void _onAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _removeOverlay();
  }

  RenderBox? _renderBoxOf(BuildContext context) {
    final object = context.findRenderObject();
    if (object is RenderBox && object.hasSize) return object;
    return null;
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

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final targetBox = _renderBoxOf(context);
    final overlayBox = _renderBoxOf(overlay.context);
    if (targetBox == null || overlayBox == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onReactionEvent();
      });
      return;
    }

    if (!ZenoraReactionAnimationController.claim(event)) return;
    _lastSequence = event.sequence;

    final targetGlobal = targetBox.localToGlobal(
      targetBox.size.center(Offset.zero),
    );
    final targetCenter = overlayBox.globalToLocal(targetGlobal);
    final sourceGlobal = event.sourceGlobalPosition ?? targetGlobal;
    final sourceCenter = overlayBox.globalToLocal(sourceGlobal);
    final isRemote = event.source == ZenoraReactionAnimationSource.remote;
    final hasPickerOrigin = !isRemote && event.sourceGlobalPosition != null;
    final assetSet = ZenoraReactionAssetCatalog.forEmoji(widget.emoji);
    final mainAsset = isRemote
        ? assetSet.around
        : (hasPickerOrigin ? assetSet.appear : assetSet.activate);

    _removeOverlay();
    _controller.duration = isRemote ? _aroundDuration : _activationDuration;
    _overlayEntry = OverlayEntry(
      builder: (_) => AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final progress = _controller.value;
          final easedTravel = Curves.easeOutCubic.transform(
            (progress / 0.62).clamp(0.0, 1.0),
          );
          final center = hasPickerOrigin
              ? Offset.lerp(sourceCenter, targetCenter, easedTravel)!
              : targetCenter;

          final double size;
          if (isRemote) {
            size = 76.0 * (0.94 + 0.06 * _activationScale(progress));
          } else if (hasPickerOrigin) {
            size = 86.0 - (30.0 * easedTravel);
          } else {
            size = 158.0 * _activationScale(progress);
          }

          final fade = progress < 0.78
              ? 1.0
              : ((1.0 - progress) / 0.22).clamp(0.0, 1.0).toDouble();
          final effectStart = isRemote ? 0.0 : (hasPickerOrigin ? 0.38 : 0.12);
          final effectOpacity = progress < effectStart
              ? 0.0
              : ((progress - effectStart) / 0.16)
                      .clamp(0.0, 1.0)
                      .toDouble() *
                  fade;

          return Positioned(
            left: center.dx - size / 2,
            top: center.dy - size / 2,
            width: size,
            height: size,
            child: IgnorePointer(
              child: Opacity(
                opacity: fade,
                child: SizedBox(
                  key: ValueKey<String>(
                    'zenora-reaction-effect-${widget.messageId}-${widget.emoji}',
                  ),
                  width: size,
                  height: size,
                  child: Stack(
                    fit: StackFit.expand,
                    alignment: Alignment.center,
                    children: [
                      if (assetSet.effect != null && effectOpacity > 0)
                        Opacity(
                          opacity: effectOpacity,
                          child: Lottie.asset(
                            assetSet.effect!,
                            controller: _controller,
                            repeat: false,
                            fit: BoxFit.contain,
                          ),
                        ),
                      if (mainAsset != null)
                        Lottie.asset(
                          mainAsset,
                          controller: _controller,
                          decoder: LottieComposition.decodeGZip,
                          repeat: false,
                          fit: BoxFit.contain,
                        )
                      else
                        Center(
                          child: Transform.scale(
                            scale: _activationScale(progress),
                            child: Text(
                              widget.emoji,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 64,
                                height: 1,
                                shadows: <Shadow>[
                                  Shadow(
                                    color: Color(0x55000000),
                                    blurRadius: 9,
                                    offset: Offset(0, 3),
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
          );
        },
      ),
    );

    overlay.insert(_overlayEntry!);
    _controller.forward(from: 0);
  }

  double _activationScale(double progress) {
    if (progress < 0.2) {
      return 0.32 + (0.88 * Curves.easeOutBack.transform(progress / 0.2));
    }
    if (progress < 0.68) {
      return 1.2 -
          (0.24 * Curves.easeOutCubic.transform((progress - 0.2) / 0.48));
    }
    final tail = ((progress - 0.68) / 0.32).clamp(0.0, 1.0);
    return 0.96 + (0.04 * math.sin(tail * math.pi));
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry?.dispose();
    _overlayEntry = null;
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.fontSize + 2,
      height: widget.fontSize + 3,
      child: Center(
        child: Text(
          widget.emoji,
          maxLines: 1,
          style: TextStyle(fontSize: widget.fontSize, height: 1),
        ),
      ),
    );
  }
}
