import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'attachment_photo_edit_models.dart';
import 'attachment_photo_editor_engine.dart';

enum AttachmentPhotoEditorTool {
  crop,
  adjust,
  draw,
  text,
  sticker,
  blur,
  shapes,
}

class AttachmentPhotoEditorCanvas extends StatefulWidget {
  const AttachmentPhotoEditorCanvas({
    super.key,
    required this.image,
    required this.draft,
    required this.tool,
    required this.onPointerStart,
    required this.onPointerUpdate,
    required this.onPointerEnd,
    this.showCropOverlay = false,
    this.showLayerSelection = false,
  });

  final ui.Image image;
  final AttachmentPhotoEditDraft draft;
  final AttachmentPhotoEditorTool tool;
  final ValueChanged<AttachmentPhotoPoint> onPointerStart;
  final ValueChanged<AttachmentPhotoPoint> onPointerUpdate;
  final VoidCallback onPointerEnd;
  final bool showCropOverlay;
  final bool showLayerSelection;

  @override
  State<AttachmentPhotoEditorCanvas> createState() =>
      _AttachmentPhotoEditorCanvasState();
}

class _AttachmentPhotoEditorCanvasState extends State<AttachmentPhotoEditorCanvas> {
  double _zoom = 1;
  double _startZoom = 1;
  Offset _pan = Offset.zero;
  Offset _startPan = Offset.zero;
  Offset _startFocalPoint = Offset.zero;
  bool _pinching = false;

  Size _logicalImageSize() {
    return widget.showCropOverlay
        ? AttachmentPhotoEditorService.transformedBounds(widget.image, widget.draft)
        : AttachmentPhotoEditorService.outputSize(widget.image, widget.draft);
  }

  Rect _photoRect(Size canvasSize) {
    final fitted = applyBoxFit(BoxFit.contain, _logicalImageSize(), canvasSize);
    return Alignment.center.inscribe(fitted.destination, Offset.zero & canvasSize);
  }

  AttachmentPhotoPoint? _normalisedPoint(Offset localPosition, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final untransformed = (localPosition - center - _pan) / _zoom + center;
    final rect = _photoRect(size);
    if (!rect.contains(untransformed)) return null;
    return AttachmentPhotoPoint(
      ((untransformed.dx - rect.left) / rect.width).clamp(0, 1).toDouble(),
      ((untransformed.dy - rect.top) / rect.height).clamp(0, 1).toDouble(),
    );
  }

  void _onScaleStart(ScaleStartDetails details) {
    _startZoom = _zoom;
    _startPan = _pan;
    _startFocalPoint = details.localFocalPoint;
    _pinching = details.pointerCount > 1;
    if (!_pinching) {
      final point = _normalisedPoint(details.localFocalPoint, context.size ?? Size.zero);
      if (point != null) widget.onPointerStart(point);
    }
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    if (details.pointerCount > 1) {
      if (!_pinching) {
        widget.onPointerEnd();
        _pinching = true;
        _startZoom = _zoom;
        _startPan = _pan;
        _startFocalPoint = details.localFocalPoint;
      }
      final nextZoom = (_startZoom * details.scale).clamp(1.0, 5.0).toDouble();
      final nextPan = _startPan + details.localFocalPoint - _startFocalPoint;
      setState(() {
        _zoom = nextZoom;
        _pan = nextPan;
      });
      return;
    }
    if (_pinching) return;
    final point = _normalisedPoint(details.localFocalPoint, context.size ?? Size.zero);
    if (point != null) widget.onPointerUpdate(point);
  }

  void _onScaleEnd(ScaleEndDetails details) {
    if (!_pinching) widget.onPointerEnd();
    _pinching = false;
  }

  void _resetZoom() {
    setState(() {
      _zoom = 1;
      _pan = Offset.zero;
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onScaleStart: _onScaleStart,
          onScaleUpdate: _onScaleUpdate,
          onScaleEnd: _onScaleEnd,
          onDoubleTap: _resetZoom,
          child: ClipRect(
            child: CustomPaint(
              size: size,
              painter: _AttachmentPhotoEditorCanvasPainter(
                image: widget.image,
                draft: widget.draft,
                zoom: _zoom,
                pan: _pan,
                showCropOverlay: widget.showCropOverlay,
                showLayerSelection: widget.showLayerSelection,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AttachmentPhotoEditorCanvasPainter extends CustomPainter {
  const _AttachmentPhotoEditorCanvasPainter({
    required this.image,
    required this.draft,
    required this.zoom,
    required this.pan,
    required this.showCropOverlay,
    required this.showLayerSelection,
  });

  final ui.Image image;
  final AttachmentPhotoEditDraft draft;
  final double zoom;
  final Offset pan;
  final bool showCropOverlay;
  final bool showLayerSelection;

  @override
  void paint(Canvas canvas, Size size) {
    final logicalSize = showCropOverlay
        ? AttachmentPhotoEditorService.transformedBounds(image, draft)
        : AttachmentPhotoEditorService.outputSize(image, draft);
    final fitted = applyBoxFit(BoxFit.contain, logicalSize, size);
    final rect = Alignment.center.inscribe(fitted.destination, Offset.zero & size);

    canvas.save();
    final center = Offset(size.width / 2, size.height / 2);
    canvas.translate(center.dx + pan.dx, center.dy + pan.dy);
    canvas.scale(zoom);
    canvas.translate(-center.dx, -center.dy);
    canvas.clipRect(rect);
    canvas.translate(rect.left, rect.top);
    AttachmentPhotoEditorService.paintDraft(
      canvas,
      rect.size,
      image,
      draft,
      showCropOverlay: showCropOverlay,
      showLayerSelection: showLayerSelection,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AttachmentPhotoEditorCanvasPainter oldDelegate) {
    return oldDelegate.image != image ||
        oldDelegate.draft != draft ||
        oldDelegate.zoom != zoom ||
        oldDelegate.pan != pan ||
        oldDelegate.showCropOverlay != showCropOverlay ||
        oldDelegate.showLayerSelection != showLayerSelection;
  }
}

/// Lightweight, independently-owned preview used by the shared media viewer.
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

class _AttachmentPhotoDraftPreviewState extends State<AttachmentPhotoDraftPreview> {
  ui.Image? _image;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AttachmentPhotoDraftPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) _load();
  }

  Future<void> _load() async {
    final oldImage = _image;
    _image = null;
    _failed = false;
    oldImage?.dispose();
    try {
      final image = await AttachmentPhotoEditorService.decodeImage(widget.filePath);
      if (!mounted) {
        image.dispose();
        return;
      }
      setState(() => _image = image);
    } catch (error) {
      debugPrint('Could not render photo edit preview: $error');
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
            ? const Icon(Icons.broken_image_outlined, color: Colors.white70)
            : const CircularProgressIndicator(strokeWidth: 2),
      );
    }
    return CustomPaint(
      painter: _AttachmentPhotoDraftPreviewPainter(
        image: image,
        draft: widget.draft,
      ),
      child: const SizedBox.expand(),
    );
  }
}

class _AttachmentPhotoDraftPreviewPainter extends CustomPainter {
  const _AttachmentPhotoDraftPreviewPainter({
    required this.image,
    required this.draft,
  });

  final ui.Image image;
  final AttachmentPhotoEditDraft draft;

  @override
  void paint(Canvas canvas, Size size) {
    AttachmentPhotoEditorService.paintDraft(canvas, size, image, draft);
  }

  @override
  bool shouldRepaint(covariant _AttachmentPhotoDraftPreviewPainter oldDelegate) {
    return oldDelegate.image != image || oldDelegate.draft != draft;
  }
}
