import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';

class SlideToCancelWidget extends StatefulWidget {
  final double dragPosition;
  final double width;

  const SlideToCancelWidget({
    super.key,
    required this.dragPosition,
    this.width = 300,
  });

  @override
  State<SlideToCancelWidget> createState() => _SlideToCancelWidgetState();
}

class _SlideToCancelWidgetState extends State<SlideToCancelWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<Offset> _animation;
  double _dragPosition = 0.0;
  final double _threshold = 100.0; // Drag threshold for complete fade

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(seconds: 3),
      vsync: this,
    )..repeat(reverse: true);

    _animation = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(-0.1, 0.0),
    ).animate(CurvedAnimation(
      parent: _controller,
      curve: Curves.easeInOut,
    ));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(SlideToCancelWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dragPosition != widget.dragPosition) {
      _dragPosition = widget.dragPosition;
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeColors = ZenoraThemeColors.of(context);
    // Calculate opacity based on drag position
    double opacity = (_threshold - _dragPosition.abs()) / _threshold;
    opacity = opacity.clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.only(left: 0.0),
      child: SizedBox(
        height: 55,
        width: widget.width,
        child: Opacity(
          opacity: opacity, // Apply dynamic opacity
          child: Center(
            child: Transform.translate(
              offset: Offset(_dragPosition, 0),
              child: SlideTransition(
                position: _animation,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final availableWidth = constraints.maxWidth;
                    final isCompact = availableWidth < 150;
                    final showArrow = availableWidth >= 150;
                    final label = isCompact ? 'Cancel' : 'Slide to cancel';
                    return SizedBox(
                      width: availableWidth,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (showArrow)
                            Icon(
                              Icons.arrow_back_ios,
                              size: 20,
                              color: themeColors.secondaryText,
                            ),
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: themeColors.secondaryText,
                                fontSize: isCompact ? 13 : 16,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
