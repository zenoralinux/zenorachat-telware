import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_profile_repository.dart';
import 'package:telware_cross_platform/features/user/view/screens/zenora_profile_photo_crop_screen.dart';
import 'package:vector_math/vector_math_64.dart' show Matrix4;

Future<void> showZenoraProfilePhotoViewer({
  required BuildContext context,
  List<Map<String, dynamic>> photos = const <Map<String, dynamic>>[],
  int initialIndex = 0,
  required String title,
  required int ownerId,
  required bool isOwnProfile,
  Future<void> Function()? onChanged,
  Future<List<Map<String, dynamic>>> Function()? loadPhotos,
  Uint8List? initialPreviewBytes,
  bool? canManagePhotos,
  Future<List<Map<String, dynamic>>> Function(File file)? uploadPhoto,
  Future<void> Function(int photoId)? setCurrentPhoto,
  Future<void> Function(int photoId)? deletePhoto,
}) async {
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'Profile photos',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (context, animation, secondaryAnimation) =>
        ZenoraProfilePhotoViewer(
      photos: photos,
      initialIndex: initialIndex,
      title: title,
      ownerId: ownerId,
      isOwnProfile: isOwnProfile,
      loadPhotos: loadPhotos,
      initialPreviewBytes: initialPreviewBytes,
      canManagePhotos: canManagePhotos,
      uploadPhoto: uploadPhoto,
      setCurrentPhoto: setCurrentPhoto,
      deletePhoto: deletePhoto,
    ),
    transitionBuilder: (context, animation, secondaryAnimation, child) =>
        FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
      child: ScaleTransition(
        scale: Tween<double>(begin: .985, end: 1).animate(
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
        ),
        child: child,
      ),
    ),
  );
  await onChanged?.call();
}

/// Full-screen profile gallery viewer using the same dark media-viewer
/// language as ZenoraChat. It is an overlay inside the existing profile page,
/// not a new navigation route.
class ZenoraProfilePhotoViewer extends StatefulWidget {
  final List<Map<String, dynamic>> photos;
  final int initialIndex;
  final String title;
  final int ownerId;
  final bool isOwnProfile;
  final Future<List<Map<String, dynamic>>> Function()? loadPhotos;
  final Uint8List? initialPreviewBytes;
  final bool? canManagePhotos;
  final Future<List<Map<String, dynamic>>> Function(File file)? uploadPhoto;
  final Future<void> Function(int photoId)? setCurrentPhoto;
  final Future<void> Function(int photoId)? deletePhoto;

  const ZenoraProfilePhotoViewer({
    super.key,
    required this.photos,
    required this.initialIndex,
    required this.title,
    required this.ownerId,
    required this.isOwnProfile,
    this.loadPhotos,
    this.initialPreviewBytes,
    this.canManagePhotos,
    this.uploadPhoto,
    this.setCurrentPhoto,
    this.deletePhoto,
  });

  @override
  State<ZenoraProfilePhotoViewer> createState() =>
      _ZenoraProfilePhotoViewerState();
}

class _ZenoraProfilePhotoViewerState extends State<ZenoraProfilePhotoViewer> {
  // Keep the personal-profile repository lazy. Room galleries inject
  // their own callbacks and must not initialize the personal API client.
  ZenoraProfileRepository get _repository => ZenoraProfileRepository.instance;
  final ImagePicker _picker = ImagePicker();
  final PageController _pageController = PageController();
  final TransformationController _transform = TransformationController();
  final Map<String, Future<Uint8List?>> _imageCache =
      <String, Future<Uint8List?>>{};

  late List<Map<String, dynamic>> _photos;
  int _index = 0;
  double _scale = 1;
  double _dragOffset = 0;
  bool _controlsVisible = true;
  bool _busy = false;
  bool _isLoadingGallery = false;
  bool _draggingToDismiss = false;
  bool _controlsBeforeDrag = true;

  bool get _canManagePhotos => widget.canManagePhotos ?? widget.isOwnProfile;

