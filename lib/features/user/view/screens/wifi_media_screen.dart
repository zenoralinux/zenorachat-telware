
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/services/zenora_auto_download_coordinator.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_section.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_toggle_switch_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/toolbar_widget.dart';

class WifiMediaScreen extends ConsumerStatefulWidget {
  static const String route = '/data-and-storage/wifi';

  final String network;

  const WifiMediaScreen({super.key, this.network = 'wifi'});

  @override
  ConsumerState<WifiMediaScreen> createState() => _WifiMediaScreenState();
}

class _WifiMediaScreenState extends ConsumerState<WifiMediaScreen> {
  bool photos = true;
  bool videos = true;
  bool files = true;
  bool gifs = true;
  bool videoNotes = true;
  bool music = false;
  int preset = 1;

  String get _networkLabel => switch (widget.network) {
        'mobile' => 'Mobile data',
        'roaming' => 'Roaming',
        _ => 'Wi-Fi',
      };

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final settings = await ZenoraAutoDownloadCoordinator.instance.loadSettings();
    if (!mounted) return;
    final media = settings.mediaForNetwork(widget.network);
    setState(() {
      photos = media['photo'] ?? true;
      videos = media['video'] ?? true;
      files = media['file'] ?? true;
      gifs = media['gif'] ?? true;
      videoNotes = media['videoNote'] ?? true;
      music = media['music'] ?? false;
      preset = settings.presets[widget.network] ??
          0;
    });
  }

  void _setMedia(String key, bool value) {
    setState(() {
      switch (key) {
        case 'photo':
          photos = value;
          break;
        case 'video':
          videos = value;
          break;
        case 'file':
          files = value;
          break;
        case 'gif':
          gifs = value;
          break;
        case 'videoNote':
          videoNotes = value;
          break;
        case 'music':
          music = value;
          break;
      }
    });
    unawaited(ZenoraAutoDownloadCoordinator.instance
        .setMediaEnabled(widget.network, key, value));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: ToolbarWidget(
        title: 'Automatic Download · ' + _networkLabel,
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            SettingsSection(
              title: 'Data usage',
              settingsOptions: [],
              actions: [
                LowMediumHighSlider(
                  key: ValueKey<String>('auto-download-preset-' + widget.network),
                  initialValue: preset.toDouble(),
                  onChanged: (value) {
                    final next = value.round().clamp(0, 2).toInt();
                    setState(() => preset = next);
                    unawaited(ZenoraAutoDownloadCoordinator.instance
                        .setPreset(widget.network, next));
                  },
                ),
              ],
            ),
            const SizedBox(height: Dimensions.sectionGaps),
            SettingsSection(
              title: 'Types of media',
              settingsOptions: [],
              actions: [
                SettingsToggleSwitchWidget(
                  text: 'Photos',
                  subtext: photos ? 'On' : 'Off',
                  isChecked: photos,
                  onToggle: (value) => _setMedia('photo', value),
                  onTap: (_) {},
                  oneFunction: false,
                ),
                SettingsToggleSwitchWidget(
                  text: 'Videos',
                  subtext: videos ? 'On' : 'Off',
                  isChecked: videos,
                  onToggle: (value) => _setMedia('video', value),
                  onTap: (_) {},
                  oneFunction: false,
                ),
                SettingsToggleSwitchWidget(
                  text: 'Files',
                  subtext: files ? 'On' : 'Off',
                  isChecked: files,
                  onToggle: (value) => _setMedia('file', value),
                  onTap: (_) {},
                  oneFunction: false,
                ),
                SettingsToggleSwitchWidget(
                  text: 'GIFs',
                  subtext: gifs ? 'On' : 'Off',
                  isChecked: gifs,
                  onToggle: (value) => _setMedia('gif', value),
                  onTap: (_) {},
                  oneFunction: false,
                ),
                SettingsToggleSwitchWidget(
                  text: 'Video Messages',
                  subtext: videoNotes ? 'On' : 'Off',
                  isChecked: videoNotes,
                  onToggle: (value) => _setMedia('videoNote', value),
                  onTap: (_) {},
                  oneFunction: false,
                ),
                SettingsToggleSwitchWidget(
                  text: 'Music',
                  subtext: music ? 'On' : 'Off',
                  isChecked: music,
                  onToggle: (value) => _setMedia('music', value),
                  onTap: (_) {},
                  oneFunction: false,
                  showDivider: false,
                ),
              ],
              trailing:
                  "Voice messages are automatically downloaded when this network profile is enabled.",
            ),
          ],
        ),
      ),
    );
  }
}

