import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:vector_math/vector_math_64.dart' show Matrix4;

import 'attachment_photo_edit_models.dart';

/// Renders the edit draft at preview or source resolution. The source file is
/// never mutated; all operations are composited only when the user sends it.
class AttachmentPhotoEditorService {
  AttachmentPhotoEditorService._();

  static const int _maxExportPixels = 24000000;
  static const int _maxExportDimension = 8192;

  static Future<ui.Image> decodeImage(String path) async {
    final file = File(path);
    if (!await file.exists() || await file.length() <= 0) {
      throw StateError('The selected photo is missing or empty.');
    }
    final codec = await ui.instantiateImageCodec(await file.readAsBytes());
    try {
      final frame = await codec.getNextFrame();
      return frame.image;
    } finally {
      codec.dispose();
    }
  }

  static Size transformedBounds(ui.Image image, AttachmentPhotoEditDraft draft) {
    final turns = draft.rotationQuarterTurns % 4;
    final quarterTurnWidth = turns.isOdd ? image.height : image.width;
    final quarterTurnHeight = turns.isOdd ? image.width : image.height;
    final angle = draft.straighten;
    final cosine = math.cos(angle).abs();
    final sine = math.sin(angle).abs();
    return Size(
      quarterTurnWidth * cosine + quarterTurnHeight * sine,
      quarterTurnWidth * sine + quarterTurnHeight * cosine,
    );
  }

  static Size outputSize(ui.Image image, AttachmentPhotoEditDraft draft) {
    final bounds = transformedBounds(image, draft);
    return Size(
      bounds.width * (draft.cropRight - draft.cropLeft),
      bounds.height * (draft.cropBottom - draft.cropTop),
    );
  }

  static ColorFilter? colorFilter(AttachmentPhotoEditDraft draft) {
    if (!draft.hasEdits ||
        (draft.brightness.abs() < .001 &&
            draft.contrast.abs() < .001 &&
            draft.saturation.abs() < .001 &&
            draft.exposure.abs() < .001 &&
            draft.temperature.abs() < .001 &&
            draft.tint.abs() < .001 &&
            draft.highlights.abs() < .001 &&
            draft.shadows.abs() < .001)) {
      return null;
    }

    final contrast = (1 + draft.contrast).clamp(.2, 2.5).toDouble();
    final saturation = (1 + draft.saturation).clamp(0, 2.2).toDouble();
    final exposure = math.pow(2, draft.exposure.clamp(-2, 2)).toDouble();
    final luminance = <double>[.2126, .7152, .0722];
    final inverseSaturation = 1 - saturation;
    final red = inverseSaturation * luminance[0];
    final green = inverseSaturation * luminance[1];
    final blue = inverseSaturation * luminance[2];
    final warmth = draft.temperature.clamp(-1, 1) * 24;
    final tint = draft.tint.clamp(-1, 1) * 18;
    final brightness = draft.brightness.clamp(-1, 1) * 255;
    final tone = (draft.highlights - draft.shadows).clamp(-1, 1) * 14;
    final offset = (128 * (1 - contrast)) +
        brightness +
        (exposure - 1) * 128 +
        tone;

    return ColorFilter.matrix(<double>[
      (red + saturation) * contrast * exposure,
      green * contrast * exposure,
      blue * contrast * exposure,
      0,
      offset + warmth,
      red * contrast * exposure,
      (green + saturation) * contrast * exposure,
      blue * contrast * exposure,
      0,
      offset + tint,
      red * contrast * exposure,
      green * contrast * exposure,
      (blue + saturation) * contrast * exposure,
      0,
      offset - warmth,
      0, 0, 0, 1, 0,
    ]);
  }

