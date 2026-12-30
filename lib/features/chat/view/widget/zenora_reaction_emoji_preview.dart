import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_reaction_asset_catalog.dart';
import 'package:visibility_detector/visibility_detector.dart';

/// Animated visual used by reaction picker cells. Dedicated reaction TGS
/// files are preferred; all other selectable Unicode emojis receive a small
/// native pulse so no picker cell silently falls back to a plain static glyph.
class ZenoraReactionEmojiPreview extends StatefulWidget {
  const ZenoraReactionEmojiPreview({
    super.key,
    required this.emoji,
    this.size = 28,
    this.semanticsLabel,
  });

  final String emoji;
  final double size;
  final String? semanticsLabel;

  @override
  State<ZenoraReactionEmojiPreview> createState() =>
      _ZenoraReactionEmojiPreviewState();
}

class _ZenoraReactionEmojiPreviewState extends State<ZenoraReactionEmojiPreview>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  late final Key _visibilityKey;
  bool _isVisible = true;
  bool _disposed = false;

  String? get _asset =>
      ZenoraReactionAssetCatalog.activationAnimationFor(widget.emoji);

  @override
  void initState() {
    super.initState();
    _visibilityKey = UniqueKey();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1050),
    );
    _syncPlayback();
  }

  @override
  void didUpdateWidget(covariant ZenoraReactionEmojiPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.emoji != widget.emoji) {
      _syncPlayback();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _pulseController.dispose();
    super.dispose();
  }

  void _onVisibilityChanged(VisibilityInfo info) {
    if (!mounted || _disposed) return;
    final visible = info.visibleFraction > 0.04;
    if (visible == _isVisible) return;
    _isVisible = visible;
    _syncPlayback();
  }

  void _syncPlayback() {
    if (!mounted || _disposed) return;
    if (_asset != null) {
      if (_isVisible) {
        _pulseController.stop();
      } else {
        _pulseController.stop();
      }
      return;
    }
    if (_isVisible) {
      if (!_pulseController.isAnimating) {
        _pulseController.repeat(reverse: true);
      }
    } else {
      _pulseController.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final asset = _asset;
    return VisibilityDetector(
      key: _visibilityKey,
      onVisibilityChanged: _onVisibilityChanged,
      child: Semantics(
        label: widget.semanticsLabel ?? widget.emoji,
        image: true,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: asset != null
              ? Lottie.asset(
                  asset,
                  decoder: LottieComposition.decodeGZip,
                  repeat: true,
                  animate: _isVisible,
                  fit: BoxFit.contain,
                )
              : AnimatedBuilder(
                  animation: _pulseController,
                  builder: (context, child) => Transform.scale(
                    scale: 0.92 + (_pulseController.value * 0.08),
                    child: child,
                  ),
                  child: Center(
                    child: Text(
                      widget.emoji,
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: widget.size * 0.88,
                        height: 1,
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
