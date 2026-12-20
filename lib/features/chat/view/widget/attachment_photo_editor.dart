import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

@immutable
class AttachmentPhotoPoint {
  const AttachmentPhotoPoint(this.x, this.y);

  final double x;
  final double y;
}

@immutable
class AttachmentPhotoStroke {
  const AttachmentPhotoStroke({
    required this.points,
    required this.colorValue,
    required this.width,
  });

  final List<AttachmentPhotoPoint> points;
  final int colorValue;
  final double width;

  AttachmentPhotoStroke copyWith({List<AttachmentPhotoPoint>? points}) {
    return AttachmentPhotoStroke(
      points: points ?? this.points,
      colorValue: colorValue,
      width: width,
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
  });

  final String text;
  final double x;
  final double y;
  final int colorValue;
  final double fontSize;
}

@immutable
class AttachmentPhotoStickerOverlay {
  const AttachmentPhotoStickerOverlay({
    required this.emoji,
    required this.x,
    required this.y,
    required this.size,
  });

  final String emoji;
  final double x;
  final double y;
  final double size;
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
    this.brightness = 0,
    this.contrast = 0,
    this.saturation = 0,
    this.strokes = const <AttachmentPhotoStroke>[],
    this.textOverlays = const <AttachmentPhotoTextOverlay>[],
    this.stickerOverlays = const <AttachmentPhotoStickerOverlay>[],
  });

  final double cropLeft;
  final double cropTop;
  final double cropRight;
  final double cropBottom;
  final int rotationQuarterTurns;
  final bool mirrored;
  final double brightness;
  final double contrast;
  final double saturation;
  final List<AttachmentPhotoStroke> strokes;
  final List<AttachmentPhotoTextOverlay> textOverlays;
  final List<AttachmentPhotoStickerOverlay> stickerOverlays;

  bool get isValid =>
      cropLeft >= 0 &&
      cropTop >= 0 &&
      cropRight <= 1 &&
      cropBottom <= 1 &&
      cropRight - cropLeft >= .05 &&
      cropBottom - cropTop >= .05;

  bool get hasEdits =>
      cropLeft > .001 ||
      cropTop > .001 ||
      cropRight < .999 ||
      cropBottom < .999 ||
      rotationQuarterTurns % 4 != 0 ||
      mirrored ||
      brightness.abs() > .001 ||
      contrast.abs() > .001 ||
      saturation.abs() > .001 ||
      strokes.isNotEmpty ||
      textOverlays.isNotEmpty ||
      stickerOverlays.isNotEmpty;

  AttachmentPhotoEditDraft copyWith({
    double? cropLeft,
    double? cropTop,
    double? cropRight,
    double? cropBottom,
    int? rotationQuarterTurns,
    bool? mirrored,
    double? brightness,
    double? contrast,
    double? saturation,
    List<AttachmentPhotoStroke>? strokes,
    List<AttachmentPhotoTextOverlay>? textOverlays,
    List<AttachmentPhotoStickerOverlay>? stickerOverlays,
  }) {
    return AttachmentPhotoEditDraft(
      cropLeft: cropLeft ?? this.cropLeft,
      cropTop: cropTop ?? this.cropTop,
      cropRight: cropRight ?? this.cropRight,
      cropBottom: cropBottom ?? this.cropBottom,
      rotationQuarterTurns: rotationQuarterTurns ?? this.rotationQuarterTurns,
      mirrored: mirrored ?? this.mirrored,
      brightness: brightness ?? this.brightness,
      contrast: contrast ?? this.contrast,
      saturation: saturation ?? this.saturation,
      strokes: strokes ?? this.strokes,
      textOverlays: textOverlays ?? this.textOverlays,
      stickerOverlays: stickerOverlays ?? this.stickerOverlays,
    );
  }

  static const AttachmentPhotoEditDraft empty = AttachmentPhotoEditDraft();
}

class AttachmentPhotoEditorService {
  AttachmentPhotoEditorService._();