  static void paintDraft(
    Canvas canvas,
    Size size,
    ui.Image image,
    AttachmentPhotoEditDraft draft, {
    bool showCropOverlay = false,
    bool showLayerSelection = false,
  }) {
    if (size.isEmpty) return;
    final bounds = transformedBounds(image, draft);
    final cropCenter = Offset(
      (draft.cropLeft + draft.cropRight) * .5 * bounds.width - bounds.width * .5,
      (draft.cropTop + draft.cropBottom) * .5 * bounds.height - bounds.height * .5,
    );
    final scaleX = size.width /
        (showCropOverlay ? bounds.width : bounds.width * (draft.cropRight - draft.cropLeft));
    final scaleY = size.height /
        (showCropOverlay ? bounds.height : bounds.height * (draft.cropBottom - draft.cropTop));

    _drawTransformedImage(
      canvas,
      size,
      image,
      draft,
      scaleX,
      scaleY,
      cropCenter,
      showCropOverlay: showCropOverlay,
      paint: Paint()
        ..filterQuality = FilterQuality.high
        ..colorFilter = colorFilter(draft),
    );

    if (showCropOverlay) {
      _paintCropOverlay(canvas, size, draft);
      return;
    }

    for (final mask in draft.blurMasks) {
      final path = _blurMaskPath(mask, size);
      canvas.save();
      canvas.clipPath(path);
      _drawTransformedImage(
        canvas,
        size,
        image,
        draft,
        scaleX,
        scaleY,
        cropCenter,
        paint: Paint()
          ..filterQuality = FilterQuality.high
          ..colorFilter = colorFilter(draft)
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: mask.strength.clamp(1, 28).toDouble(),
            sigmaY: mask.strength.clamp(1, 28).toDouble(),
          ),
      );
      canvas.restore();
    }

