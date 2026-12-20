import 'package:flutter/foundation.dart';

enum AttachmentPhotoBrushType { pen, marker, neon, eraser }

enum AttachmentPhotoShapeType {
  line,
  arrow,
  rectangle,
  ellipse,
  star,
  speechBubble,
}

enum AttachmentPhotoBlurType { radial, linear, brush }

enum AttachmentPhotoTextBackground { none, solid, rounded, outline }

enum AttachmentPhotoTextAlign { left, center, right }

@immutable
class AttachmentPhotoPoint {
  const AttachmentPhotoPoint(this.x, this.y);

  final double x;
  final double y;

  AttachmentPhotoPoint copyWith({double? x, double? y}) =>
      AttachmentPhotoPoint(x ?? this.x, y ?? this.y);
}

@immutable
class AttachmentPhotoStroke {
  const AttachmentPhotoStroke({
    required this.points,
    required this.colorValue,
    required this.width,
    this.type = AttachmentPhotoBrushType.pen,
    this.smoothing = .55,
  });

  final List<AttachmentPhotoPoint> points;
  final int colorValue;
  final double width;
  final AttachmentPhotoBrushType type;
  final double smoothing;

  AttachmentPhotoStroke copyWith({
    List<AttachmentPhotoPoint>? points,
    int? colorValue,
    double? width,
    AttachmentPhotoBrushType? type,
    double? smoothing,
  }) {
    return AttachmentPhotoStroke(
      points: points ?? this.points,
      colorValue: colorValue ?? this.colorValue,
      width: width ?? this.width,
      type: type ?? this.type,
      smoothing: smoothing ?? this.smoothing,
    );
  }
}

@immutable
class AttachmentPhotoTextOverlay {
  const AttachmentPhotoTextOverlay({
    required this.text,
    required this.x,
    required this.y,
    required this.colorValue,
    required this.fontSize,
    this.fontFamily = 'Roboto',
    this.background = AttachmentPhotoTextBackground.none,
    this.backgroundColorValue = 0x99000000,
    this.align = AttachmentPhotoTextAlign.center,
    this.scale = 1,
    this.rotation = 0,
    this.bold = true,
    this.italic = false,
  });

  final String text;
  final double x;
  final double y;
  final int colorValue;
  final double fontSize;
  final String fontFamily;
  final AttachmentPhotoTextBackground background;
  final int backgroundColorValue;
  final AttachmentPhotoTextAlign align;
  final double scale;
  final double rotation;
  final bool bold;
  final bool italic;

  AttachmentPhotoTextOverlay copyWith({
    String? text,
    double? x,
    double? y,
    int? colorValue,
    double? fontSize,
    String? fontFamily,
    AttachmentPhotoTextBackground? background,
    int? backgroundColorValue,
    AttachmentPhotoTextAlign? align,
    double? scale,
    double? rotation,
    bool? bold,
    bool? italic,
  }) {
    return AttachmentPhotoTextOverlay(
      text: text ?? this.text,
      x: x ?? this.x,
      y: y ?? this.y,
      colorValue: colorValue ?? this.colorValue,
      fontSize: fontSize ?? this.fontSize,
      fontFamily: fontFamily ?? this.fontFamily,
      background: background ?? this.background,
      backgroundColorValue: backgroundColorValue ?? this.backgroundColorValue,
      align: align ?? this.align,
      scale: scale ?? this.scale,
      rotation: rotation ?? this.rotation,
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
    );
  }
}

@immutable
class AttachmentPhotoStickerOverlay {
  const AttachmentPhotoStickerOverlay({
    required this.emoji,
    required this.x,
    required this.y,
    required this.size,
    this.rotation = 0,
  });

  final String emoji;
  final double x;
  final double y;
  final double size;
  final double rotation;

  AttachmentPhotoStickerOverlay copyWith({
    String? emoji,
    double? x,
    double? y,
    double? size,
    double? rotation,
  }) {
    return AttachmentPhotoStickerOverlay(
      emoji: emoji ?? this.emoji,
      x: x ?? this.x,
      y: y ?? this.y,
      size: size ?? this.size,
      rotation: rotation ?? this.rotation,
    );
  }
}

@immutable
class AttachmentPhotoShapeOverlay {
  const AttachmentPhotoShapeOverlay({
    required this.type,
    required this.start,
    required this.end,
    required this.colorValue,
    required this.strokeWidth,
    this.filled = false,
  });

  final AttachmentPhotoShapeType type;
  final AttachmentPhotoPoint start;
  final AttachmentPhotoPoint end;
  final int colorValue;
  final double strokeWidth;
  final bool filled;

  AttachmentPhotoShapeOverlay copyWith({
    AttachmentPhotoShapeType? type,
    AttachmentPhotoPoint? start,
    AttachmentPhotoPoint? end,
    int? colorValue,
    double? strokeWidth,
    bool? filled,
  }) {
    return AttachmentPhotoShapeOverlay(
      type: type ?? this.type,
      start: start ?? this.start,
      end: end ?? this.end,
      colorValue: colorValue ?? this.colorValue,
      strokeWidth: strokeWidth ?? this.strokeWidth,
      filled: filled ?? this.filled,
    );
  }
}

@immutable
class AttachmentPhotoBlurMask {
  const AttachmentPhotoBlurMask({
    required this.type,
    required this.center,
    required this.width,
    required this.height,
    this.strength = 10,
    this.rotation = 0,
    this.points = const <AttachmentPhotoPoint>[],
  });

  final AttachmentPhotoBlurType type;
  final AttachmentPhotoPoint center;
  final double width;
  final double height;
  final double strength;
  final double rotation;
  final List<AttachmentPhotoPoint> points;

