import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

import 'attachment_photo_edit_models.dart';
import 'attachment_photo_editor_canvas.dart';
import 'attachment_photo_editor_controller.dart';
import 'attachment_photo_editor_engine.dart';

typedef AttachmentPhotoImageDecoder = Future<ui.Image> Function(String filePath);

export 'attachment_photo_edit_models.dart';
export 'attachment_photo_editor_controller.dart';
export 'attachment_photo_editor_engine.dart';
export 'attachment_photo_editor_canvas.dart';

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
    this.imageDecoder,
  });

  final String filePath;
  final AttachmentPhotoEditDraft initialDraft;
  final VoidCallback onCancel;
  final ValueChanged<AttachmentPhotoEditDraft> onDone;
  final Widget? selectionAccessory;
  final bool embedded;
  final GestureDragStartCallback? onSwipeDismissStart;
  final GestureDragUpdateCallback? onSwipeDismissUpdate;
  final GestureDragEndCallback? onSwipeDismissEnd;
  final AttachmentPhotoImageDecoder? imageDecoder;

  @override
  State<AttachmentPhotoEditor> createState() => _AttachmentPhotoEditorState();
}

class _AttachmentPhotoEditorState extends State<AttachmentPhotoEditor> {
  static const List<Color> _palette = <Color>[
    Colors.white,
    Color(0xFFFF453A),
    Color(0xFFFF9F0A),
    Color(0xFFFFD60A),
    Color(0xFF30D158),
    Color(0xFF64D2FF),
    Color(0xFF0A84FF),
    Color(0xFFBF5AF2),
    Colors.black,
  ];
  static const List<String> _stickers = <String>[
    '❤️', '🔥', '😂', '😍', '👍', '✨', '🌟', '🎉', '😎', '🥰',
    '💯', '☀️', '💙', '👏', '🤍', '🚀', '🥳', '👀', '💬', '⭐',
  ];

  late final AttachmentPhotoEditorController _controller;
  ui.Image? _image;
  bool _imageFailed = false;
  AttachmentPhotoEditorTool _tool = AttachmentPhotoEditorTool.crop;
  AttachmentPhotoBrushType _brush = AttachmentPhotoBrushType.pen;
  AttachmentPhotoShapeType _shape = AttachmentPhotoShapeType.arrow;
  AttachmentPhotoBlurType _blurType = AttachmentPhotoBlurType.radial;
  int _drawColor = Colors.white.value;
  double _brushWidth = .012;
  double _brushSmoothing = .55;
  double _shapeWidth = .008;
  double _blurStrength = 12;
  double _textSize = .075;
  AttachmentPhotoTextBackground _textBackground =
      AttachmentPhotoTextBackground.none;
  bool _textBold = true;
  bool _textItalic = false;

  AttachmentPhotoPoint? _gestureOrigin;
  AttachmentPhotoEditDraft? _gestureBaseDraft;
  int? _activeTextIndex;
  int? _activeStickerIndex;
  int? _activeShapeIndex;
  int? _activeBlurIndex;
  _CropHandle? _cropHandle;

  @override
  void initState() {
    super.initState();
    _controller = AttachmentPhotoEditorController(initialDraft: widget.initialDraft);
    unawaited(_loadImage());
  }

