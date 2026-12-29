import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

/// Local chat-history placeholder; no network data is needed to render it.
class ZenoraChatHistorySkeleton extends StatelessWidget {
  const ZenoraChatHistorySkeleton({super.key});

  Widget _line(double width, {double height = 8}) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Palette.quaternary.withOpacity(0.72),
        borderRadius: BorderRadius.circular(height),
      ),
    );
  }

  Widget _bubble({
    required bool outgoing,
    required double width,
    required double height,
    required double firstLine,
    required double secondLine,
    bool withAvatar = false,
  }) {
    final bubble = Container(
      width: width,
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      decoration: BoxDecoration(
        color: Palette.secondary.withOpacity(0.94),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(
          color: Palette.quaternary.withOpacity(0.38),
          width: 0.7,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _line(firstLine),
          const SizedBox(height: 7),
          _line(secondLine, height: 6),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Align(
        alignment: outgoing
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (withAvatar) ...[
              Container(
                width: 29,
                height: 29,
                margin: const EdgeInsetsDirectional.only(end: 7),
                decoration: BoxDecoration(
                  color: Palette.quaternary.withOpacity(0.65),
                  shape: BoxShape.circle,
                ),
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
    Palette.bind(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 22),
      physics: const NeverScrollableScrollPhysics(),
      children: [
        Center(
          child: Container(
            width: 72,
            height: 22,
            decoration: BoxDecoration(
              color: Palette.secondary,
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _bubble(
          outgoing: false,
          withAvatar: true,
          width: 218,
          height: 54,
          firstLine: 122,
          secondLine: 76,
        ),
        _bubble(
          outgoing: true,
          width: 236,
          height: 62,
          firstLine: 174,
          secondLine: 118,
        ),
        _bubble(
          outgoing: false,
          withAvatar: true,
          width: 176,
          height: 52,
          firstLine: 93,
          secondLine: 62,
        ),
        _bubble(
          outgoing: true,
          width: 198,
          height: 54,
          firstLine: 139,
          secondLine: 81,
        ),
        _bubble(
          outgoing: false,
          withAvatar: true,
          width: 244,
          height: 66,
          firstLine: 177,
          secondLine: 130,
        ),
      ],
    );
  }
}