  AttachmentPhotoBlurMask copyWith({
    AttachmentPhotoBlurType? type,
    AttachmentPhotoPoint? center,
    double? width,
    double? height,
    double? strength,
    double? rotation,
    List<AttachmentPhotoPoint>? points,
  }) {
    return AttachmentPhotoBlurMask(
      type: type ?? this.type,
      center: center ?? this.center,
      width: width ?? this.width,
      height: height ?? this.height,
      strength: strength ?? this.strength,
      rotation: rotation ?? this.rotation,
      points: points ?? this.points,
    );
  }
}

@immutable
class AttachmentPhotoEditDraft {
  const AttachmentPhotoEditDraft({
    this.cropLeft = 0,
    this.cropTop = 0,
    this.cropRight = 1,
    this.cropBottom = 1,
    this.rotationQuarterTurns = 0,
    this.mirrored = false,
    this.straighten = 0,
    this.brightness = 0,
    this.contrast = 0,
    this.saturation = 0,
    this.exposure = 0,
    this.temperature = 0,
    this.tint = 0,
    this.highlights = 0,
    this.shadows = 0,
    this.fade = 0,
    this.vignette = 0,
    this.strokes = const <AttachmentPhotoStroke>[],
    this.textOverlays = const <AttachmentPhotoTextOverlay>[],
    this.stickerOverlays = const <AttachmentPhotoStickerOverlay>[],
    this.shapeOverlays = const <AttachmentPhotoShapeOverlay>[],
    this.blurMasks = const <AttachmentPhotoBlurMask>[],
  });

  final double cropLeft;
  final double cropTop;
  final double cropRight;
  final double cropBottom;
  final int rotationQuarterTurns;
  final bool mirrored;
  final double straighten;
  final double brightness;
  final double contrast;
  final double saturation;
  final double exposure;
  final double temperature;
  final double tint;
  final double highlights;
  final double shadows;
  final double fade;
  final double vignette;
  final List<AttachmentPhotoStroke> strokes;
  final List<AttachmentPhotoTextOverlay> textOverlays;
  final List<AttachmentPhotoStickerOverlay> stickerOverlays;
  final List<AttachmentPhotoShapeOverlay> shapeOverlays;
  final List<AttachmentPhotoBlurMask> blurMasks;

  bool get isValid =>
      cropLeft.isFinite &&
      cropTop.isFinite &&
      cropRight.isFinite &&
      cropBottom.isFinite &&
      cropLeft >= 0 &&
      cropTop >= 0 &&
      cropRight <= 1 &&
      cropBottom <= 1 &&
      cropRight - cropLeft >= .05 &&
      cropBottom - cropTop >= .05 &&
      straighten.isFinite;

  bool get hasEdits =>
      cropLeft > .001 ||
      cropTop > .001 ||
      cropRight < .999 ||
      cropBottom < .999 ||
      rotationQuarterTurns % 4 != 0 ||
      mirrored ||
      straighten.abs() > .001 ||
      brightness.abs() > .001 ||
      contrast.abs() > .001 ||
      saturation.abs() > .001 ||
      exposure.abs() > .001 ||
      temperature.abs() > .001 ||
      tint.abs() > .001 ||
      highlights.abs() > .001 ||
      shadows.abs() > .001 ||
      fade.abs() > .001 ||
      vignette.abs() > .001 ||
      strokes.isNotEmpty ||
      textOverlays.isNotEmpty ||
      stickerOverlays.isNotEmpty ||
      shapeOverlays.isNotEmpty ||
      blurMasks.isNotEmpty;

  AttachmentPhotoEditDraft copyWith({
    double? cropLeft,
    double? cropTop,
    double? cropRight,
    double? cropBottom,
    int? rotationQuarterTurns,
    bool? mirrored,
    double? straighten,
    double? brightness,
    double? contrast,
    double? saturation,
    double? exposure,
    double? temperature,
    double? tint,
    double? highlights,
    double? shadows,
    double? fade,
    double? vignette,
    List<AttachmentPhotoStroke>? strokes,
    List<AttachmentPhotoTextOverlay>? textOverlays,
    List<AttachmentPhotoStickerOverlay>? stickerOverlays,
    List<AttachmentPhotoShapeOverlay>? shapeOverlays,
    List<AttachmentPhotoBlurMask>? blurMasks,
  }) {
    return AttachmentPhotoEditDraft(
      cropLeft: cropLeft ?? this.cropLeft,
      cropTop: cropTop ?? this.cropTop,
      cropRight: cropRight ?? this.cropRight,
      cropBottom: cropBottom ?? this.cropBottom,
      rotationQuarterTurns: rotationQuarterTurns ?? this.rotationQuarterTurns,
      mirrored: mirrored ?? this.mirrored,
      straighten: straighten ?? this.straighten,
      brightness: brightness ?? this.brightness,
      contrast: contrast ?? this.contrast,
      saturation: saturation ?? this.saturation,
      exposure: exposure ?? this.exposure,
      temperature: temperature ?? this.temperature,
      tint: tint ?? this.tint,
      highlights: highlights ?? this.highlights,
      shadows: shadows ?? this.shadows,
      fade: fade ?? this.fade,
      vignette: vignette ?? this.vignette,
      strokes: strokes ?? this.strokes,
      textOverlays: textOverlays ?? this.textOverlays,
      stickerOverlays: stickerOverlays ?? this.stickerOverlays,
      shapeOverlays: shapeOverlays ?? this.shapeOverlays,
      blurMasks: blurMasks ?? this.blurMasks,
    );
  }

  static const AttachmentPhotoEditDraft empty = AttachmentPhotoEditDraft();
}
