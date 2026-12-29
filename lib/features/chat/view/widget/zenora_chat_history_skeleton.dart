import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';

/// Skeletons follow the real incoming and outgoing message surfaces in both themes.
class ZenoraChatHistorySkeleton extends StatelessWidget {
  const ZenoraChatHistorySkeleton({super.key});

  Widget _line(double width, ZenoraThemeColors colors, {double height = 8, Color? color}) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color ?? colors.skeletonBase,
        borderRadius: BorderRadius.circular(height),
      ),
    );
  }

  Widget _bubble({
    required BuildContext context,
    required bool outgoing,
    required double width,
    required double height,
    required double firstLine,
    required double secondLine,
    bool withAvatar = false,
  }) {
    final colors = ZenoraThemeColors.of(context);
    final lineColor = outgoing
        ? (colors.isLight ? const Color(0xFFC6E6B7) : const Color(0x99FFFFFF))
        : colors.skeletonBase;
    final bubble = Container(
      width: width,
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      decoration: BoxDecoration(
        color: outgoing ? null : colors.incomingBubble,
        gradient: outgoing ? colors.outgoingBubbleGradient : null,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: colors.divider.withOpacity(outgoing ? 0.28 : 0.72), width: 0.7),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _line(firstLine, colors, color: lineColor),
          const SizedBox(height: 7),
          _line(secondLine, colors, height: 6, color: lineColor),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Align(
        alignment: outgoing ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (withAvatar) ...[
              Container(
                width: 29,
                height: 29,
                margin: const EdgeInsetsDirectional.only(end: 7),
                decoration: BoxDecoration(color: colors.skeletonBase, shape: BoxShape.circle),
              ),
            ],
            bubble,
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ZenoraThemeColors.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 22),
      physics: const NeverScrollableScrollPhysics(),
      children: [
        Center(
          child: Container(
            width: 72,
            height: 22,
            decoration: BoxDecoration(color: colors.surfaceSecondary, borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 12),
        _bubble(context: context, outgoing: false, withAvatar: true, width: 218, height: 54, firstLine: 122, secondLine: 76),
        _bubble(context: context, outgoing: true, width: 236, height: 62, firstLine: 174, secondLine: 118),
        _bubble(context: context, outgoing: false, withAvatar: true, width: 176, height: 52, firstLine: 93, secondLine: 62),
        _bubble(context: context, outgoing: true, width: 198, height: 54, firstLine: 139, secondLine: 81),
        _bubble(context: context, outgoing: false, withAvatar: true, width: 244, height: 66, firstLine: 177, secondLine: 130),
      ],
    );
  }
}
