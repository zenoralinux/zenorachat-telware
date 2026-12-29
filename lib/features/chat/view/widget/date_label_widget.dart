import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
class DateLabelWidget extends StatelessWidget {
  const DateLabelWidget({
    super.key,
    required this.label,
  });

  final String label;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6.0),
        child: Container(
          decoration: BoxDecoration(
            color: ZenoraThemeColors.of(context).surfaceSecondary,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4.0, horizontal: 12),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: ZenoraThemeColors.of(context).primaryText,
              ),
            ),
          ),
        ),
      ),
    );
  }
}