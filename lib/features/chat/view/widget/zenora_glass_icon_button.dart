import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_chat_glass_surface.dart';

/// Circular iOS-style frosted-glass button for chat navigation and actions.
class ZenoraGlassIconButton extends StatelessWidget {
  const ZenoraGlassIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.iconColor,
    this.iconSize = 21,
    this.size = 48,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final Color? iconColor;
  final double iconSize;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = ZenoraThemeColors.of(context);
    final foreground = iconColor ?? colors.primaryText;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: iconSize,
      padding: EdgeInsets.zero,
      constraints: BoxConstraints.tightFor(width: size, height: size),
      style: IconButton.styleFrom(
        foregroundColor: foreground,
        backgroundColor: Colors.transparent,
        overlayColor: colors.primaryAccent.withOpacity(0.10),
        shape: const CircleBorder(),
        padding: EdgeInsets.zero,
      ),
      icon: ZenoraChatGlassSurface(
        blurSigma: 17,
        edgeFeather: 3,
        borderRadius: BorderRadius.circular(size / 2),
        tint: colors.isLight ? const Color(0xBFF5FAFE) : const Color(0x863B5875),
        backgroundGradient: colors.isLight
            ? const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[Color(0xD9FFFFFF), Color(0xB7E2EDF5)],
              )
            : const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[Color(0xB83D5D78), Color(0x83283F56)],
              ),
        borderColor: colors.isLight ? const Color(0x88FFFFFF) : const Color(0x3FFFFFFF),
        boxShadows: const <BoxShadow>[
          BoxShadow(color: Color(0x1B000000), blurRadius: 12, offset: Offset(0, 3)),
        ],
        child: SizedBox(
          width: size,
          height: size,
          child: Center(child: Icon(icon, color: foreground, size: iconSize)),
        ),
      ),
    );
  }
}