class LowMediumHighSlider extends StatefulWidget {
  final double initialValue;
  final ValueChanged<double>? onChanged;

  const LowMediumHighSlider({
    super.key,
    this.initialValue = 0,
    this.onChanged,
  });

  @override
  State<LowMediumHighSlider> createState() => _LowMediumHighSliderState();
}

class _LowMediumHighSliderState extends State<LowMediumHighSlider> {
  late double _currentValue;

  @override
  void initState() {
    super.initState();
    _currentValue = widget.initialValue.clamp(0, 2).toDouble();
  }

  @override
  void didUpdateWidget(covariant LowMediumHighSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialValue != widget.initialValue) {
      _currentValue = widget.initialValue.clamp(0, 2).toDouble();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text("Low"),
            Text("Medium"),
            Text("High"),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: ZenoraThemeColors.of(context).primaryAccent,
            inactiveTrackColor: ZenoraThemeColors.of(context).primaryAccent.withOpacity(0.3),
            thumbColor: ZenoraThemeColors.of(context).primaryAccent,
            overlayColor: ZenoraThemeColors.of(context).primaryAccent.withOpacity(0.2),
            valueIndicatorColor: ZenoraThemeColors.of(context).primaryAccent,
            activeTickMarkColor: ZenoraThemeColors.of(context).primaryAccent,
            inactiveTickMarkColor: ZenoraThemeColors.of(context).primaryAccent.withOpacity(0.5),
            trackHeight: 4.0,
            tickMarkShape: _CustomTickMarkShape(
              tickMarkRadius: 5.0,
              borderColor: ZenoraThemeColors.of(context).surface,
            ),
            thumbShape: _CustomThumbShape(
              thumbRadius: 7.0,
              borderColor: ZenoraThemeColors.of(context).surface,
            ),
          ),
          child: Slider(
            value: _currentValue,
            min: 0,
            max: 2,
            divisions: 2,
            onChanged: (value) {
              setState(() => _currentValue = value);
              widget.onChanged?.call(value);
            },
          ),
        ),
      ],
    );
  }
}

class _CustomTickMarkShape extends SliderTickMarkShape {
  final double tickMarkRadius;
  final Color borderColor;

  _CustomTickMarkShape({
    required this.tickMarkRadius,
    required this.borderColor,
  });

  @override
  Size getPreferredSize({
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
  }) => Size.fromRadius(tickMarkRadius);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required bool isEnabled,
    required TextDirection textDirection,
    required Offset thumbCenter,
  }) {
    final opacity = isEnabled ? 1.0 : 0.2;
    final borderPaint = Paint()
      ..color = borderColor.withOpacity(opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    final fillPaint = Paint()
      ..color = (sliderTheme.activeTickMarkColor ?? Colors.transparent)
          .withOpacity(opacity)
      ..style = PaintingStyle.fill;
    context.canvas.drawCircle(center, tickMarkRadius, fillPaint);
    context.canvas.drawCircle(center, tickMarkRadius, borderPaint);
  }
}

class _CustomThumbShape extends SliderComponentShape {
  final double thumbRadius;
  final Color borderColor;
  final double borderWidth;

  _CustomThumbShape({
    required this.thumbRadius,
    required this.borderColor,
    this.borderWidth = 2.0,
  });

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      Size.fromRadius(thumbRadius);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required Size sizeWithOverflow,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double textScaleFactor,
    required double value,
  }) {
    final borderPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = borderWidth;
    final fillPaint = Paint()
      ..color = sliderTheme.thumbColor ?? Colors.transparent
      ..style = PaintingStyle.fill;
    context.canvas.drawCircle(center, thumbRadius, fillPaint);
    context.canvas.drawCircle(center, thumbRadius, borderPaint);
  }
}