  Map<String, dynamic> get _current =>
      _photos.isEmpty ? <String, dynamic>{} : _photos[_index];

  bool _isCurrent(Map<String, dynamic> photo) {
    final value = photo['is_current'];
    return value == true || value == 1 || value == '1';
  }

  int _photoId(Map<String, dynamic> photo) =>
      int.tryParse((photo['id'] ?? '').toString()) ?? 0;

  String _photoUrl(Map<String, dynamic> photo, {required bool full}) {
    final raw = full
        ? (photo['full_url'] ?? photo['url'])
        : (photo['thumbnail_url'] ?? photo['full_url'] ?? photo['url']);
    return (raw ?? '').toString().trim();
  }

  Future<Uint8List?> _imageFor(
    Map<String, dynamic> photo, {
    required bool full,
  }) {
    final url = _photoUrl(photo, full: full);
    if (url.isEmpty) return Future<Uint8List?>.value(null);
    final key = (full ? 'full:' : 'thumb:') + url;
    return _imageCache.putIfAbsent(
      key,
      () => _repository.downloadPhotoUrl(url),
    );
  }

  @override
  void initState() {
    super.initState();
    _photos = widget.photos
        .map((photo) => Map<String, dynamic>.from(photo))
        .toList();
    _index = _photos.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, _photos.length - 1).toInt();
    _isLoadingGallery = widget.loadPhotos != null;
    _transform.addListener(_onTransformChanged);
    if (widget.loadPhotos != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refreshGallery();
      });
    }
  }

  @override
  void dispose() {
    _transform.removeListener(_onTransformChanged);
    _transform.dispose();
    _pageController.dispose();
    super.dispose();
  }

  void _onTransformChanged() {
    final nextScale = _transform.value.getMaxScaleOnAxis();
    if ((nextScale - _scale).abs() > .015 && mounted) {
      setState(() => _scale = nextScale);
    }
  }

  void _resetZoom() {
    _transform.value = Matrix4.identity();
    if (mounted) setState(() => _scale = 1);
  }

  void _toggleZoom() {
    if (_scale > 1.05) {
      _resetZoom();
    } else {
      _transform.value = Matrix4.identity()..scale(2.2);
      if (mounted) setState(() => _scale = 2.2);
    }
  }

  void _onPageChanged(int index) {
    _resetZoom();
    setState(() {
      _index = index;
      _dragOffset = 0;
      _draggingToDismiss = false;
    });
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    if (_scale > 1.01 || _photos.isEmpty) return;
    setState(() {
      if (!_draggingToDismiss) _controlsBeforeDrag = _controlsVisible;
      _draggingToDismiss = true;
      _controlsVisible = false;
      _dragOffset = (_dragOffset + details.delta.dy).clamp(-620.0, 620.0).toDouble();
    });
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    if (!_draggingToDismiss) return;
    final velocity = details.primaryVelocity ?? 0;
    final distanceDismiss = _dragOffset.abs() > 112;
    final velocityDismiss = _dragOffset < 0 ? velocity < -850 : velocity > 850;
    if (distanceDismiss || velocityDismiss) {
      Navigator.of(context).maybePop();
      return;
    }
    setState(() {
      _dragOffset = 0;
      _draggingToDismiss = false;
      _controlsVisible = _controlsBeforeDrag;
    });
  }

  Future<void> _refreshGallery({int? preferredPhotoId}) async {
    if (widget.ownerId <= 0 && widget.loadPhotos == null) return;
    if (mounted) setState(() => _isLoadingGallery = true);
    try {
      final photos = widget.loadPhotos != null
          ? await widget.loadPhotos!()
          : await _repository.fetchProfilePhotos(widget.ownerId);
      if (!mounted) return;
      var nextIndex = 0;
      if (preferredPhotoId != null) {
        final match = photos.indexWhere(
          (photo) => _photoId(photo) == preferredPhotoId,
        );
        if (match >= 0) nextIndex = match;
      } else {
        final currentIndex = photos.indexWhere(_isCurrent);
        if (currentIndex >= 0) nextIndex = currentIndex;
      }
      setState(() {
        _photos = photos;
        _index = photos.isEmpty ? 0 : nextIndex;
        _imageCache.clear();
        _busy = false;
        _isLoadingGallery = false;
      });
      if (_pageController.hasClients && photos.isNotEmpty) {
        _pageController.jumpToPage(_index);
      }
      _resetZoom();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _isLoadingGallery = false;
      });
      debugPrint('[Zenora profile viewer] gallery load failed: $error');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not load profile photos.')),
      );
    }
  }

  Future<void> _addPhoto() async {
    if (!_canManagePhotos || _busy) return;
    try {
      final cropped = await pickAndCropZenoraProfilePhoto(context, _picker);
      if (cropped == null || !mounted) return;
      setState(() => _busy = true);
      final uploaded = widget.uploadPhoto != null
          ? await widget.uploadPhoto!(cropped)
          : await _repository.uploadProfilePhoto(cropped);
      final newCurrent = uploaded.firstWhere(
        (photo) => _isCurrent(photo),
        orElse: () => uploaded.isEmpty ? <String, dynamic>{} : uploaded.first,
      );
      await _refreshGallery(
        preferredPhotoId: _photoId(newCurrent) > 0
            ? _photoId(newCurrent)
            : null,
      );
    } catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profile photo upload failed.')),
        );
      }
      debugPrint('[Zenora profile viewer] upload failed: ' + error.toString());
    }
  }

  Future<void> _setCurrentPhoto() async {
    if (!_canManagePhotos || _photos.isEmpty || _busy) return;
    final id = _photoId(_current);
    if (id <= 0 || _isCurrent(_current)) return;
    setState(() => _busy = true);
    try {
      if (widget.setCurrentPhoto != null) {
        await widget.setCurrentPhoto!(id);
      } else {
        await _repository.setProfilePhotoAsCurrent(id);
      }
      await _refreshGallery(preferredPhotoId: id);
    } catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not set the main profile photo.')),
        );
      }
      debugPrint('[Zenora profile viewer] set-current failed: ' + error.toString());
    }
  }

  Future<void> _deletePhoto() async {
    if (!_canManagePhotos || _photos.isEmpty || _busy) return;
    final id = _photoId(_current);
    if (id <= 0) return;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete profile photo?'),
        content: const Text(
          'This photo will be removed from your profile gallery.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    setState(() => _busy = true);
    try {
      if (widget.deletePhoto != null) {
        await widget.deletePhoto!(id);
      } else {
        await _repository.deleteProfilePhoto(id);
      }
      await _refreshGallery();
      if (_photos.isEmpty && !_canManagePhotos && mounted) {
        Navigator.of(context).maybePop();
      }
    } catch (error) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not delete the profile photo.')),
        );
      }
      debugPrint('[Zenora profile viewer] delete failed: ' + error.toString());
    }
  }

  void _toggleChrome() {
    setState(() => _controlsVisible = !_controlsVisible);
  }

  Widget _buildPhotoPage(int index) {
    final photo = _photos[index];
    // Start both requests together. Show the thumbnail as soon as it arrives,
    // while the full image continues downloading and reports circular progress.
    final thumbnailFuture = _imageFor(photo, full: false);
    final fullFuture = _imageFor(photo, full: true);
    return FutureBuilder<Uint8List?>(
      future: thumbnailFuture,
      builder: (context, thumbnailSnapshot) {
        final thumbnail = thumbnailSnapshot.data;
        return FutureBuilder<Uint8List?>(
          future: fullFuture,
          builder: (context, fullSnapshot) {
            final fullBytes = fullSnapshot.data;
            if (fullBytes != null) return _interactivePhoto(fullBytes);
            if (fullSnapshot.connectionState == ConnectionState.waiting) {
              return Stack(
                fit: StackFit.expand,
                alignment: Alignment.center,
                children: [
                  if (thumbnail != null)
                    _interactivePhoto(thumbnail)
                  else if (widget.initialPreviewBytes != null && _index == index)
                    _interactivePhoto(widget.initialPreviewBytes!)
                  else
                    const SizedBox.expand(),
                  const Center(
                    child: SizedBox(
                      width: 38,
                      height: 38,
                      child: CircularProgressIndicator(
                        color: Colors.white70,
                        strokeWidth: 2.4,
                      ),
                    ),
                  ),
                ],
              );
            }
            if (thumbnail != null) return _interactivePhoto(thumbnail);
            return const Center(
              child: Icon(
                Icons.broken_image_outlined,
                color: Colors.white54,
                size: 48,
              ),
            );
          },
        );
      },
    );
  }

  Widget _interactivePhoto(Uint8List bytes) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final viewportHeight = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _toggleChrome,
          onDoubleTap: _toggleZoom,
          child: Center(
            child: InteractiveViewer(
              transformationController: _transform,
              minScale: 1,
              maxScale: 4,
              panEnabled: _scale > 1.01,
              scaleEnabled: true,
              onInteractionEnd: (_) => _onTransformChanged(),
              child: SizedBox(
                key: const ValueKey<String>('zenora-profile-photo-viewport'),
                width: viewportWidth,
                height: viewportHeight,
                child: Image.memory(
                  bytes,
                  width: viewportWidth,
                  height: viewportHeight,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildFilmstrip() {
    if (_photos.length <= 1) return const SizedBox.shrink();
    return SizedBox(
      height: 66,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        scrollDirection: Axis.horizontal,
        itemCount: _photos.length,
        separatorBuilder: (_, __) => const SizedBox(width: 7),
        itemBuilder: (context, index) {
          final selected = index == _index;
          return InkWell(
            onTap: () {
              if (_pageController.hasClients) {
                _pageController.animateToPage(
                  index,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                );
              }
            },
            borderRadius: BorderRadius.circular(7),
            child: Container(
              width: 52,
              height: 52,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(7),
                border: Border.all(
                  color: selected ? Colors.white : Colors.white24,
                  width: selected ? 2 : 1,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: FutureBuilder<Uint8List?>(
                  future: _imageFor(_photos[index], full: false),
                  builder: (context, snapshot) {
                    if (snapshot.data == null) {
                      return const ColoredBox(
                        color: Color(0xFF252525),
                        child: Icon(
                          Icons.person_outline_rounded,
                          color: Colors.white54,
                          size: 21,
                        ),
                      );
                    }
                    return Image.memory(
                      snapshot.data!,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                    );
                  },
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final date = (_current['created_at'] ?? '').toString();
    final selectedIsCurrent = _photos.isNotEmpty && _isCurrent(_current);
    final dragDistance = _dragOffset.abs();
    final dragOpacity = (1 - (dragDistance / 900)).clamp(.45, 1.0);
    final scrimOpacity = (1 - (dragDistance / 420)).clamp(0.0, 1.0);

    return Material(
      color: Colors.transparent,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: Colors.black.withOpacity(scrimOpacity)),
          SafeArea(
            child: Transform.translate(
          offset: Offset(0, _dragOffset),
          child: Opacity(
            opacity: dragOpacity,
            child: Column(
              children: [
                if (_controlsVisible)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Back',
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: const Icon(
                            Icons.arrow_back_rounded,
                            color: Colors.white,
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (date.isNotEmpty)
                                Text(
                                  date,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (_photos.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white12,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: Colors.white24),
                            ),
                            child: Text(
                              (_index + 1).toString() +
                                  ' / ' +
                                  _photos.length.toString(),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontFeatures: <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        if (_canManagePhotos)
                          PopupMenuButton<String>(
                            enabled: !_busy,
                            color: const Color(0xFF24262C),
                            icon: const Icon(
                              Icons.more_vert_rounded,
                              color: Colors.white,
                            ),
                            onSelected: (value) {
                              if (value == 'add') _addPhoto();
                              if (value == 'main') _setCurrentPhoto();
                              if (value == 'delete') _deletePhoto();
                            },
                            itemBuilder: (context) => [
                              const PopupMenuItem(
                                value: 'add',
                                child: Text(
                                  'Add photo',
                                  style: TextStyle(color: Colors.white),
                                ),
                              ),
                              if (_photos.isNotEmpty && !selectedIsCurrent)
                                const PopupMenuItem(
                                  value: 'main',
                                  child: Text(
                                    'Set as main photo',
                                    style: TextStyle(color: Colors.white),
                                  ),
                                ),
                              if (_photos.isNotEmpty)
                                const PopupMenuItem(
                                  value: 'delete',
                                  child: Text(
                                    'Delete photo',
                                    style: TextStyle(color: Colors.white),
                                  ),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                Expanded(
                  child: _photos.isEmpty
                      ? _isLoadingGallery
                          ? Stack(
                              fit: StackFit.expand,
                              alignment: Alignment.center,
                              children: [
                                if (widget.initialPreviewBytes != null)
                                  _interactivePhoto(widget.initialPreviewBytes!),
                                const Center(
                                  child: SizedBox(
                                    width: 42,
                                    height: 42,
                                    child: CircularProgressIndicator(
                                      color: Colors.white70,
                                      strokeWidth: 2.5,
                                    ),
                                  ),
                                ),
                              ],
                            )
                          : Center(
                          child: _canManagePhotos
                              ? Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.add_a_photo_outlined,
                                      color: Colors.white54,
                                      size: 46,
                                    ),
                                    const SizedBox(height: 12),
                                    const Text(
                                      'No profile photos yet',
                                      style: TextStyle(color: Colors.white70),
                                    ),
                                    const SizedBox(height: 16),
                                    FilledButton.icon(
                                      onPressed: _busy ? null : _addPhoto,
                                      icon: const Icon(Icons.add_photo_alternate),
                                      label: const Text('Add photo'),
                                    ),
                                  ],
                                )
                              : const Text(
                                  'No profile photos',
                                  style: TextStyle(color: Colors.white70),
                                ),
                        )
                      : GestureDetector(
                          onVerticalDragUpdate: _scale <= 1.01
                              ? _onVerticalDragUpdate
                              : null,
                          onVerticalDragEnd: _scale <= 1.01
                              ? _onVerticalDragEnd
                              : null,
                          child: PageView.builder(
                            controller: _pageController,
                            itemCount: _photos.length,
                            onPageChanged: _onPageChanged,
                            itemBuilder: (context, index) =>
                                _buildPhotoPage(index),
                          ),
                        ),
                ),
                if (_controlsVisible) ...[
                  _buildFilmstrip(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _scale > 1.01
                                ? 'Drag to move · Double tap to reset'
                                : 'Swipe to browse · Pinch to zoom',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 11,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: _scale > 1.01 ? 'Reset zoom' : 'Zoom',
                          onPressed: _toggleZoom,
                          icon: Icon(
                            _scale > 1.01
                                ? Icons.zoom_out_map_rounded
                                : Icons.zoom_in_rounded,
                            color: Colors.white,
                          ),
                        ),
                        if (_canManagePhotos && _photos.isNotEmpty)
                          IconButton(
                            tooltip: selectedIsCurrent
                                ? 'Main profile photo'
                                : 'Set as main photo',
                            onPressed:
                                _busy || selectedIsCurrent ? null : _setCurrentPhoto,
                            icon: Icon(
                              selectedIsCurrent
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              color: selectedIsCurrent
                                  ? Colors.lightBlueAccent
                                  : Colors.white,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                if (_busy)
                  const LinearProgressIndicator(
                    minHeight: 2,
                    color: Colors.white,
                    backgroundColor: Colors.white24,
                  ),
              ],
            ),
          ),
          ),
        ),
        ],
      ),
    );
  }
}
