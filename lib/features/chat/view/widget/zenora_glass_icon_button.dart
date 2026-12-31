import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';

/// Compact glass action with a full-size touch target and lightweight feedback.
///
/// The shared chat backdrop supplies the blur behind the toolbar. Keeping
/// buttons translucent (rather than adding another BackdropFilter per icon)
/// avoids stacking several expensive blur passes over the same pixels.
class ZenoraGlassIconButton extends StatefulWidget {
  const ZenoraGlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.iconColor,
    this.iconSize = 21,
    this.size = 42,
    this.hitTargetSize = 48,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final Color? iconColor;

  /// Diameter of the visible glass disc.
  final double size;

  /// Interactive and semantic bounds. Keep this at least 48dp on Android.
  final double hitTargetSize;
  final double iconSize;

  @override
  State<ZenoraGlassIconButton> createState() => _ZenoraGlassIconButtonState();
}

class _ZenoraGlassIconButtonState extends State<ZenoraGlassIconButton> {
  bool _isPressed = false;

  void _setPressed(bool pressed) {
    if (!mounted || widget.onPressed == null || _isPressed == pressed) return;
    setState(() => _isPressed = pressed);
  }

  @override
  void didUpdateWidget(covariant ZenoraGlassIconButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onPressed == null) _isPressed = false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = ZenoraThemeColors.of(context);
    final disableAnimations = MediaQuery.of(context).disableAnimations;
    final foreground = widget.iconColor ?? colors.primaryText;
    final enabled = widget.onPressed != null;
    final iconForeground = enabled ? foreground : foreground.withOpacity(0.52);
    final hitTargetSize = widget.hitTargetSize.clamp(48.0, 72.0).toDouble();
    final visualSize = widget.size.clamp(32.0, hitTargetSize).toDouble();
    final gradient = colors.isLight
        ? const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0xD9FFFFFF), Color(0xB7E2EDF5)],
          )
        : const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0xB83D5D78), Color(0x83283F56)],
          );

    Widget button = SizedBox(
      width: hitTargetSize,
      height: hitTargetSize,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: enabled ? (_) => _setPressed(true) : null,
        onPointerUp: enabled ? (_) => _setPressed(false) : null,
        onPointerCancel: enabled ? (_) => _setPressed(false) : null,
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            onTap: widget.onPressed,
            customBorder: const CircleBorder(),
            enableFeedback: true,
            splashColor: colors.primaryAccent.withOpacity(0.16),
            highlightColor: colors.primaryAccent.withOpacity(0.08),
            child: SizedBox(
              width: hitTargetSize,
              height: hitTargetSize,
              child: Center(
                child: AnimatedScale(
                  scale: disableAnimations || !_isPressed ? 1 : 0.93,
                  duration: disableAnimations
                      ? Duration.zero
                      : const Duration(milliseconds: 140),
                  curve: Curves.easeOutCubic,
                  child: Ink(
                    key: const ValueKey<String>('zenora-glass-icon-face'),
                    width: visualSize,
                    height: visualSize,
                    decoration: BoxDecoration(
                      gradient: gradient,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: colors.isLight
                            ? const Color(0x88FFFFFF)
                            : const Color(0x3FFFFFFF),
                        width: 1,
                      ),
                      boxShadow: const <BoxShadow>[
                        BoxShadow(
                          color: Color(0x1B000000),
                          blurRadius: 10,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Icon(
                        widget.icon,
                        color: iconForeground,
                        size: widget.iconSize,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final tooltip = widget.tooltip;
    if (tooltip != null && tooltip.isNotEmpty) {
      button = Tooltip(message: tooltip, child: button);
    }
    return button;
  }
}