  @override
  void didUpdateWidget(covariant AttachmentPhotoEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath ||
        oldWidget.imageDecoder != widget.imageDecoder) {
      _controller.reset();
      unawaited(_loadImage());
    }
  }

  Future<void> _loadImage() async {
    final oldImage = _image;
    _image = null;
    _imageFailed = false;
    oldImage?.dispose();
    try {
      final decode = widget.imageDecoder ?? AttachmentPhotoEditorService.decodeImage;
      final image = await decode(widget.filePath);
      if (!mounted) {
        image.dispose();
        return;
      }
      setState(() => _image = image);
    } catch (error, stackTrace) {
      debugPrint('Photo editor could not decode source image: $error\n$stackTrace');
      if (mounted) setState(() => _imageFailed = true);
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _rotate() {
    _controller.update((draft) => draft.copyWith(
          rotationQuarterTurns: (draft.rotationQuarterTurns + 1) % 4,
        ));
  }

  void _mirror() {
    _controller.update((draft) => draft.copyWith(mirrored: !draft.mirrored));
  }

  void _setAspectRatio(double? ratio) {
    if (ratio == null) {
      _controller.resetCrop();
      return;
    }
    final image = _image;
    if (image == null) return;
    final bounds = AttachmentPhotoEditorService.transformedBounds(
      image,
      _controller.draft,
    );
    final targetNormalizedRatio = ratio * bounds.height / bounds.width;
    final current = _controller.draft;
    final centerX = (current.cropLeft + current.cropRight) / 2;
    final centerY = (current.cropTop + current.cropBottom) / 2;
    var width = current.cropRight - current.cropLeft;
    var height = current.cropBottom - current.cropTop;
    if (width / height > targetNormalizedRatio) {
      width = height * targetNormalizedRatio;
    } else {
      height = width / targetNormalizedRatio;
    }
    width = width.clamp(.05, 1).toDouble();
    height = height.clamp(.05, 1).toDouble();
    final left = (centerX - width / 2).clamp(0, 1 - width).toDouble();
    final top = (centerY - height / 2).clamp(0, 1 - height).toDouble();
    _controller.update((draft) => draft.copyWith(
          cropLeft: left,
          cropTop: top,
          cropRight: left + width,
          cropBottom: top + height,
        ));
  }

  void _beginAdjustment() => _controller.beginTransaction();

  void _setAdjustment(String field, double value) {
    final draft = _controller.draft;
    final next = switch (field) {
      'Brightness' => draft.copyWith(brightness: value),
      'Exposure' => draft.copyWith(exposure: value),
      'Contrast' => draft.copyWith(contrast: value),
      'Saturation' => draft.copyWith(saturation: value),
      'Temperature' => draft.copyWith(temperature: value),
      'Tint' => draft.copyWith(tint: value),
      'Highlights' => draft.copyWith(highlights: value),
      'Shadows' => draft.copyWith(shadows: value),
      'Fade' => draft.copyWith(fade: value),
      'Vignette' => draft.copyWith(vignette: value),
      _ => draft,
    };
    _controller.setDraftDuringTransaction(next);
  }

  void _endAdjustment(double value) => _controller.endTransaction();

  Future<void> _pickColor() async {
    var hue = HSVColor.fromColor(Color(_drawColor)).hue;
    var saturation = HSVColor.fromColor(Color(_drawColor)).saturation;
    var brightness = HSVColor.fromColor(Color(_drawColor)).value;
    final selected = await showDialog<Color>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final color = HSVColor.fromAHSV(1, hue, saturation, brightness).toColor();
          return AlertDialog(
            backgroundColor: const Color(0xFF20252D),
            title: const Text('Choose color', style: TextStyle(color: Colors.white)),
            content: SizedBox(
              width: 300,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    height: 42,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _colorSlider(
                    'Hue',
                    hue,
                    0,
                    360,
                    (value) => setDialogState(() => hue = value),
                  ),
                  _colorSlider(
                    'Saturation',
                    saturation,
                    0,
                    1,
                    (value) => setDialogState(() => saturation = value),
                  ),
                  _colorSlider(
                    'Brightness',
                    brightness,
                    0,
                    1,
                    (value) => setDialogState(() => brightness = value),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, color),
                child: const Text('Use color'),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || selected == null) return;
    setState(() => _drawColor = selected.value);
  }

  Widget _colorSlider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) {
    return Row(
      children: [
        SizedBox(
          width: 78,
          child: Text(label, style: const TextStyle(color: Colors.white70)),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max).toDouble(),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }

  void _onCanvasStart(AttachmentPhotoPoint point) {
    _gestureOrigin = point;
    _gestureBaseDraft = _controller.draft;
    switch (_tool) {
      case AttachmentPhotoEditorTool.crop:
        _controller.beginTransaction();
        _cropHandle = _nearestCropHandle(point, _controller.draft);
        break;
      case AttachmentPhotoEditorTool.draw:
        _controller.beginTransaction();
        final stroke = AttachmentPhotoStroke(
          points: <AttachmentPhotoPoint>[point],
          colorValue: _drawColor,
          width: _brushWidth,
          type: _brush,
          smoothing: _brushSmoothing,
        );
        _controller.setDraftDuringTransaction(
          _controller.draft.copyWith(strokes: <AttachmentPhotoStroke>[
            ..._controller.draft.strokes,
            stroke,
          ]),
        );
        break;
      case AttachmentPhotoEditorTool.shapes:
        _controller.beginTransaction();
        final shape = AttachmentPhotoShapeOverlay(
          type: _shape,
          start: point,
          end: point,
          colorValue: _drawColor,
          strokeWidth: _shapeWidth,
        );
        _activeShapeIndex = _controller.draft.shapeOverlays.length;
        _controller.setDraftDuringTransaction(
          _controller.draft.copyWith(shapeOverlays: <AttachmentPhotoShapeOverlay>[
            ..._controller.draft.shapeOverlays,
            shape,
          ]),
        );
        break;
      case AttachmentPhotoEditorTool.blur:
        _controller.beginTransaction();
        _activeBlurIndex = _controller.draft.blurMasks.length;
        _controller.setDraftDuringTransaction(
          _controller.draft.copyWith(blurMasks: <AttachmentPhotoBlurMask>[
            ..._controller.draft.blurMasks,
            AttachmentPhotoBlurMask(
              type: _blurType,
              center: point,
              width: .05,
              height: .05,
              strength: _blurStrength,
              points: <AttachmentPhotoPoint>[point],
            ),
          ]),
        );
        break;
      case AttachmentPhotoEditorTool.text:
        _activeTextIndex = _nearestText(point, _controller.draft);
        if (_activeTextIndex != null) _controller.beginTransaction();
        break;
      case AttachmentPhotoEditorTool.sticker:
        _activeStickerIndex = _nearestSticker(point, _controller.draft);
        if (_activeStickerIndex != null) _controller.beginTransaction();
        break;
      case AttachmentPhotoEditorTool.adjust:
        break;
    }
  }

  _CropHandle _nearestCropHandle(
    AttachmentPhotoPoint point,
    AttachmentPhotoEditDraft draft,
  ) {
    const threshold = .06;
    final candidates = <_CropHandle, AttachmentPhotoPoint>{
      _CropHandle.topLeft: AttachmentPhotoPoint(draft.cropLeft, draft.cropTop),
      _CropHandle.topRight: AttachmentPhotoPoint(draft.cropRight, draft.cropTop),
      _CropHandle.bottomLeft: AttachmentPhotoPoint(draft.cropLeft, draft.cropBottom),
      _CropHandle.bottomRight: AttachmentPhotoPoint(draft.cropRight, draft.cropBottom),
    };
    for (final entry in candidates.entries) {
      final dx = entry.value.x - point.x;
      final dy = entry.value.y - point.y;
      if (math.sqrt(dx * dx + dy * dy) <= threshold) return entry.key;
    }
    return _CropHandle.move;
  }

  void _onCanvasUpdate(AttachmentPhotoPoint point) {
    final origin = _gestureOrigin;
    final base = _gestureBaseDraft;
    if (origin == null || base == null) return;
    final dx = point.x - origin.x;
    final dy = point.y - origin.y;

    switch (_tool) {
      case AttachmentPhotoEditorTool.crop:
        final width = base.cropRight - base.cropLeft;
        final height = base.cropBottom - base.cropTop;
        var left = base.cropLeft;
        var top = base.cropTop;
        var right = base.cropRight;
        var bottom = base.cropBottom;
        switch (_cropHandle ?? _CropHandle.move) {
          case _CropHandle.move:
            left = (left + dx).clamp(0, 1 - width).toDouble();
            top = (top + dy).clamp(0, 1 - height).toDouble();
            right = left + width;
            bottom = top + height;
            break;
          case _CropHandle.topLeft:
            left = (left + dx).clamp(0, right - .05).toDouble();
            top = (top + dy).clamp(0, bottom - .05).toDouble();
            break;
          case _CropHandle.topRight:
            right = (right + dx).clamp(left + .05, 1).toDouble();
            top = (top + dy).clamp(0, bottom - .05).toDouble();
            break;
          case _CropHandle.bottomLeft:
            left = (left + dx).clamp(0, right - .05).toDouble();
            bottom = (bottom + dy).clamp(top + .05, 1).toDouble();
            break;
          case _CropHandle.bottomRight:
            right = (right + dx).clamp(left + .05, 1).toDouble();
            bottom = (bottom + dy).clamp(top + .05, 1).toDouble();
            break;
        }
        _controller.setDraftDuringTransaction(base.copyWith(
          cropLeft: left,
          cropTop: top,
          cropRight: right,
          cropBottom: bottom,
        ));
        break;
      case AttachmentPhotoEditorTool.draw:
        final strokes = List<AttachmentPhotoStroke>.of(_controller.draft.strokes);
        if (strokes.isEmpty) return;
        final active = strokes.last;
        strokes[strokes.length - 1] = active.copyWith(
          points: <AttachmentPhotoPoint>[...active.points, point],
        );
        _controller.setDraftDuringTransaction(
          _controller.draft.copyWith(strokes: strokes),
        );
        break;
      case AttachmentPhotoEditorTool.shapes:
        final shapeIndex = _activeShapeIndex;
        if (shapeIndex == null) return;
        final shapes = List<AttachmentPhotoShapeOverlay>.of(
          _controller.draft.shapeOverlays,
        );
        shapes[shapeIndex] = shapes[shapeIndex].copyWith(end: point);
        _controller.setDraftDuringTransaction(
          _controller.draft.copyWith(shapeOverlays: shapes),
        );
        break;
      case AttachmentPhotoEditorTool.blur:
        final blurIndex = _activeBlurIndex;
        if (blurIndex == null) return;
        final masks = List<AttachmentPhotoBlurMask>.of(
          _controller.draft.blurMasks,
        );
        masks[blurIndex] = masks[blurIndex].copyWith(
          center: AttachmentPhotoPoint(
            (origin.x + point.x) / 2,
            (origin.y + point.y) / 2,
          ),
          width: math.max(.05, dx.abs()).toDouble(),
          height: math.max(.05, dy.abs()).toDouble(),
          points: <AttachmentPhotoPoint>[...masks[blurIndex].points, point],
        );
        _controller.setDraftDuringTransaction(
          _controller.draft.copyWith(blurMasks: masks),
        );
        break;
      case AttachmentPhotoEditorTool.text:
        final textIndex = _activeTextIndex;
        if (textIndex == null) return;
        final textOverlays = List<AttachmentPhotoTextOverlay>.of(
          _controller.draft.textOverlays,
        );
        textOverlays[textIndex] = textOverlays[textIndex].copyWith(x: point.x, y: point.y);
        _controller.setDraftDuringTransaction(
          _controller.draft.copyWith(textOverlays: textOverlays),
        );
        break;
      case AttachmentPhotoEditorTool.sticker:
        final stickerIndex = _activeStickerIndex;
        if (stickerIndex == null) return;
        final stickerOverlays = List<AttachmentPhotoStickerOverlay>.of(
          _controller.draft.stickerOverlays,
        );
        stickerOverlays[stickerIndex] =
            stickerOverlays[stickerIndex].copyWith(x: point.x, y: point.y);
        _controller.setDraftDuringTransaction(
          _controller.draft.copyWith(stickerOverlays: stickerOverlays),
        );
        break;
      case AttachmentPhotoEditorTool.adjust:
        break;
    }
  }

  void _onCanvasEnd() {
    _controller.endTransaction();
    _gestureOrigin = null;
    _gestureBaseDraft = null;
    _activeShapeIndex = null;
    _activeBlurIndex = null;
    _activeTextIndex = null;
    _activeStickerIndex = null;
    _cropHandle = null;
  }

  int? _nearestText(AttachmentPhotoPoint point, AttachmentPhotoEditDraft draft) {
    var bestIndex = -1;
    var bestDistance = .12;
    for (var index = 0; index < draft.textOverlays.length; index++) {
      final overlay = draft.textOverlays[index];
      final distance = math.sqrt(
        math.pow(overlay.x - point.x, 2) + math.pow(overlay.y - point.y, 2),
      );
      if (distance < bestDistance) {
        bestDistance = distance;
        bestIndex = index;
      }
    }
    return bestIndex < 0 ? null : bestIndex;
  }

  int? _nearestSticker(AttachmentPhotoPoint point, AttachmentPhotoEditDraft draft) {
    var bestIndex = -1;
    var bestDistance = .15;
    for (var index = 0; index < draft.stickerOverlays.length; index++) {
      final overlay = draft.stickerOverlays[index];
      final distance = math.sqrt(
        math.pow(overlay.x - point.x, 2) + math.pow(overlay.y - point.y, 2),
      );
      if (distance < bestDistance) {
        bestDistance = distance;
        bestIndex = index;
      }
    }
    return bestIndex < 0 ? null : bestIndex;
  }

  Future<void> _addText() async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF20252D),
        title: const Text('Add text', style: TextStyle(color: Colors.white)),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 4,
          style: const TextStyle(color: Colors.white, fontSize: 18),
          textDirection: Directionality.of(context),
          decoration: const InputDecoration(
            hintText: 'Type your text',
            hintStyle: TextStyle(color: Colors.white54),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Add text'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || text == null || text.isEmpty) return;
    _controller.update((draft) => draft.copyWith(
          textOverlays: <AttachmentPhotoTextOverlay>[
            ...draft.textOverlays,
            AttachmentPhotoTextOverlay(
              text: text,
              x: .5,
              y: .5,
              colorValue: _drawColor,
              fontSize: _textSize,
              background: _textBackground,
              bold: _textBold,
              italic: _textItalic,
            ),
          ],
        ));
    setState(() => _tool = AttachmentPhotoEditorTool.text);
  }

  Future<void> _chooseSticker() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF20252D),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: GridView.count(
            shrinkWrap: true,
            crossAxisCount: 5,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            children: _stickers.map((emoji) => InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => Navigator.pop(context, emoji),
              child: Center(
                child: Text(emoji, style: const TextStyle(fontSize: 34)),
              ),
            )).toList(),
          ),
        ),
      ),
    );
    if (!mounted || selected == null) return;
    _controller.update((draft) => draft.copyWith(
          stickerOverlays: <AttachmentPhotoStickerOverlay>[
            ...draft.stickerOverlays,
            AttachmentPhotoStickerOverlay(
              emoji: selected,
              x: .5,
              y: .5,
              size: .15,
            ),
          ],
        ));
    setState(() => _tool = AttachmentPhotoEditorTool.sticker);
  }

  void _resetTool() {
    final draft = _controller.draft;
    switch (_tool) {
      case AttachmentPhotoEditorTool.crop:
        _controller.resetCrop();
        break;
      case AttachmentPhotoEditorTool.adjust:
        _controller.update((value) => value.copyWith(
              brightness: 0,
              exposure: 0,
              contrast: 0,
              saturation: 0,
              temperature: 0,
              tint: 0,
              highlights: 0,
              shadows: 0,
              fade: 0,
              vignette: 0,
            ));
        break;
      case AttachmentPhotoEditorTool.draw:
        _controller.update((value) => value.copyWith(strokes: const []));
        break;
      case AttachmentPhotoEditorTool.text:
        _controller.update((value) => value.copyWith(textOverlays: const []));
        break;
      case AttachmentPhotoEditorTool.sticker:
        _controller.update((value) => value.copyWith(stickerOverlays: const []));
        break;
      case AttachmentPhotoEditorTool.blur:
        _controller.update((value) => value.copyWith(blurMasks: const []));
        break;
      case AttachmentPhotoEditorTool.shapes:
        _controller.update((value) => value.copyWith(shapeOverlays: const []));
        break;
    }
    if (!draft.hasEdits) return;
  }

  Widget _buildHeader() {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: widget.onSwipeDismissStart,
      onVerticalDragUpdate: widget.onSwipeDismissUpdate,
      onVerticalDragEnd: widget.onSwipeDismissEnd,
      child: SizedBox(
        height: 54,
        child: Row(
          children: [
            IconButton(
              tooltip: 'Discard photo edits',
              onPressed: widget.onCancel,
              icon: const Icon(Icons.close_rounded, color: Colors.white),
            ),
            const Expanded(
              child: Text(
                'Edit photo',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            AnimatedBuilder(
              animation: _controller,
              builder: (context, _) => IconButton(
                tooltip: 'Undo',
                onPressed: _controller.canUndo ? _controller.undo : null,
                icon: const Icon(Icons.undo_rounded),
                color: Colors.white,
                disabledColor: Colors.white24,
              ),
            ),
            AnimatedBuilder(
              animation: _controller,
              builder: (context, _) => IconButton(
                tooltip: 'Redo',
                onPressed: _controller.canRedo ? _controller.redo : null,
                icon: const Icon(Icons.redo_rounded),
                color: Colors.white,
                disabledColor: Colors.white24,
              ),
            ),
            TextButton(
              onPressed: _controller.draft.isValid
                  ? () => widget.onDone(_controller.draft)
                  : null,
              child: const Text(
                'Done',
                style: TextStyle(
                  color: Palette.accent,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, color: Colors.white),
              color: const Color(0xFF252A33),
              onSelected: (value) {
                if (value == 'reset') _controller.reset();
                if (value == 'tool_reset') _resetTool();
              },
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: 'tool_reset',
                  child: Text('Reset current tool'),
                ),
                PopupMenuItem(
                  value: 'reset',
                  child: Text('Reset all edits'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToolBar() {
    const tools = <(AttachmentPhotoEditorTool, IconData, String)>[
      (AttachmentPhotoEditorTool.crop, Icons.crop, 'Crop'),
      (AttachmentPhotoEditorTool.adjust, Icons.tune_rounded, 'Adjust'),
      (AttachmentPhotoEditorTool.draw, Icons.brush_rounded, 'Draw'),
      (AttachmentPhotoEditorTool.text, Icons.title_rounded, 'Text'),
      (AttachmentPhotoEditorTool.sticker, Icons.emoji_emotions_outlined, 'Sticker'),
      (AttachmentPhotoEditorTool.blur, Icons.blur_on_rounded, 'Blur'),
      (AttachmentPhotoEditorTool.shapes, Icons.category_outlined, 'Shapes'),
    ];
    return SizedBox(
      height: 74,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        scrollDirection: Axis.horizontal,
        itemCount: tools.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final (tool, icon, label) = tools[index];
          final selected = _tool == tool;
          return InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () {
              setState(() => _tool = tool);
              if (tool == AttachmentPhotoEditorTool.sticker) {
                unawaited(_chooseSticker());
              }
              if (tool == AttachmentPhotoEditorTool.text &&
                  _controller.draft.textOverlays.isEmpty) {
                unawaited(_addText());
              }
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 68,
              padding: const EdgeInsets.symmetric(vertical: 5),
              decoration: BoxDecoration(
                color: selected ? const Color(0xFF263B4B) : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: selected ? Palette.accent : Colors.white, size: 23),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    style: TextStyle(
                      color: selected ? Palette.accent : Colors.white70,
                      fontSize: 11,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildToolPanel() {
    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 220),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
          child: switch (_tool) {
            AttachmentPhotoEditorTool.crop => _buildCropPanel(),
            AttachmentPhotoEditorTool.adjust => _buildAdjustPanel(),
            AttachmentPhotoEditorTool.draw => _buildDrawPanel(),
            AttachmentPhotoEditorTool.text => _buildTextPanel(),
            AttachmentPhotoEditorTool.sticker => _buildStickerPanel(),
            AttachmentPhotoEditorTool.blur => _buildBlurPanel(),
            AttachmentPhotoEditorTool.shapes => _buildShapesPanel(),
          },
        ),
      ),
    );
  }

  Widget _buildCropPanel() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _smallAction(Icons.rotate_right_rounded, 'Rotate', _rotate),
            _smallAction(Icons.flip_rounded, 'Mirror', _mirror),
            _smallAction(Icons.refresh_rounded, 'Reset', _controller.resetCrop),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 7,
          children: <(String, double?)>[
            ('Free', null),
            ('1:1', 1),
            ('4:3', 4 / 3),
            ('3:4', 3 / 4),
            ('16:9', 16 / 9),
            ('9:16', 9 / 16),
          ].map((entry) => _ratioChip(entry.$1, entry.$2)).toList(),
        ),
        const SizedBox(height: 6),
        _valueSlider(
          'Straighten',
          _controller.draft.straighten,
          -math.pi / 12,
          math.pi / 12,
          (value) => _controller.update((draft) => draft.copyWith(straighten: value)),
          onStart: _beginAdjustment,
          onEnd: _endAdjustment,
        ),
        const Text(
          'Drag the crop frame. Double-tap the canvas to reset zoom.',
          style: TextStyle(color: Colors.white54, fontSize: 11),
        ),
      ],
    );
  }

  Widget _ratioChip(String label, double? ratio) {
    return OutlinedButton(
      onPressed: () => _setAspectRatio(ratio),
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        side: const BorderSide(color: Colors.white24),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(label, style: const TextStyle(fontSize: 11)),
    );
  }

  Widget _buildAdjustPanel() {
    final draft = _controller.draft;
    final items = <(String, double)>[
      ('Brightness', draft.brightness),
      ('Exposure', draft.exposure),
      ('Contrast', draft.contrast),
      ('Saturation', draft.saturation),
      ('Temperature', draft.temperature),
      ('Tint', draft.tint),
      ('Highlights', draft.highlights),
      ('Shadows', draft.shadows),
      ('Fade', draft.fade),
      ('Vignette', draft.vignette),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: items.map((item) => _valueSlider(
        item.$1,
        item.$2,
        -1,
        1,
        (value) => _setAdjustment(item.$1, value),
        onStart: _beginAdjustment,
        onEnd: _endAdjustment,
      )).toList(),
    );
  }

  Widget _buildDrawPanel() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 5,
          children: AttachmentPhotoBrushType.values.map((type) {
            final label = switch (type) {
              AttachmentPhotoBrushType.pen => 'Pen',
              AttachmentPhotoBrushType.marker => 'Marker',
              AttachmentPhotoBrushType.neon => 'Neon',
              AttachmentPhotoBrushType.eraser => 'Eraser',
            };
            return ChoiceChip(
              label: Text(label),
              selected: _brush == type,
              onSelected: (_) => setState(() => _brush = type),
            );
          }).toList(),
        ),
        const SizedBox(height: 6),
        _buildColorPalette(),
        _valueSlider(
          'Brush size',
          _brushWidth,
          .003,
          .06,
          (value) => setState(() => _brushWidth = value),
        ),
        _valueSlider(
          'Smoothing',
          _brushSmoothing,
          0,
          1,
          (value) => setState(() => _brushSmoothing = value),
        ),
      ],
    );
  }

  Widget _buildColorPalette() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        ..._palette.map((color) {
          final selected = color.value == _drawColor;
          return GestureDetector(
            onTap: () => setState(() => _drawColor = color.value),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
              width: 25,
              height: 25,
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
        }),
        IconButton(
          tooltip: 'Custom color',
          onPressed: _pickColor,
          icon: const Icon(Icons.colorize, color: Colors.white),
        ),
      ],
    );
  }

  Widget _buildTextPanel() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _smallAction(Icons.add, 'Add text', _addText),
            _smallAction(Icons.format_bold, 'Bold', () {
              setState(() => _textBold = !_textBold);
            }),
            _smallAction(Icons.format_italic, 'Italic', () {
              setState(() => _textItalic = !_textItalic);
            }),
            _smallAction(Icons.delete_outline, 'Clear', () {
              _controller.update((draft) => draft.copyWith(textOverlays: const []));
            }),
          ],
        ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          children: AttachmentPhotoTextBackground.values.map((background) {
            final label = switch (background) {
              AttachmentPhotoTextBackground.none => 'Plain',
              AttachmentPhotoTextBackground.solid => 'Solid',
              AttachmentPhotoTextBackground.rounded => 'Rounded',
              AttachmentPhotoTextBackground.outline => 'Outline',
            };
            return ChoiceChip(
              label: Text(label),
              selected: _textBackground == background,
              onSelected: (_) => setState(() => _textBackground = background),
            );
          }).toList(),
        ),
        _valueSlider(
          'Text size',
          _textSize,
          .025,
          .16,
          (value) => setState(() => _textSize = value),
        ),
        const Text(
          'Drag text on the canvas to reposition it.',
          style: TextStyle(color: Colors.white54, fontSize: 11),
        ),
      ],
    );
  }

  Widget _buildStickerPanel() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _smallAction(Icons.add_reaction_outlined, 'Add sticker', _chooseSticker),
        const Text(
          'Drag a sticker to move it. Sticker packs can be connected here later.',
          style: TextStyle(color: Colors.white54, fontSize: 11),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 5),
        _smallAction(Icons.delete_outline, 'Clear stickers', () {
          _controller.update((draft) => draft.copyWith(stickerOverlays: const []));
        }),
      ],
    );
  }

  Widget _buildBlurPanel() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 7,
          children: AttachmentPhotoBlurType.values.map((type) {
            final label = switch (type) {
              AttachmentPhotoBlurType.radial => 'Radial',
              AttachmentPhotoBlurType.linear => 'Linear',
              AttachmentPhotoBlurType.brush => 'Brush',
            };
            return ChoiceChip(
              label: Text(label),
              selected: _blurType == type,
              onSelected: (_) => setState(() => _blurType = type),
            );
          }).toList(),
        ),
        _valueSlider(
          'Blur strength',
          _blurStrength,
          1,
          28,
          (value) => setState(() => _blurStrength = value),
        ),
        const Text(
          'Drag across the photo to place a blur region.',
          style: TextStyle(color: Colors.white54, fontSize: 11),
        ),
        _smallAction(Icons.delete_outline, 'Clear blur', () {
          _controller.update((draft) => draft.copyWith(blurMasks: const []));
        }),
      ],
    );
  }

  Widget _buildShapesPanel() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          children: AttachmentPhotoShapeType.values.map((type) {
            final label = switch (type) {
              AttachmentPhotoShapeType.line => 'Line',
              AttachmentPhotoShapeType.arrow => 'Arrow',
              AttachmentPhotoShapeType.rectangle => 'Rectangle',
              AttachmentPhotoShapeType.ellipse => 'Circle',
              AttachmentPhotoShapeType.star => 'Star',
              AttachmentPhotoShapeType.speechBubble => 'Bubble',
            };
            return ChoiceChip(
              label: Text(label),
              selected: _shape == type,
              onSelected: (_) => setState(() => _shape = type),
            );
          }).toList(),
        ),
        _buildColorPalette(),
        _valueSlider(
          'Line width',
          _shapeWidth,
          .002,
          .04,
          (value) => setState(() => _shapeWidth = value),
        ),
        const Text(
          'Drag on the photo to place a shape.',
          style: TextStyle(color: Colors.white54, fontSize: 11),
        ),
      ],
    );
  }

  Widget _smallAction(IconData icon, String label, VoidCallback onPressed) {
    return TextButton.icon(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      ),
      icon: Icon(icon, size: 17),
      label: Text(label, style: const TextStyle(fontSize: 11)),
    );
  }

  Widget _valueSlider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged, {
    VoidCallback? onStart,
    ValueChanged<double>? onEnd,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 92,
          child: Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 11),
          ),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max).toDouble(),
            min: min,
            max: max,
            onChangeStart: (_) => onStart?.call(),
            onChanged: onChanged,
            onChangeEnd: onEnd,
          ),
        ),
        SizedBox(
          width: 34,
          child: Text(
            value.toStringAsFixed(1),
            textAlign: TextAlign.end,
            style: const TextStyle(color: Colors.white54, fontSize: 10),
          ),
        ),
      ],
    );
  }

  Widget _buildEditorBody(ui.Image image) {
    return Column(
      children: [
        _buildHeader(),
        Expanded(
          child: ColoredBox(
            color: const Color(0xFF090B0E),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) => AttachmentPhotoEditorCanvas(
                  image: image,
                  draft: _controller.draft,
                  tool: _tool,
                  showCropOverlay: _tool == AttachmentPhotoEditorTool.crop,
                  showLayerSelection:
                      _tool == AttachmentPhotoEditorTool.text ||
                      _tool == AttachmentPhotoEditorTool.sticker,
                  onPointerStart: _onCanvasStart,
                  onPointerUpdate: _onCanvasUpdate,
                  onPointerEnd: _onCanvasEnd,
                ),
              ),
            ),
          ),
        ),
        ColoredBox(
          color: const Color(0xFF171B22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildToolBar(),
              const Divider(height: 1, color: Colors.white12),
              _buildToolPanel(),
            ],
          ),
        ),
        if (widget.selectionAccessory != null) widget.selectionAccessory!,
      ],
    );
  }

  Widget _buildEditorContent() {
    final image = _image;
    if (image == null) {
      return Column(
        children: [
          _buildHeader(),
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
    return _buildEditorBody(image);
  }

  @override
  Widget build(BuildContext context) {
    final content = AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => _buildEditorContent(),
    );
    if (widget.embedded) return content;
    return Material(
      color: const Color(0xFF101216),
      child: SafeArea(child: content),
    );
  }
}

enum _CropHandle { move, topLeft, topRight, bottomLeft, bottomRight }
