import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:telware_cross_platform/features/chat/services/zenora_reaction_asset_catalog.dart';

/// A standalone text-message emoji: no message bubble, one local animation,
/// and a tap-to-replay affordance. Unsupported emojis use a native one-shot pulse.
class ZenoraAnimatedMessageEmoji extends StatefulWidget {
  const ZenoraAnimatedMessageEmoji({
    super.key,
    required this.emoji,
    this.size = 54,
  });

  final String emoji;
  final double size;

  @override
  State<ZenoraAnimatedMessageEmoji> createState() =>
      _ZenoraAnimatedMessageEmojiState();
}

class _ZenoraAnimatedMessageEmojiState
    extends State<ZenoraAnimatedMessageEmoji> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  int _playbackRevision = 0;

  String? get _asset =>
      ZenoraReactionAssetCatalog.centerAnimationFor(widget.emoji);

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
    );
    if (_asset == null) _controller.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant ZenoraAnimatedMessageEmoji oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.emoji != widget.emoji) {
      _controller
        ..stop()
        ..value = 0;
      _playbackRevision++;
      if (_asset == null) _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _replay() {
    _controller
      ..stop()
      ..value = 0;
    if (_asset == null) {
      _controller.forward(from: 0);
    } else {
      setState(() => _playbackRevision++);
    }
  }

  void _onCompositionLoaded(LottieComposition composition) {
    if (!mounted) return;
    _controller.duration = composition.duration;
    _controller.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final asset = _asset;
    return Semantics(
      label: widget.emoji,
      image: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _replay,
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: asset != null
              ? Lottie.asset(
                  asset,
                  key: ValueKey<String>(
                    'zenora-standalone-emoji-${widget.emoji}-$_playbackRevision',
                  ),
                  controller: _controller,
                  decoder: LottieComposition.decodeGZip,
                  repeat: false,
                  fit: BoxFit.contain,
                  onLoaded: _onCompositionLoaded,
                )
              : AnimatedBuilder(
                  animation: _controller,
                  builder: (context, child) => Transform.scale(
                    scale: 0.84 + (0.16 * Curves.easeOutBack.transform(
                      _controller.value.clamp(0.0, 1.0),
                    )),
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
