import 'dart:io';
import 'dart:math' as math;

import 'package:custom_image_crop/custom_image_crop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

/// Shared profile-photo entry point used by Settings and the profile gallery.
/// Camera and gallery intentionally converge on the same crop editor.
Future<File?> pickAndCropZenoraProfilePhoto(
  BuildContext context,
  ImagePicker picker,
) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    backgroundColor: const Color(0xFF202127),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.camera_alt_outlined, color: Colors.white),
            title: const Text('Take photo', style: TextStyle(color: Colors.white)),
            onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined, color: Colors.white),
            title: const Text('Choose from gallery', style: TextStyle(color: Colors.white)),
            onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (source == null || !context.mounted) return null;

  final picked = await picker.pickImage(
    source: source,
    imageQuality: 100,
    requestFullMetadata: true,
  );
  if (picked == null || !context.mounted) return null;

  return Navigator.of(context).push<File>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => ZenoraProfilePhotoCropScreen(sourceFile: File(picked.path)),
    ),
  );
}

/// Telegram-inspired, square-output profile crop editor.
/// The visible guide is circular, while the exported bitmap remains square.
class ZenoraProfilePhotoCropScreen extends StatefulWidget {
  final File sourceFile;

  const ZenoraProfilePhotoCropScreen({super.key, required this.sourceFile});

  @override
  State<ZenoraProfilePhotoCropScreen> createState() =>
      _ZenoraProfilePhotoCropScreenState();
}

class _ZenoraProfilePhotoCropScreenState
    extends State<ZenoraProfilePhotoCropScreen> {
  late final CustomImageCropController _controller;
  bool _flipHorizontal = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _controller = CustomImageCropController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _rotate() {
    if (_saving) return;
    _controller.addTransition(CropImageData(angle: math.pi / 2));
  }

  void _flip() {
    if (_saving) return;
    setState(() => _flipHorizontal = !_flipHorizontal);
  }

  Future<void> _confirm() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final cropped = await _controller.onCropImage();
      if (cropped == null) {
        throw StateError('The crop operation returned no image.');
      }

      // Flip only the final square bitmap. This keeps the crop viewport and
      // focal point stable while producing the same result as a mirrored canvas.
      final decoded = img.decodeImage(cropped.bytes);
      if (decoded == null) {
        throw StateError('Could not decode the cropped profile image.');
      }
      final output = _flipHorizontal ? img.flipHorizontal(decoded) : decoded;
      final bytes = img.encodeJpg(output, quality: 94);

      final directory = Directory(
        '${(await getTemporaryDirectory()).path}/zenora_profile_crop',
      );
      await directory.create(recursive: true);
      final file = File(
        '${directory.path}/profile_${DateTime.now().microsecondsSinceEpoch}.jpg',
      );
      await file.writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      Navigator.of(context).pop(file);
    } catch (error) {
      debugPrint('[Zenora profile crop] export failed: $error');
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not crop this photo.')),
        );
      }
    }
  }

  Widget _toolButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) {
    return IconButton(
      tooltip: tooltip,
      onPressed: _saving ? null : onPressed,
      icon: Icon(icon, color: Colors.white, size: 27),
      splashRadius: 24,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.black,
        systemNavigationBarColor: Colors.black,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Cancel',
                      onPressed: _saving ? null : () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                    ),
                    const Expanded(
                      child: Text(
                        'Crop photo',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 48),
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                  child: CustomImageCrop(
                    key: ValueKey(widget.sourceFile.path),
                    cropController: _controller,
                    image: FileImage(widget.sourceFile),
                    backgroundColor: Colors.black,
                    overlayColor: const Color(0x99000000),
                    shape: CustomCropShape.Circle,
                    maskShape: CustomCropShape.Square,
                    cropPercentage: 0.86,
                    canRotate: false,
                    canMove: true,
                    canScale: true,
                    forceInsideCropArea: true,
                    imageFit: CustomImageFit.fillCropSpace,
                    customProgressIndicator: const CircularProgressIndicator(
                      color: Colors.white,
                    ),
                    pathPaint: Paint()
                      ..color = Colors.white
                      ..strokeWidth = 1.4
                      ..style = PaintingStyle.stroke,
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 4, bottom: 12),
                child: Text(
                  'Drag to position · Pinch to zoom',
                  style: TextStyle(color: Colors.white60, fontSize: 12),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        height: 62,
                        decoration: BoxDecoration(
                          color: const Color(0xFF242529),
                          borderRadius: BorderRadius.circular(34),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            _toolButton(
                              icon: Icons.rotate_right_rounded,
                              tooltip: 'Rotate 90°',
                              onPressed: _rotate,
                            ),
                            _toolButton(
                              icon: Icons.flip_rounded,
                              tooltip: 'Flip horizontally',
                              onPressed: _flip,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Material(
                      color: const Color(0xFF3978F6),
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _saving ? null : _confirm,
                        child: SizedBox(
                          width: 66,
                          height: 66,
                          child: Center(
                            child: _saving
                                ? const SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.4,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(
                                    Icons.check_rounded,
                                    color: Colors.white,
                                    size: 34,
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
