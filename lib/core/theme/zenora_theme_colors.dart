import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

/// Theme tokens for the Telegram-style chat surfaces that need different
/// contrast rules in the Light and Dark themes.
@immutable
class ZenoraThemeColors extends ThemeExtension<ZenoraThemeColors> {
  const ZenoraThemeColors({
    required this.appBackground,
    required this.drawerBackground,
    required this.primaryAccent,
    required this.drawerHeaderBackground,
    required this.drawerText,
    required this.drawerSecondaryText,
    required this.drawerIcon,
    required this.composerSurface,
    required this.composerText,
    required this.composerSecondaryText,
    required this.chatWallpaperGradient,
    required this.chatPatternTint,
    required this.incomingBubble,
    required this.incomingText,
    required this.incomingMetadata,
    required this.outgoingBubbleGradient,
    required this.outgoingBubbleText,
    required this.outgoingMetadata,
    required this.incomingReplySurface,
    required this.outgoingReplySurface,
    required this.incomingReplyAccent,
    required this.outgoingReplyAccent,
    required this.incomingMediaButtonSurface,
    required this.outgoingMediaButtonSurface,
    required this.incomingMediaButtonIcon,
    required this.outgoingMediaButtonIcon,
    required this.incomingWaveform,
    required this.outgoingWaveform,
    required this.mediaProgressTrack,
    required this.mediaProgressFill,
    required this.outgoingMediaSurface,
    required this.incomingMediaSurface,
  });

  final Color appBackground;
  final Color drawerBackground;
  final Color primaryAccent;
  final Color drawerHeaderBackground;
  final Color drawerText;
  final Color drawerSecondaryText;
  final Color drawerIcon;
  final Color composerSurface;
  final Color composerText;
  final Color composerSecondaryText;
  final LinearGradient chatWallpaperGradient;
  final Color chatPatternTint;
  final Color incomingBubble;
  final Color incomingText;
  final Color incomingMetadata;
  final LinearGradient outgoingBubbleGradient;
  final Color outgoingBubbleText;
  final Color outgoingMetadata;
  final Color incomingReplySurface;
  final Color outgoingReplySurface;
  final Color incomingReplyAccent;
  final Color outgoingReplyAccent;
  final Color incomingMediaButtonSurface;
  final Color outgoingMediaButtonSurface;
  final Color incomingMediaButtonIcon;
  final Color outgoingMediaButtonIcon;
  final Color incomingWaveform;
  final Color outgoingWaveform;
  final Color mediaProgressTrack;
  final Color mediaProgressFill;
  final Color outgoingMediaSurface;
  final Color incomingMediaSurface;

  /// Semantic surfaces shared by profile, chat, menu and management UI.
  bool get isLight => appBackground.computeLuminance() > 0.5;
  Color get surface => composerSurface;
  Color get surfaceSecondary => drawerHeaderBackground;
  Color get elevatedSurface => drawerBackground;
  Color get primaryText => drawerText;
  Color get secondaryText => drawerSecondaryText;
  Color get primaryIcon => drawerIcon;
  Color get secondaryIcon => drawerSecondaryText;
  Color get divider => isLight ? const Color(0xFFE2E9EF) : Palette.quaternary;
  Color get inputBorder => isLight ? const Color(0xFFD4DEE7) : Palette.accentText.withOpacity(0.55);
  Color get skeletonBase => isLight ? const Color(0xFFE3EBF0) : Palette.quaternary.withOpacity(0.72);
  Color get skeletonHighlight => isLight ? const Color(0xFFF0F4F7) : Palette.secondary;
  Color get popupMenuSurface => isLight ? drawerBackground : Palette.secondary;
  Color get dialogSurface => elevatedSurface;
  Color get bottomSheetSurface => surface;
  Color get success => Palette.valid;
  Color get warning => const Color(0xFFE39A32);
  Color get error => Palette.error;
  Color get toastSurface => isLight ? const Color(0xFF263746) : Palette.trinary;
  Color get toastText => const Color(0xFFFFFFFF);
  Color get selectionSurface => primaryAccent.withOpacity(0.12);

