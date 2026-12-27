import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/services/zenora_auto_download_coordinator.dart';
import 'package:telware_cross_platform/core/theme/dimensions.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_option_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_section.dart';
import 'package:telware_cross_platform/features/user/view/widget/settings_toggle_switch_widget.dart';
import 'package:telware_cross_platform/features/user/view/widget/toolbar_widget.dart';

class WifiMediaScreen extends ConsumerStatefulWidget {
  static const String route = '/data-and-storage/wifi';

  /// Retained for compatibility with existing route callers; all connections
  /// now share the same auto-download profile.
  final String network;

  const WifiMediaScreen({super.key, this.network = 'wifi'});

  @override
  ConsumerState<WifiMediaScreen> createState() => _WifiMediaScreenState();
}

class _WifiMediaScreenState extends ConsumerState<WifiMediaScreen> {
  bool enabled = true;
  bool photos = true;
  bool videos = true;
  bool files = true;
  bool gifs = true;
  bool videoNotes = true;
  bool voice = true;
  bool music = false;
  int preset = 0;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final settings =
        await ZenoraAutoDownloadCoordinator.instance.loadSettings();
    if (!mounted) return;
    setState(() {
      enabled = settings.enabled;
      photos = settings.mediaEnabled['photo'] ?? true;
      videos = settings.mediaEnabled['video'] ?? true;
      files = settings.mediaEnabled['file'] ?? true;
      gifs = settings.mediaEnabled['gif'] ?? true;
      videoNotes = settings.mediaEnabled['videoNote'] ?? true;
      voice = settings.mediaEnabled['voice'] ?? true;
      music = settings.mediaEnabled['music'] ?? false;
      preset = settings.preset;
    });
  }

  void _setEnabled(bool value) {
    setState(() => enabled = value);
    unawaited(ZenoraAutoDownloadCoordinator.instance.setEnabled(value));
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
        case 'voice':
          voice = value;
          break;
        case 'music':
          music = value;
          break;
      }
    });
    unawaited(
      ZenoraAutoDownloadCoordinator.instance.setMediaEnabled(key, value),
    );
  }

  Future<void> _resetSettings() async {
    await ZenoraAutoDownloadCoordinator.instance.resetSettings();
    await _loadSettings();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const ToolbarWidget(title: 'Automatic media download'),
      body: SingleChildScrollView(
        child: Column(
          children: [
            SettingsSection(
              title: 'Automatic downloads',
              settingsOptions: const [],
              actions: [
                SettingsToggleSwitchWidget(
                  text: 'Automatic media download',
                  subtext: enabled ? 'On' : 'Off',
                  isChecked: enabled,
                  onToggle: _setEnabled,
                  onTap: (_) {},
                  oneFunction: false,
                ),
              ],
            ),
            const SizedBox(height: Dimensions.sectionGaps),
            SettingsSection(
              title: 'Data usage',
              settingsOptions: const [],
              actions: [
                LowMediumHighSlider(
                  key: const ValueKey<String>('auto-download-unified-preset'),
                  initialValue: preset.toDouble(),
                  onChanged: (value) {
                    final next = value.round().clamp(0, 2).toInt();
                    setState(() => preset = next);
                    unawaited(
                      ZenoraAutoDownloadCoordinator.instance.setPreset(next),
                    );
                  },
                ),
              ],
              trailing:
                  'The same size limits apply on mobile data, Wi-Fi and roaming.',
            ),
            const SizedBox(height: Dimensions.sectionGaps),
            SettingsSection(
              title: 'Types of media',
              settingsOptions: const [],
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
                  text: 'Video Messages',
                  subtext: videoNotes ? 'On' : 'Off',
                  isChecked: videoNotes,
                  onToggle: (value) => _setMedia('videoNote', value),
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
                  text: 'Voice Messages',
                  subtext: voice ? 'On' : 'Off',
                  isChecked: voice,
                  onToggle: (value) => _setMedia('voice', value),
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
                ),
                SettingsToggleSwitchWidget(
                  text: 'Files',
                  subtext: files ? 'On' : 'Off',
                  isChecked: files,
                  onToggle: (value) => _setMedia('file', value),
                  onTap: (_) {},
                  oneFunction: false,
                ),
                SettingsOptionWidget(
                  text: 'Reset Auto-Download Settings',
                  color: Palette.error,
                  showDivider: false,
                  onTap: _resetSettings,
                ),
              ],
              trailing:
                  'Album items follow the Photos or Videos setting. Downloads pause only while the device is offline. Roaming is included and may incur data charges.',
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
        const Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text("Low"),
            Text("Medium"),
            Text("High"),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: Palette.primary,
            inactiveTrackColor: Palette.primary.withOpacity(0.3),
            thumbColor: Palette.primary,
            overlayColor: Palette.primary.withOpacity(0.2),
            valueIndicatorColor: Palette.primary,
            activeTickMarkColor: Palette.primary,
            inactiveTickMarkColor: Palette.primary.withOpacity(0.5),
            trackHeight: 4.0,
            tickMarkShape: _CustomTickMarkShape(
              tickMarkRadius: 5.0,
              borderColor: Palette.secondary,
            ),
            thumbShape: _CustomThumbShape(
              thumbRadius: 7.0,
              borderColor: Palette.secondary,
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
