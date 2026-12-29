import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

/// The shared contact-selection badge used by New Group and attachment pickers.
class SelectionCheckIndicator extends StatelessWidget {
  const SelectionCheckIndicator({
    super.key,
    this.size = 20,
    this.checkSize = 13,
  });

  final double size;
  final double checkSize;

  @override
  Widget build(BuildContext context) {
    Palette.bind(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Palette.valid,
        shape: BoxShape.circle,
        border: Border.all(
          color: Palette.secondary,
          width: 2,
        ),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.check,
        color: Palette.primaryText,
        size: checkSize,
      ),
    );
  }
}