  static Future<ui.Image> decodeImage(String path) async {
    final file = File(path);
    if (!await file.exists() || await file.length() <= 0) {
      throw StateError('The selected photo is missing or empty.');
    }
    final bytes = await file.readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      final frame = await codec.getNextFrame();
      return frame.image;
    } finally {
      codec.dispose();
    }
  }

  static Size outputSize(ui.Image image, AttachmentPhotoEditDraft draft) {
    final oddTurn = draft.rotationQuarterTurns.abs().isOdd;
    final rotatedWidth = (oddTurn ? image.height : image.width).toDouble();
    final rotatedHeight = (oddTurn ? image.width : image.height).toDouble();
    return Size(
      rotatedWidth * (draft.cropRight - draft.cropLeft),
      rotatedHeight * (draft.cropBottom - draft.cropTop),
    );
  }

  static ColorFilter? colorFilter(AttachmentPhotoEditDraft draft) {
    if (draft.brightness.abs() < .001 &&
        draft.contrast.abs() < .001 &&
        draft.saturation.abs() < .001) {
      return null;
    }

    final contrast = (1 + draft.contrast).clamp(.25, 2.25).toDouble();
    final saturation = (1 + draft.saturation).clamp(0, 2).toDouble();
    final brightness = draft.brightness.clamp(-1, 1).toDouble() * 255;
    const red = .2126;
    const green = .7152;
    const blue = .0722;
    final inverseSaturation = 1 - saturation;

    final r = inverseSaturation * red;
    final g = inverseSaturation * green;
    final b = inverseSaturation * blue;
    final offset = 128 * (1 - contrast) + brightness;

    return ColorFilter.matrix(<double>[
      (r + saturation) * contrast, g * contrast, b * contrast, 0, offset,
      r * contrast, (g + saturation) * contrast, b * contrast, 0, offset,
      r * contrast, g * contrast, (b + saturation) * contrast, 0, offset,
      0, 0, 0, 1, 0,
    ]);
  }

  static void paintDraft(
    Canvas canvas,
    Size size,
    ui.Image image,
    AttachmentPhotoEditDraft draft, {
    bool showCropOverlay = false,
  }) {
    final oddTurn = draft.rotationQuarterTurns.abs().isOdd;
    final rotatedWidth = (oddTurn ? image.height : image.width).toDouble();
    final rotatedHeight = (oddTurn ? image.width : image.height).toDouble();
    final cropCenter = Offset(
      (draft.cropLeft + draft.cropRight) * .5 * rotatedWidth -
          rotatedWidth * .5,
      (draft.cropTop + draft.cropBottom) * .5 * rotatedHeight -
          rotatedHeight * .5,
    );
    final scaleX = size.width /
        (showCropOverlay ? rotatedWidth : rotatedWidth * (draft.cropRight - draft.cropLeft));
    final scaleY = size.height /
        (showCropOverlay ? rotatedHeight : rotatedHeight * (draft.cropBottom - draft.cropTop));

    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    if (!showCropOverlay) {
      canvas.translate(-cropCenter.dx, -cropCenter.dy);
    }
    canvas.rotate((draft.rotationQuarterTurns % 4) * math.pi / 2);
    if (draft.mirrored) canvas.scale(-1, 1);
    canvas.scale(scaleX, scaleY);
    canvas.drawImage(
      image,
      Offset(-image.width / 2, -image.height / 2),
      Paint()
        ..filterQuality = FilterQuality.high
        ..colorFilter = colorFilter(draft),
    );
    canvas.restore();

    if (showCropOverlay) {
      final cropRect = Rect.fromLTRB(
        draft.cropLeft * size.width,
        draft.cropTop * size.height,
        draft.cropRight * size.width,
        draft.cropBottom * size.height,
      );
      final shade = Paint()..color = Colors.black.withOpacity(.58);
      canvas.drawRect(Rect.fromLTRB(0, 0, size.width, cropRect.top), shade);
      canvas.drawRect(Rect.fromLTRB(0, cropRect.bottom, size.width, size.height), shade);
      canvas.drawRect(Rect.fromLTRB(0, cropRect.top, cropRect.left, cropRect.bottom), shade);
      canvas.drawRect(Rect.fromLTRB(cropRect.right, cropRect.top, size.width, cropRect.bottom), shade);
      final border = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas.drawRect(cropRect, border);
      final guide = Paint()
        ..color = Colors.white.withOpacity(.48)
        ..strokeWidth = 1;
      for (var index = 1; index < 3; index++) {
        final x = cropRect.left + cropRect.width * index / 3;
        final y = cropRect.top + cropRect.height * index / 3;
        canvas.drawLine(Offset(x, cropRect.top), Offset(x, cropRect.bottom), guide);
        canvas.drawLine(Offset(cropRect.left, y), Offset(cropRect.right, y), guide);
      }
      final handles = Paint()..color = Colors.white;
      for (final point in <Offset>[
        cropRect.topLeft,
        cropRect.topRight,
        cropRect.bottomLeft,
        cropRect.bottomRight,
      ]) {
        canvas.drawCircle(point, 6, handles);
      }
      return;
    }

    _paintOverlays(canvas, size, draft);
  }

  static void _paintOverlays(
    Canvas canvas,
    Size size,
    AttachmentPhotoEditDraft draft,
  ) {
    for (final stroke in draft.strokes) {
      if (stroke.points.isEmpty) continue;
      final path = Path()
        ..moveTo(
          stroke.points.first.x * size.width,
          stroke.points.first.y * size.height,
        );
      for (final point in stroke.points.skip(1)) {
        path.lineTo(point.x * size.width, point.y * size.height);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = Color(stroke.colorValue)
          ..strokeWidth = stroke.width * size.shortestSide
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke,
      );
      if (stroke.points.length == 1) {
        canvas.drawCircle(
          Offset(stroke.points.first.x * size.width, stroke.points.first.y * size.height),
          stroke.width * size.shortestSide / 2,
          Paint()..color = Color(stroke.colorValue),
        );
      }
    }

    for (final overlay in draft.textOverlays) {
      final painter = TextPainter(
        text: TextSpan(
          text: overlay.text,
          style: TextStyle(
            color: Color(overlay.colorValue),
            fontSize: overlay.fontSize * size.shortestSide,
            fontWeight: FontWeight.w700,
            shadows: const <Shadow>[
              Shadow(color: Colors.black54, blurRadius: 3, offset: Offset(1, 1)),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
      )..layout(maxWidth: size.width * .9);
      painter.paint(
        canvas,
        Offset(
          overlay.x * size.width - painter.width / 2,
          overlay.y * size.height - painter.height / 2,
        ),
      );
    }

    for (final overlay in draft.stickerOverlays) {
      final painter = TextPainter(
        text: TextSpan(
          text: overlay.emoji,
          style: TextStyle(fontSize: overlay.size * size.shortestSide),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(
        canvas,
        Offset(
          overlay.x * size.width - painter.width / 2,
          overlay.y * size.height - painter.height / 2,
        ),
      );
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

    final image = await decodeImage(inputPath);
    try {
      final size = outputSize(image, draft);
      final width = math.max(1, size.width.ceil()).toInt();
      final height = math.max(1, size.height.ceil()).toInt();
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()));
      paintDraft(canvas, Size(width.toDouble(), height.toDouble()), image, draft);
      final picture = recorder.endRecording();
      final rendered = await picture.toImage(width, height);
      picture.dispose();
      try {
        final data = await rendered.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) throw StateError('Could not encode the edited photo.');
        final directory = await getTemporaryDirectory();
        final outputDirectory = Directory('${directory.path}/zenora-photo-editor');
        await outputDirectory.create(recursive: true);
        final output = File(
          '${outputDirectory.path}/photo-${DateTime.now().microsecondsSinceEpoch}.png',
        );
        await output.writeAsBytes(data.buffer.asUint8List(), flush: true);
        if (await output.length() <= 0) {
          throw StateError('The edited photo export is empty.');
        }
        return output;
      } finally {
        rendered.dispose();
      }
    } finally {
      image.dispose();
    }
  }
}

class AttachmentPhotoEditor extends StatefulWidget {
  const AttachmentPhotoEditor({
    super.key,
    required this.filePath,
    required this.initialDraft,
    required this.onCancel,
    required this.onDone,
    this.selectionAccessory,
    this.embedded = false,
    this.onSwipeDismissStart,
    this.onSwipeDismissUpdate,
    this.onSwipeDismissEnd,
  });

  final String filePath;
  final AttachmentPhotoEditDraft initialDraft;
  final VoidCallback onCancel;
  final ValueChanged<AttachmentPhotoEditDraft> onDone;
  final Widget? selectionAccessory;
  /// When true, the editor is rendered inside AttachmentMediaViewer.
  /// The parent owns the route surface, Material and SafeArea.
  final bool embedded;
  final GestureDragStartCallback? onSwipeDismissStart;
  final GestureDragUpdateCallback? onSwipeDismissUpdate;
  final GestureDragEndCallback? onSwipeDismissEnd;

  @override
  State<AttachmentPhotoEditor> createState() => _AttachmentPhotoEditorState();
}

enum _PhotoTool { crop, adjust, draw, text, stickers }
enum _CropDragMode { move, topLeft, topRight, bottomLeft, bottomRight }

class _AttachmentPhotoEditorState extends State<AttachmentPhotoEditor> {
  static const List<Color> _colors = <Color>[
    Colors.white,
    Color(0xFFFF5252),
    Color(0xFFFFD740),
    Color(0xFF69F0AE),
    Color(0xFF40C4FF),
    Color(0xFFB388FF),
    Colors.black,
  ];
  static const List<String> _stickers = <String>[
    '❤️', '🔥', '😂', '😍', '👍', '✨', '🌟', '🎉', '😎', '🥰', '💯', '☀️',
  ];

  AttachmentPhotoEditDraft _draft = AttachmentPhotoEditDraft.empty;
  AttachmentPhotoEditDraft? _gestureBaseDraft;
  ui.Image? _image;
  bool _imageFailed = false;

  _PhotoTool _tool = _PhotoTool.crop;
  int _drawColor = Colors.white.value;
  double _brushWidth = .012;
  AttachmentPhotoStroke? _activeStroke;
  _CropDragMode? _cropDragMode;
  AttachmentPhotoPoint? _cropDragOrigin;
  List<AttachmentPhotoPoint>? _strokePoints;
  int? _activeTextOverlay;
  int? _activeStickerOverlay;
  final List<AttachmentPhotoEditDraft> _undo = <AttachmentPhotoEditDraft>[];
  final List<AttachmentPhotoEditDraft> _redo = <AttachmentPhotoEditDraft>[];

  @override
  void initState() {
    super.initState();
    _draft = widget.initialDraft;
    unawaited(_loadImage());
  }

  Future<void> _loadImage() async {
    try {
      final image = await AttachmentPhotoEditorService.decodeImage(widget.filePath);
      if (!mounted) {
        image.dispose();
        return;
      }
      setState(() => _image = image);
    } catch (error) {
      debugPrint('Photo editor image decode failed: $error');
      if (mounted) setState(() => _imageFailed = true);
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  Size _rotatedImageSize(ui.Image image) {
    final odd = _draft.rotationQuarterTurns.abs().isOdd;
    return Size(
      (odd ? image.height : image.width).toDouble(),
      (odd ? image.width : image.height).toDouble(),
    );
  }

  void _pushUndo() {
    _undo.add(_draft);
    if (_undo.length > 30) _undo.removeAt(0);
    _redo.clear();
  }

  void _undoEdit() {
    if (_undo.isEmpty) return;
    setState(() {
      _redo.add(_draft);
      _draft = _undo.removeLast();
    });
  }

  void _redoEdit() {
    if (_redo.isEmpty) return;
    setState(() {
      _undo.add(_draft);
      _draft = _redo.removeLast();
    });
  }

  void _setTool(_PhotoTool tool) {
    setState(() => _tool = tool);
  }

  void _rotate() {
    _pushUndo();
    setState(() => _draft = _draft.copyWith(
      rotationQuarterTurns: (_draft.rotationQuarterTurns + 1) % 4,
    ));
  }

  void _mirror() {
    _pushUndo();
    setState(() => _draft = _draft.copyWith(mirrored: !_draft.mirrored));
  }

  void _resetAll() {
    _pushUndo();
    setState(() => _draft = AttachmentPhotoEditDraft.empty);
  }

  void _setAspectRatio(double? ratio) {
    final image = _image;
    if (image == null || ratio == null) return;
    final size = _rotatedImageSize(image);
    var width = (_draft.cropRight - _draft.cropLeft) * size.width;
    var height = (_draft.cropBottom - _draft.cropTop) * size.height;
    if (width / height > ratio) {
      width = height * ratio;
    } else {
      height = width / ratio;
    }
    width = width.clamp(1, size.width).toDouble();
    height = height.clamp(1, size.height).toDouble();
    final centerX = (_draft.cropLeft + _draft.cropRight) / 2 * size.width;
    final centerY = (_draft.cropTop + _draft.cropBottom) / 2 * size.height;
    final left = ((centerX - width / 2) / size.width).clamp(0, 1).toDouble();
    final top = ((centerY - height / 2) / size.height).clamp(0, 1).toDouble();
    final right = (left + width / size.width).clamp(0, 1).toDouble();
    final bottom = (top + height / size.height).clamp(0, 1).toDouble();
    _pushUndo();
    setState(() => _draft = _draft.copyWith(
      cropLeft: left,
      cropTop: top,
      cropRight: right,
      cropBottom: bottom,
    ));
  }

  AttachmentPhotoPoint _normalisedPoint(Offset offset, Size size) {
    return AttachmentPhotoPoint(
      (offset.dx / size.width).clamp(0, 1).toDouble(),
      (offset.dy / size.height).clamp(0, 1).toDouble(),
    );
  }

  _CropDragMode _pickCropDragMode(AttachmentPhotoPoint point) {
    const radius = .09;
    final corners = <_CropDragMode, AttachmentPhotoPoint>{
      _CropDragMode.topLeft: AttachmentPhotoPoint(_draft.cropLeft, _draft.cropTop),
      _CropDragMode.topRight: AttachmentPhotoPoint(_draft.cropRight, _draft.cropTop),
      _CropDragMode.bottomLeft: AttachmentPhotoPoint(_draft.cropLeft, _draft.cropBottom),
      _CropDragMode.bottomRight: AttachmentPhotoPoint(_draft.cropRight, _draft.cropBottom),
    };
    for (final entry in corners.entries) {
      final dx = entry.value.x - point.x;
      final dy = entry.value.y - point.y;
      if (math.sqrt(dx * dx + dy * dy) <= radius) return entry.key;
    }
    return _CropDragMode.move;
  }

  void _onCanvasPanStart(Offset offset, Size size) {
    final point = _normalisedPoint(offset, size);
    if (_tool == _PhotoTool.crop) {
      _pushUndo();
      _gestureBaseDraft = _draft;
      _cropDragMode = _pickCropDragMode(point);
      _cropDragOrigin = point;
    } else if (_tool == _PhotoTool.draw) {
      _pushUndo();
      final strokePoint = _normalisedPoint(offset, size);
      _strokePoints = <AttachmentPhotoPoint>[strokePoint];
      _activeStroke = AttachmentPhotoStroke(
        points: _strokePoints!,
        colorValue: _drawColor,
        width: _brushWidth,
      );
      setState(() => _draft = _draft.copyWith(
        strokes: <AttachmentPhotoStroke>[..._draft.strokes, _activeStroke!],
      ));
    } else if (_tool == _PhotoTool.text && _draft.textOverlays.isNotEmpty) {
      final index = _nearestTextOverlay(point);
      if (index != null) {
        _pushUndo();
        _activeTextOverlay = index;
      }
    } else if (_tool == _PhotoTool.stickers && _draft.stickerOverlays.isNotEmpty) {
      final index = _nearestStickerOverlay(point);
      if (index != null) {
        _pushUndo();
        _activeStickerOverlay = index;
      }
    }
  }

  void _onCanvasPanUpdate(Offset offset, Size size) {
    final point = _normalisedPoint(offset, size);
    if (_tool == _PhotoTool.crop && _gestureBaseDraft != null && _cropDragMode != null) {
      final base = _gestureBaseDraft!;
      final origin = _cropDragOrigin!;
      final dx = point.x - origin.x;
      final dy = point.y - origin.y;
      var left = base.cropLeft;
      var top = base.cropTop;
      var right = base.cropRight;
      var bottom = base.cropBottom;
      if (_cropDragMode == _CropDragMode.move) {
        final width = right - left;
        final height = bottom - top;
        left = (left + dx).clamp(0, 1 - width).toDouble();
        right = left + width;
        top = (top + dy).clamp(0, 1 - height).toDouble();
        bottom = top + height;
      } else if (_cropDragMode == _CropDragMode.topLeft) {
        left = (left + dx).clamp(0, right - .08).toDouble();
        top = (top + dy).clamp(0, bottom - .08).toDouble();
      } else if (_cropDragMode == _CropDragMode.topRight) {
        right = (right + dx).clamp(left + .08, 1).toDouble();
        top = (top + dy).clamp(0, bottom - .08).toDouble();
      } else if (_cropDragMode == _CropDragMode.bottomLeft) {
        left = (left + dx).clamp(0, right - .08).toDouble();
        bottom = (bottom + dy).clamp(top + .08, 1).toDouble();
      } else if (_cropDragMode == _CropDragMode.bottomRight) {
        right = (right + dx).clamp(left + .08, 1).toDouble();
        bottom = (bottom + dy).clamp(top + .08, 1).toDouble();
      }
      setState(() => _draft = _draft.copyWith(
        cropLeft: left,
        cropTop: top,
        cropRight: right,
        cropBottom: bottom,
      ));
    } else if (_tool == _PhotoTool.draw && _activeStroke != null) {
      _strokePoints!.add(point);
      final replacement = _activeStroke!.copyWith(
        points: List<AttachmentPhotoPoint>.unmodifiable(_strokePoints!),
      );
      setState(() {
        _activeStroke = replacement;
        final strokes = List<AttachmentPhotoStroke>.of(_draft.strokes);
        strokes[strokes.length - 1] = replacement;
        _draft = _draft.copyWith(strokes: strokes);
      });
    } else if (_tool == _PhotoTool.text && _activeTextOverlay != null) {
      final index = _activeTextOverlay!;
      final overlays = List<AttachmentPhotoTextOverlay>.of(_draft.textOverlays);
      final previous = overlays[index];
      overlays[index] = AttachmentPhotoTextOverlay(
        text: previous.text,
        x: point.x,
        y: point.y,
        colorValue: previous.colorValue,
        fontSize: previous.fontSize,
      );
      setState(() => _draft = _draft.copyWith(textOverlays: overlays));
    } else if (_tool == _PhotoTool.stickers && _activeStickerOverlay != null) {
      final index = _activeStickerOverlay!;
      final overlays = List<AttachmentPhotoStickerOverlay>.of(_draft.stickerOverlays);
      final previous = overlays[index];
      overlays[index] = AttachmentPhotoStickerOverlay(
        emoji: previous.emoji,
        x: point.x,
        y: point.y,
        size: previous.size,
      );
      setState(() => _draft = _draft.copyWith(stickerOverlays: overlays));
    }
  }

  int? _nearestTextOverlay(AttachmentPhotoPoint point) {
    var bestIndex = -1;
    var bestDistance = .18;
    for (var index = 0; index < _draft.textOverlays.length; index++) {
      final overlay = _draft.textOverlays[index];
      final dx = overlay.x - point.x;
      final dy = overlay.y - point.y;
      final distance = math.sqrt(dx * dx + dy * dy);
      if (distance < bestDistance) {
        bestDistance = distance;
        bestIndex = index;
      }
    }
    return bestIndex < 0 ? null : bestIndex;
  }

  int? _nearestStickerOverlay(AttachmentPhotoPoint point) {
    var bestIndex = -1;
    var bestDistance = .18;
    for (var index = 0; index < _draft.stickerOverlays.length; index++) {
      final overlay = _draft.stickerOverlays[index];
      final dx = overlay.x - point.x;
      final dy = overlay.y - point.y;
      final distance = math.sqrt(dx * dx + dy * dy);
      if (distance < bestDistance) {
        bestDistance = distance;
        bestIndex = index;
      }
    }
    return bestIndex < 0 ? null : bestIndex;
  }

  void _onCanvasPanEnd() {
    _gestureBaseDraft = null;
    _cropDragMode = null;
    _cropDragOrigin = null;
    _strokePoints = null;
    _activeStroke = null;
    _activeTextOverlay = null;
    _activeStickerOverlay = null;
  }

  Future<void> _addText() async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add text'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(hintText: 'Type your text'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || text == null || text.isEmpty) return;
    _pushUndo();
    setState(() => _draft = _draft.copyWith(
      textOverlays: <AttachmentPhotoTextOverlay>[
        ..._draft.textOverlays,
        AttachmentPhotoTextOverlay(
          text: text,
          x: .5,
          y: .5,
          colorValue: _drawColor,
          fontSize: .065,
        ),
      ],
    ));
  }

  void _addSticker(String emoji) {
    _pushUndo();
    setState(() => _draft = _draft.copyWith(
      stickerOverlays: <AttachmentPhotoStickerOverlay>[
        ..._draft.stickerOverlays,
        AttachmentPhotoStickerOverlay(emoji: emoji, x: .5, y: .5, size: .13),
      ],
    ));
    _setTool(_PhotoTool.stickers);
  }

  Widget _toolButton(_PhotoTool tool, IconData icon, String title) {
    final selected = _tool == tool;
    return InkWell(
      onTap: () => _setTool(tool),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22, color: selected ? Palette.accent : Colors.white),
            const SizedBox(height: 4),
            Text(
              title,
              style: TextStyle(
                color: selected ? Palette.accent : Colors.white70,
                fontSize: 10,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToolPanel() {
    switch (_tool) {
      case _PhotoTool.crop:
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _actionButton(Icons.rotate_right_rounded, 'Rotate', _rotate),
                _actionButton(Icons.flip_rounded, 'Mirror', _mirror),
                _actionButton(Icons.refresh_rounded, 'Reset', _resetAll),
                _ratioButton('Free', null),
                _ratioButton('1:1', 1),
                _ratioButton('4:3', 4 / 3),
                _ratioButton('16:9', 16 / 9),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Drag the corners to crop',
              style: TextStyle(color: Colors.white.withOpacity(.62), fontSize: 11),
            ),
          ],
        );
      case _PhotoTool.adjust:
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _adjustSlider('Brightness', _draft.brightness,
                (value) => _draft.copyWith(brightness: value)),
            _adjustSlider('Contrast', _draft.contrast,
                (value) => _draft.copyWith(contrast: value)),
            _adjustSlider('Saturation', _draft.saturation,
                (value) => _draft.copyWith(saturation: value)),
          ],
        );
      case _PhotoTool.draw:
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: _colors.map((color) {
                final selected = color.value == _drawColor;
                return GestureDetector(
                  onTap: () => setState(() => _drawColor = color.value),
                  child: Container(
                    width: 26,
                    height: 26,
                    margin: const EdgeInsets.symmetric(horizontal: 5, vertical: 6),
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? Palette.accent : Colors.white38,
                        width: selected ? 3 : 1,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            Row(
              children: [
                const Text('Brush', style: TextStyle(color: Colors.white70, fontSize: 11)),
                Expanded(
                  child: Slider(
                    value: _brushWidth,
                    min: .004,
                    max: .04,
                    onChanged: (value) => setState(() => _brushWidth = value),
                  ),
                ),
                IconButton(
                  tooltip: 'Clear drawing',
                  onPressed: _draft.strokes.isEmpty
                      ? null
                      : () {
                          _pushUndo();
                          setState(() => _draft = _draft.copyWith(strokes: const []));
                        },
                  icon: const Icon(Icons.delete_outline, color: Colors.white70),
                ),
              ],
            ),
          ],
        );
      case _PhotoTool.text:
        return SizedBox(
          height: 54,
          child: Center(
            child: FilledButton.icon(
              onPressed: _addText,
              icon: const Icon(Icons.add),
              label: const Text('Add text'),
            ),
          ),
        );
      case _PhotoTool.stickers:
        return Wrap(
          alignment: WrapAlignment.center,
          children: _stickers.map((emoji) => IconButton(
            onPressed: () => _addSticker(emoji),
            icon: Text(emoji, style: const TextStyle(fontSize: 23)),
          )).toList(),
        );
    }
  }

  Widget _actionButton(IconData icon, String label, VoidCallback onTap) {
    return TextButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 17),
      label: Text(label, style: const TextStyle(fontSize: 11)),
      style: TextButton.styleFrom(foregroundColor: Colors.white),
    );
  }

  Widget _ratioButton(String label, double? ratio) {
    return TextButton(
      onPressed: () => _setAspectRatio(ratio),
      child: Text(label, style: const TextStyle(fontSize: 11)),
    );
  }

  Widget _adjustSlider(
    String label,
    double value,
    AttachmentPhotoEditDraft Function(double value) update,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            child: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ),
          Expanded(
            child: Slider(
              value: value,
              min: -1,
              max: 1,
              onChangeStart: (_) => _pushUndo(),
              onChanged: (next) => setState(() => _draft = update(next)),
            ),
          ),
          SizedBox(
            width: 32,
            child: Text(
              (value * 100).round().toString(),
              textAlign: TextAlign.end,
              style: const TextStyle(color: Colors.white54, fontSize: 10),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditorDragHandle() {
    return Center(
      child: Container(
        width: 36,
        height: 4,
        margin: const EdgeInsets.only(top: 7, bottom: 3),
        decoration: BoxDecoration(
          color: Colors.white38,
          borderRadius: BorderRadius.circular(4),
        ),
      ),
    );
  }

  /// Swipe dismissal is deliberately attached to the top controls only.
  /// The photo canvas keeps exclusive ownership of Crop and Draw pan gestures.
  Widget _buildEditorTopControls() {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: widget.onSwipeDismissStart,
      onVerticalDragUpdate: widget.onSwipeDismissUpdate,
      onVerticalDragEnd: widget.onSwipeDismissEnd,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildEditorTopControls(),
        ],
      ),
    );
  }

  Widget _buildEditorContent() {
    final image = _image;
    if (image == null) {
      return Column(
        children: [
          _buildEditorTopControls(),
          Expanded(
            child: Center(
              child: _imageFailed
                  ? const Text(
                      'Could not open this photo.',
                      style: TextStyle(color: Colors.white70),
                    )
                  : const CircularProgressIndicator(color: Palette.accent),
            ),
          ),
          if (widget.selectionAccessory != null) widget.selectionAccessory!,
        ],
      );
    }

    final cropMode = _tool == _PhotoTool.crop;
    final output = AttachmentPhotoEditorService.outputSize(image, _draft);
    final full = _rotatedImageSize(image);
    final canvasWidth = cropMode ? full.width : output.width;
    final canvasHeight = cropMode ? full.height : output.height;
    final imageAspect = canvasWidth / canvasHeight;

    return Column(
      children: [
        _buildEditorDragHandle(),
        _buildHeader(),
        Expanded(
          child: Container(
            width: double.infinity,
            color: Colors.black,
            alignment: Alignment.center,
            padding: const EdgeInsets.all(14),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final maxWidth = constraints.maxWidth;
                final maxHeight = constraints.maxHeight;
                final displayWidth =
                    math.min(maxWidth, maxHeight * imageAspect).toDouble();
                final displayHeight = displayWidth / imageAspect;
                return SizedBox(
                  width: displayWidth,
                  height: displayHeight,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (details) => _onCanvasPanStart(
                      details.localPosition,
                      Size(displayWidth, displayHeight),
                    ),
                    onPanUpdate: (details) => _onCanvasPanUpdate(
                      details.localPosition,
                      Size(displayWidth, displayHeight),
                    ),
                    onPanEnd: (_) => _onCanvasPanEnd(),
                    onPanCancel: _onCanvasPanEnd,
                    child: CustomPaint(
                      size: Size(displayWidth, displayHeight),
                      painter: _AttachmentPhotoDraftPainter(
                        image: image,
                        draft: _draft,
                        showCropOverlay: cropMode,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        Container(
          color: const Color(0xFF171B22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _toolButton(_PhotoTool.crop, Icons.crop, 'Crop'),
                    _toolButton(_PhotoTool.adjust, Icons.tune_rounded, 'Adjust'),
                    _toolButton(_PhotoTool.draw, Icons.brush_rounded, 'Draw'),
                    _toolButton(_PhotoTool.text, Icons.title_rounded, 'Text'),
                    _toolButton(
                      _PhotoTool.stickers,
                      Icons.emoji_emotions_outlined,
                      'Stickers',
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Colors.white12),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 3, 8, 9),
                child: _buildToolPanel(),
              ),
            ],
          ),
        ),
        if (widget.selectionAccessory != null) widget.selectionAccessory!,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final content = _buildEditorContent();
    if (widget.embedded) return content;

    return Material(
      color: const Color(0xFF101216),
      child: SafeArea(child: content),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(5, 3, 8, 3),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Cancel photo editing',
            onPressed: widget.onCancel,
            icon: const Icon(Icons.close_rounded, color: Colors.white),
          ),
          const Expanded(
            child: Text(
              'Edit photo',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
            ),
          ),
          IconButton(
            tooltip: 'Undo',
            onPressed: _undo.isEmpty ? null : _undoEdit,
            icon: const Icon(Icons.undo_rounded, color: Colors.white),
          ),
          IconButton(
            tooltip: 'Redo',
            onPressed: _redo.isEmpty ? null : _redoEdit,
            icon: const Icon(Icons.redo_rounded, color: Colors.white),
          ),
          TextButton(
            onPressed: _draft.isValid ? () => widget.onDone(_draft) : null,
            child: const Text(
              'Done',
              style: TextStyle(color: Palette.accent, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _AttachmentPhotoDraftPainter extends CustomPainter {
  const _AttachmentPhotoDraftPainter({
    required this.image,
    required this.draft,
    required this.showCropOverlay,
  });

  final ui.Image image;
  final AttachmentPhotoEditDraft draft;
  final bool showCropOverlay;

  @override
  void paint(Canvas canvas, Size size) {
    AttachmentPhotoEditorService.paintDraft(
      canvas,
      size,
      image,
      draft,
      showCropOverlay: showCropOverlay,
    );
  }

  @override
  bool shouldRepaint(covariant _AttachmentPhotoDraftPainter oldDelegate) {
    return oldDelegate.image != image ||
        oldDelegate.draft != draft ||
        oldDelegate.showCropOverlay != showCropOverlay;
  }
}

class AttachmentPhotoDraftPreview extends StatefulWidget {
  const AttachmentPhotoDraftPreview({
    super.key,
    required this.filePath,
    required this.draft,
  });

  final String filePath;
  final AttachmentPhotoEditDraft draft;

  @override
  State<AttachmentPhotoDraftPreview> createState() =>
      _AttachmentPhotoDraftPreviewState();
}

class _AttachmentPhotoDraftPreviewState
    extends State<AttachmentPhotoDraftPreview> {
  ui.Image? _image;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadImage());
  }

  @override
  void didUpdateWidget(covariant AttachmentPhotoDraftPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      unawaited(_loadImage());
    }
  }

  Future<void> _loadImage() async {
    try {
      final path = widget.filePath;
      final image = await AttachmentPhotoEditorService.decodeImage(path);
      if (!mounted || path != widget.filePath) {
        image.dispose();
        return;
      }
      final previous = _image;
      _image = image;
      previous?.dispose();
      setState(() => _failed = false);
    } catch (error) {
      debugPrint('Edited photo preview decode failed: $error');
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) {
      return Center(
        child: _failed
            ? const Icon(Icons.broken_image_outlined, color: Palette.accentText)
            : const CircularProgressIndicator(color: Palette.accent),
      );
    }
    final size = AttachmentPhotoEditorService.outputSize(image, widget.draft);
    return FittedBox(
      fit: BoxFit.contain,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: CustomPaint(
          painter: _AttachmentPhotoDraftPainter(
            image: image,
            draft: widget.draft,
            showCropOverlay: false,
          ),
        ),
      ),
    );
  }
}