    if (draft.fade > .001) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..color = Colors.white.withOpacity(draft.fade.clamp(0, 1) * .28)
          ..blendMode = BlendMode.softLight,
      );
    }
    if (draft.vignette > .001) {
      final rect = Offset.zero & size;
      canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.radial(
            rect.center,
            math.max(size.width, size.height) * .72,
            <Color>[
              Colors.transparent,
              Colors.black.withOpacity(draft.vignette.clamp(0, 1) * .72),
            ],
            const <double>[.48, 1],
          )
          ..blendMode = BlendMode.multiply,
      );
    }

    _paintStrokes(canvas, size, draft.strokes);
    _paintShapes(canvas, size, draft.shapeOverlays);
    _paintText(canvas, size, draft.textOverlays);
    _paintStickers(canvas, size, draft.stickerOverlays);
    if (showLayerSelection) {
      _paintLayerGuides(canvas, size, draft);
    }
  }

  static void _drawTransformedImage(
    Canvas canvas,
    Size size,
    ui.Image image,
    AttachmentPhotoEditDraft draft,
    double scaleX,
    double scaleY,
    Offset cropCenter, {
    bool showCropOverlay = false,
    required Paint paint,
  }) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    if (!showCropOverlay) {
      canvas.translate(-cropCenter.dx * scaleX, -cropCenter.dy * scaleY);
    }
    canvas.rotate(
      (draft.rotationQuarterTurns % 4) * math.pi / 2 + draft.straighten,
    );
    if (draft.mirrored) canvas.scale(-1, 1);
    canvas.scale(scaleX, scaleY);
    canvas.drawImage(
      image,
      Offset(-image.width / 2, -image.height / 2),
      paint,
    );
    canvas.restore();
  }

  static void _paintCropOverlay(
    Canvas canvas,
    Size size,
    AttachmentPhotoEditDraft draft,
  ) {
    final rect = Rect.fromLTRB(
      draft.cropLeft * size.width,
      draft.cropTop * size.height,
      draft.cropRight * size.width,
      draft.cropBottom * size.height,
    );
    final shade = Paint()..color = Colors.black.withOpacity(.62);
    canvas.drawRect(Rect.fromLTRB(0, 0, size.width, rect.top), shade);
    canvas.drawRect(Rect.fromLTRB(0, rect.bottom, size.width, size.height), shade);
    canvas.drawRect(Rect.fromLTRB(0, rect.top, rect.left, rect.bottom), shade);
    canvas.drawRect(Rect.fromLTRB(rect.right, rect.top, size.width, rect.bottom), shade);

    final grid = Paint()
      ..color = Colors.white.withOpacity(.45)
      ..strokeWidth = 1;
    for (var index = 1; index < 3; index++) {
      final x = rect.left + rect.width * index / 3;
      final y = rect.top + rect.height * index / 3;
      canvas.drawLine(Offset(x, rect.top), Offset(x, rect.bottom), grid);
      canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), grid);
    }
    canvas.drawRect(
      rect,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );
    final handle = Paint()..color = Colors.white;
    for (final point in <Offset>[
      rect.topLeft,
      rect.topRight,
      rect.bottomLeft,
      rect.bottomRight,
    ]) {
      canvas.drawCircle(point, 7, handle);
    }
    canvas.drawCircle(rect.center, 4, handle);
  }

  static Path _blurMaskPath(AttachmentPhotoBlurMask mask, Size size) {
    final center = Offset(mask.center.x * size.width, mask.center.y * size.height);
    final width = mask.width * size.width;
    final height = mask.height * size.height;
    final path = Path();
    if (mask.type == AttachmentPhotoBlurType.radial) {
      path.addOval(Rect.fromCenter(center: center, width: width, height: height));
    } else if (mask.type == AttachmentPhotoBlurType.linear) {
      final rect = Rect.fromCenter(center: center, width: width, height: height);
      path.addRect(rect);
      final transform = Matrix4.identity()
        ..translate(center.dx, center.dy)
        ..rotateZ(mask.rotation)
        ..translate(-center.dx, -center.dy);
      return path.transform(transform.storage);
    } else {
      if (mask.points.isEmpty) {
        path.addOval(Rect.fromCenter(center: center, width: width, height: height));
      } else {
        path.moveTo(mask.points.first.x * size.width, mask.points.first.y * size.height);
        for (final point in mask.points.skip(1)) {
          path.lineTo(point.x * size.width, point.y * size.height);
        }
        path.close();
      }
    }
    return path;
  }

  static void _paintStrokes(
    Canvas canvas,
    Size size,
    List<AttachmentPhotoStroke> strokes,
  ) {
    if (strokes.isEmpty) return;
    canvas.saveLayer(Offset.zero & size, Paint());
    for (final stroke in strokes) {
      if (stroke.points.isEmpty) continue;
      final points = stroke.points;
      final path = Path()
        ..moveTo(points.first.x * size.width, points.first.y * size.height);
      if (points.length == 1) {
        path.lineTo(points.first.x * size.width + .01, points.first.y * size.height + .01);
      } else if (stroke.smoothing <= .01 || points.length < 3) {
        for (final point in points.skip(1)) {
          path.lineTo(point.x * size.width, point.y * size.height);
        }
      } else {
        for (var index = 1; index < points.length - 1; index++) {
          final current = points[index];
          final next = points[index + 1];
          final midpoint = Offset(
            (current.x + next.x) * .5 * size.width,
            (current.y + next.y) * .5 * size.height,
          );
          path.quadraticBezierTo(
            current.x * size.width,
            current.y * size.height,
            midpoint.dx,
            midpoint.dy,
          );
        }
        final last = points.last;
        path.lineTo(last.x * size.width, last.y * size.height);
      }

      final color = Color(stroke.colorValue);
      final width = math.max(1.0, stroke.width * size.shortestSide);
      if (stroke.type == AttachmentPhotoBrushType.eraser) {
        canvas.drawPath(
          path,
          Paint()
            ..blendMode = BlendMode.clear
            ..style = PaintingStyle.stroke
            ..strokeWidth = width * 2.2
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
        continue;
      }
      if (stroke.type == AttachmentPhotoBrushType.neon) {
        canvas.drawPath(
          path,
          Paint()
            ..color = color.withOpacity(.8)
            ..style = PaintingStyle.stroke
            ..strokeWidth = width * 2.2
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = stroke.type == AttachmentPhotoBrushType.marker
              ? color.withOpacity(.42)
              : color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke.type == AttachmentPhotoBrushType.marker
              ? width * 2.1
              : width
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
    canvas.restore();
  }

  static void _paintShapes(
    Canvas canvas,
    Size size,
    List<AttachmentPhotoShapeOverlay> shapes,
  ) {
    for (final shape in shapes) {
      final start = Offset(shape.start.x * size.width, shape.start.y * size.height);
      final end = Offset(shape.end.x * size.width, shape.end.y * size.height);
      final rect = Rect.fromPoints(start, end);
      final color = Color(shape.colorValue);
      final paint = Paint()
        ..color = color
        ..strokeWidth = math.max(1, shape.strokeWidth * size.shortestSide).toDouble()
        ..style = shape.filled ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      switch (shape.type) {
        case AttachmentPhotoShapeType.line:
          canvas.drawLine(start, end, paint);
          break;
        case AttachmentPhotoShapeType.arrow:
          _drawArrow(canvas, start, end, paint);
          break;
        case AttachmentPhotoShapeType.rectangle:
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, const Radius.circular(7)),
            paint,
          );
          break;
        case AttachmentPhotoShapeType.ellipse:
          canvas.drawOval(rect, paint);
          break;
        case AttachmentPhotoShapeType.star:
          canvas.drawPath(_starPath(rect), paint);
          break;
        case AttachmentPhotoShapeType.speechBubble:
          canvas.drawPath(_speechBubblePath(rect), paint);
          break;
      }
    }
  }

  static void _drawArrow(Canvas canvas, Offset start, Offset end, Paint paint) {
    canvas.drawLine(start, end, paint);
    final direction = end - start;
    if (direction.distance < 1) return;
    final angle = math.atan2(direction.dy, direction.dx);
    final head = math.max(10, paint.strokeWidth * 4).toDouble();
    final left = Offset(
      end.dx - head * math.cos(angle - math.pi / 6),
      end.dy - head * math.sin(angle - math.pi / 6),
    );
    final right = Offset(
      end.dx - head * math.cos(angle + math.pi / 6),
      end.dy - head * math.sin(angle + math.pi / 6),
    );
    final path = Path()
      ..moveTo(left.dx, left.dy)
      ..lineTo(end.dx, end.dy)
      ..lineTo(right.dx, right.dy);
    canvas.drawPath(path, paint);
  }

  static Path _starPath(Rect rect) {
    final center = rect.center;
    final outer = math.min(rect.width, rect.height).toDouble() * .5;
    final inner = outer * .42;
    final path = Path();
    for (var index = 0; index < 10; index++) {
      final radius = index.isEven ? outer : inner;
      final angle = -math.pi / 2 + index * math.pi / 5;
      final point = Offset(
        center.dx + math.cos(angle) * radius,
        center.dy + math.sin(angle) * radius,
      );
      if (index == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    return path..close();
  }

  static Path _speechBubblePath(Rect rect) {
    final bubble = RRect.fromRectAndRadius(
      Rect.fromLTWH(rect.left, rect.top, rect.width, rect.height * .78),
      const Radius.circular(12),
    );
    return Path()
      ..addRRect(bubble)
      ..moveTo(rect.left + rect.width * .2, rect.top + rect.height * .78)
      ..lineTo(rect.left + rect.width * .12, rect.bottom)
      ..lineTo(rect.left + rect.width * .43, rect.top + rect.height * .78)
      ..close();
  }

  static void _paintText(
    Canvas canvas,
    Size size,
    List<AttachmentPhotoTextOverlay> overlays,
  ) {
    for (final overlay in overlays) {
      final align = switch (overlay.align) {
        AttachmentPhotoTextAlign.left => TextAlign.left,
        AttachmentPhotoTextAlign.center => TextAlign.center,
        AttachmentPhotoTextAlign.right => TextAlign.right,
      };
      final textPainter = TextPainter(
        text: TextSpan(
          text: overlay.text,
          style: TextStyle(
            color: Color(overlay.colorValue),
            fontSize: overlay.fontSize * size.shortestSide * overlay.scale,
            fontFamily: overlay.fontFamily,
            fontWeight: overlay.bold ? FontWeight.w800 : FontWeight.w400,
            fontStyle: overlay.italic ? FontStyle.italic : FontStyle.normal,
            shadows: const <Shadow>[
              Shadow(color: Colors.black87, blurRadius: 4, offset: Offset(1, 2)),
            ],
          ),
        ),
        textDirection: overlay.text.runes.any(
          (rune) => rune >= 0x0590 && rune <= 0x08FF,
        ) ? TextDirection.rtl : TextDirection.ltr,
        textAlign: align,
      )..layout(maxWidth: size.width * .86);

      canvas.save();
      canvas.translate(overlay.x * size.width, overlay.y * size.height);
      canvas.rotate(overlay.rotation);
      final backgroundRect = Rect.fromCenter(
        center: Offset.zero,
        width: textPainter.width + 20,
        height: textPainter.height + 12,
      );
      if (overlay.background == AttachmentPhotoTextBackground.solid ||
          overlay.background == AttachmentPhotoTextBackground.rounded) {
        final background = Paint()..color = Color(overlay.backgroundColorValue);
        if (overlay.background == AttachmentPhotoTextBackground.rounded) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(backgroundRect, const Radius.circular(7)),
            background,
          );
        } else {
          canvas.drawRect(backgroundRect, background);
        }
      } else if (overlay.background == AttachmentPhotoTextBackground.outline) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(backgroundRect, const Radius.circular(7)),
          Paint()
            ..color = Color(overlay.colorValue)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
      textPainter.paint(
        canvas,
        Offset(-textPainter.width / 2, -textPainter.height / 2),
      );
      canvas.restore();
    }
  }

  static void _paintStickers(
    Canvas canvas,
    Size size,
    List<AttachmentPhotoStickerOverlay> overlays,
  ) {
    for (final overlay in overlays) {
      final painter = TextPainter(
        text: TextSpan(
          text: overlay.emoji,
          style: TextStyle(fontSize: overlay.size * size.shortestSide),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas.save();
      canvas.translate(overlay.x * size.width, overlay.y * size.height);
      canvas.rotate(overlay.rotation);
      painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
      canvas.restore();
    }
  }

  static void _paintLayerGuides(
    Canvas canvas,
    Size size,
    AttachmentPhotoEditDraft draft,
  ) {
    final paint = Paint()
      ..color = Colors.white.withOpacity(.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final overlay in draft.textOverlays) {
      final center = Offset(overlay.x * size.width, overlay.y * size.height);
      canvas.drawCircle(center, 5, paint);
    }
    for (final overlay in draft.stickerOverlays) {
      final center = Offset(overlay.x * size.width, overlay.y * size.height);
      canvas.drawCircle(center, 7, paint);
    }
  }

  static Future<File> export({
    required String inputPath,
    required AttachmentPhotoEditDraft draft,
  }) async {
    if (!draft.isValid) {
      throw ArgumentError('The photo crop area is invalid.');
    }
    if (!draft.hasEdits) return File(inputPath);

    final source = await decodeImage(inputPath);
    try {
      final requested = outputSize(source, draft);
      final requestedPixels = requested.width * requested.height;
      var scale = 1.0;
      if (requestedPixels > _maxExportPixels) {
        scale = math.sqrt(_maxExportPixels / requestedPixels);
      }
      scale = math.min(
        scale,
        _maxExportDimension / math.max(requested.width, requested.height),
      ).clamp(.01, 1).toDouble();

      final width = math.max(1, (requested.width * scale).round()).toInt();
      final height = math.max(1, (requested.height * scale).round()).toInt();
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(
        recorder,
        Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      );
      paintDraft(canvas, Size(width.toDouble(), height.toDouble()), source, draft);
      final picture = recorder.endRecording();
      final rendered = await picture.toImage(width, height);
      picture.dispose();
      try {
        final data = await rendered.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) throw StateError('Could not encode the edited photo.');
        final pngBytes = data.buffer.asUint8List();
        final extension = inputPath.toLowerCase();
        final keepJpeg = extension.endsWith('.jpg') || extension.endsWith('.jpeg');
        final directory = await getTemporaryDirectory();
        final outputDirectory = Directory('${directory.path}/zenora-photo-editor');
        await outputDirectory.create(recursive: true);
        final id = DateTime.now().microsecondsSinceEpoch;
        final output = File(
          '${outputDirectory.path}/photo-$id.${keepJpeg ? 'jpg' : 'png'}',
        );
        if (keepJpeg) {
          final decoded = img.decodePng(pngBytes);
          if (decoded == null) throw StateError('Could not decode the rendered photo.');
          await output.writeAsBytes(img.encodeJpg(decoded, quality: 94), flush: true);
        } else {
          await output.writeAsBytes(pngBytes, flush: true);
        }
        if (await output.length() <= 0) {
          throw StateError('The edited photo export is empty.');
        }
        return output;
      } finally {
        rendered.dispose();
      }
    } finally {
      source.dispose();
    }
  }
}