  static const light = ZenoraThemeColors(
    appBackground: Color(0xFFEAF3F8),
    drawerBackground: Color(0xFFFFFFFF),
    primaryAccent: Color(0xFF2D7ED5),
    drawerHeaderBackground: Color(0xFFF0F5F8),
    drawerText: Color(0xFF17212B),
    drawerSecondaryText: Color(0xFF71808E),
    drawerIcon: Color(0xFF6B7A89),
    composerSurface: Color(0xFFFFFFFF),
    composerText: Color(0xFF17212B),
    composerSecondaryText: Color(0xFF71808E),
    chatWallpaperGradient: LinearGradient(
      colors: <Color>[
        Color(0xFFDCEBF5),
        Color(0xFFEAF3F8),
        Color(0xFFDDECF4),
      ],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
    chatPatternTint: Color(0x1298B9D5),
    incomingBubble: Color(0xFFFFFFFF),
    incomingText: Color(0xFF17212B),
    incomingMetadata: Color(0xFF8797A5),
    outgoingBubbleGradient: LinearGradient(
      colors: <Color>[
        Color(0xFFEFFFDE),
        Color(0xFFE8F9D7),
      ],
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
    ),
    outgoingBubbleText: Color(0xFF17212B),
    outgoingMetadata: Color(0xFF70B15C),
    incomingReplySurface: Color(0xFFF1F5F8),
    outgoingReplySurface: Color(0xFFDDF3CC),
    incomingReplyAccent: Color(0xFF2D7ED5),
    outgoingReplyAccent: Color(0xFF55AB4F),
    incomingMediaButtonSurface: Color(0xFF2D7ED5),
    outgoingMediaButtonSurface: Color(0xFFDDF3CC),
    incomingMediaButtonIcon: Color(0xFFFFFFFF),
    outgoingMediaButtonIcon: Color(0xFF55AB4F),
    incomingWaveform: Color(0xFF7F91A1),
    outgoingWaveform: Color(0xFF78C272),
    mediaProgressTrack: Color(0x337F91A1),
    mediaProgressFill: Color(0xFF5DB050),
    outgoingMediaSurface: Color(0xFFE4F6D8),
    incomingMediaSurface: Color(0x00000000),
  );

  static const dark = ZenoraThemeColors(
    appBackground: Palette.background,
    drawerBackground: Palette.background,
    primaryAccent: Palette.accent,
    drawerHeaderBackground: Palette.drawerHeader,
    drawerText: Palette.primaryText,
    drawerSecondaryText: Palette.accentText,
    drawerIcon: Palette.icons,
    composerSurface: Palette.trinary,
    composerText: Palette.primaryText,
    composerSecondaryText: Palette.accentText,
    chatWallpaperGradient: LinearGradient(
      colors: <Color>[
        Palette.background,
        Palette.background,
        Palette.background,
      ],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    ),
    chatPatternTint: Color(0xFF212D3B),
    incomingBubble: Palette.secondary,
    incomingText: Palette.primaryText,
    incomingMetadata: Palette.accentText,
    outgoingBubbleGradient: LinearGradient(
      colors: <Color>[
        Color(0xFF8B83E9),
        Color(0xFF607DEB),
        Color(0xFF398FE4),
      ],
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
    ),
    outgoingBubbleText: Color(0xFFFFFFFF),
    outgoingMetadata: Color(0xFFC7E6FF),
    incomingReplySurface: Color(0xFF263646),
    outgoingReplySurface: Color(0x1CFFFFFF),
    incomingReplyAccent: Palette.primary,
    outgoingReplyAccent: Color(0xFFFFFFFF),
    incomingMediaButtonSurface: Color(0xFFFFFFFF),
    outgoingMediaButtonSurface: Color(0xFFFFFFFF),
    incomingMediaButtonIcon: Palette.secondary,
    outgoingMediaButtonIcon: Palette.secondary,
    incomingWaveform: Color(0xFF9AAAB8),
    outgoingWaveform: Color(0xFFFFFFFF),
    mediaProgressTrack: Color(0x33FFFFFF),
    mediaProgressFill: Color(0xFF9DC6F3),
    outgoingMediaSurface: Color(0x5521163B),
    incomingMediaSurface: Color(0x00000000),
  );

  static ZenoraThemeColors of(BuildContext context) =>
      Theme.of(context).extension<ZenoraThemeColors>() ?? dark;

  @override
  ZenoraThemeColors copyWith({
    Color? appBackground,
    Color? drawerBackground,
    Color? primaryAccent,
    Color? drawerHeaderBackground,
    Color? drawerText,
    Color? drawerSecondaryText,
    Color? drawerIcon,
    Color? composerSurface,
    Color? composerText,
    Color? composerSecondaryText,
    LinearGradient? chatWallpaperGradient,
    Color? chatPatternTint,
    Color? incomingBubble,
    Color? incomingText,
    Color? incomingMetadata,
    LinearGradient? outgoingBubbleGradient,
    Color? outgoingBubbleText,
    Color? outgoingMetadata,
    Color? incomingReplySurface,
    Color? outgoingReplySurface,
    Color? incomingReplyAccent,
    Color? outgoingReplyAccent,
    Color? incomingMediaButtonSurface,
    Color? outgoingMediaButtonSurface,
    Color? incomingMediaButtonIcon,
    Color? outgoingMediaButtonIcon,
    Color? incomingWaveform,
    Color? outgoingWaveform,
    Color? mediaProgressTrack,
    Color? mediaProgressFill,
    Color? outgoingMediaSurface,
    Color? incomingMediaSurface,
  }) {
    return ZenoraThemeColors(
      appBackground: appBackground ?? this.appBackground,
      drawerBackground: drawerBackground ?? this.drawerBackground,
      primaryAccent: primaryAccent ?? this.primaryAccent,
      drawerHeaderBackground:
          drawerHeaderBackground ?? this.drawerHeaderBackground,
      drawerText: drawerText ?? this.drawerText,
      drawerSecondaryText: drawerSecondaryText ?? this.drawerSecondaryText,
      drawerIcon: drawerIcon ?? this.drawerIcon,
      composerSurface: composerSurface ?? this.composerSurface,
      composerText: composerText ?? this.composerText,
      composerSecondaryText:
          composerSecondaryText ?? this.composerSecondaryText,
      chatWallpaperGradient:
          chatWallpaperGradient ?? this.chatWallpaperGradient,
      chatPatternTint: chatPatternTint ?? this.chatPatternTint,
      incomingBubble: incomingBubble ?? this.incomingBubble,
      incomingText: incomingText ?? this.incomingText,
      incomingMetadata: incomingMetadata ?? this.incomingMetadata,
      outgoingBubbleGradient:
          outgoingBubbleGradient ?? this.outgoingBubbleGradient,
      outgoingBubbleText: outgoingBubbleText ?? this.outgoingBubbleText,
      outgoingMetadata: outgoingMetadata ?? this.outgoingMetadata,
      incomingReplySurface: incomingReplySurface ?? this.incomingReplySurface,
      outgoingReplySurface: outgoingReplySurface ?? this.outgoingReplySurface,
      incomingReplyAccent: incomingReplyAccent ?? this.incomingReplyAccent,
      outgoingReplyAccent: outgoingReplyAccent ?? this.outgoingReplyAccent,
      incomingMediaButtonSurface:
          incomingMediaButtonSurface ?? this.incomingMediaButtonSurface,
      outgoingMediaButtonSurface:
          outgoingMediaButtonSurface ?? this.outgoingMediaButtonSurface,
      incomingMediaButtonIcon:
          incomingMediaButtonIcon ?? this.incomingMediaButtonIcon,
      outgoingMediaButtonIcon:
          outgoingMediaButtonIcon ?? this.outgoingMediaButtonIcon,
      incomingWaveform: incomingWaveform ?? this.incomingWaveform,
      outgoingWaveform: outgoingWaveform ?? this.outgoingWaveform,
      mediaProgressTrack: mediaProgressTrack ?? this.mediaProgressTrack,
      mediaProgressFill: mediaProgressFill ?? this.mediaProgressFill,
      outgoingMediaSurface: outgoingMediaSurface ?? this.outgoingMediaSurface,
      incomingMediaSurface: incomingMediaSurface ?? this.incomingMediaSurface,
    );
  }

  @override
  ZenoraThemeColors lerp(
    covariant ThemeExtension<ZenoraThemeColors>? other,
    double t,
  ) {
    if (other is! ZenoraThemeColors) return this;
    return ZenoraThemeColors(
      appBackground: Color.lerp(appBackground, other.appBackground, t)!,
      drawerBackground: Color.lerp(drawerBackground, other.drawerBackground, t)!,
      primaryAccent: Color.lerp(primaryAccent, other.primaryAccent, t)!,
      drawerHeaderBackground:
          Color.lerp(drawerHeaderBackground, other.drawerHeaderBackground, t)!,
      drawerText: Color.lerp(drawerText, other.drawerText, t)!,
      drawerSecondaryText:
          Color.lerp(drawerSecondaryText, other.drawerSecondaryText, t)!,
      drawerIcon: Color.lerp(drawerIcon, other.drawerIcon, t)!,
      composerSurface: Color.lerp(composerSurface, other.composerSurface, t)!,
      composerText: Color.lerp(composerText, other.composerText, t)!,
      composerSecondaryText:
          Color.lerp(composerSecondaryText, other.composerSecondaryText, t)!,
      chatWallpaperGradient:
          t < 0.5 ? chatWallpaperGradient : other.chatWallpaperGradient,
      chatPatternTint: Color.lerp(chatPatternTint, other.chatPatternTint, t)!,
      incomingBubble: Color.lerp(incomingBubble, other.incomingBubble, t)!,
      incomingText: Color.lerp(incomingText, other.incomingText, t)!,
      incomingMetadata:
          Color.lerp(incomingMetadata, other.incomingMetadata, t)!,
      outgoingBubbleGradient:
          t < 0.5 ? outgoingBubbleGradient : other.outgoingBubbleGradient,
      outgoingBubbleText:
          Color.lerp(outgoingBubbleText, other.outgoingBubbleText, t)!,
      outgoingMetadata:
          Color.lerp(outgoingMetadata, other.outgoingMetadata, t)!,
      incomingReplySurface:
          Color.lerp(incomingReplySurface, other.incomingReplySurface, t)!,
      outgoingReplySurface:
          Color.lerp(outgoingReplySurface, other.outgoingReplySurface, t)!,
      incomingReplyAccent:
          Color.lerp(incomingReplyAccent, other.incomingReplyAccent, t)!,
      outgoingReplyAccent:
          Color.lerp(outgoingReplyAccent, other.outgoingReplyAccent, t)!,
      incomingMediaButtonSurface:
          Color.lerp(incomingMediaButtonSurface, other.incomingMediaButtonSurface, t)!,
      outgoingMediaButtonSurface:
          Color.lerp(outgoingMediaButtonSurface, other.outgoingMediaButtonSurface, t)!,
      incomingMediaButtonIcon:
          Color.lerp(incomingMediaButtonIcon, other.incomingMediaButtonIcon, t)!,
      outgoingMediaButtonIcon:
          Color.lerp(outgoingMediaButtonIcon, other.outgoingMediaButtonIcon, t)!,
      incomingWaveform:
          Color.lerp(incomingWaveform, other.incomingWaveform, t)!,
      outgoingWaveform:
          Color.lerp(outgoingWaveform, other.outgoingWaveform, t)!,
      mediaProgressTrack:
          Color.lerp(mediaProgressTrack, other.mediaProgressTrack, t)!,
      mediaProgressFill:
          Color.lerp(mediaProgressFill, other.mediaProgressFill, t)!,
      outgoingMediaSurface:
          Color.lerp(outgoingMediaSurface, other.outgoingMediaSurface, t)!,
      incomingMediaSurface:
          Color.lerp(incomingMediaSurface, other.incomingMediaSurface, t)!,
    );
  }
}
