import 'dart:async';
import 'dart:io';
import 'dart:ui' show FontFeature;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/services/attachment_video_editor_service.dart';
import 'package:telware_cross_platform/features/chat/view/widget/attachment_photo_editor.dart';
import 'package:telware_cross_platform/features/chat/view/widget/attachment_media_swipe.dart';
import 'package:video_player/video_player.dart';

class AttachmentMediaViewer extends StatefulWidget {
  const AttachmentMediaViewer({
    super.key,
    required this.assets,
    required this.initialIndex,
    required this.editedFilePaths,
    required this.editedDurationsSeconds,
    required this.videoEditDrafts,
    required this.photoEditDrafts,
    required this.selectionOrder,
    required this.selectedAssets,
    required this.onReorderSelection,
    required this.onToggleSelection,
    required this.onEdited,
    required this.onVideoEditDraftChanged,
    required this.onPhotoEditDraftChanged,
  });

  final List<AssetEntity> assets;
  final int initialIndex;
  final Map<String, String> editedFilePaths;
  final Map<String, int> editedDurationsSeconds;
  final Map<String, AttachmentVideoEditDraft> videoEditDrafts;
  final Map<String, AttachmentPhotoEditDraft> photoEditDrafts;
  final int? Function(AssetEntity asset) selectionOrder;
  final List<AssetEntity> Function() selectedAssets;
  final void Function(int oldIndex, int newIndex) onReorderSelection;
  final ValueChanged<AssetEntity> onToggleSelection;
  final void Function(AssetEntity asset, String filePath, int durationSeconds)
      onEdited;
  final void Function(AssetEntity asset, AttachmentVideoEditDraft draft)
      onVideoEditDraftChanged;
  final void Function(AssetEntity asset, AttachmentPhotoEditDraft draft)
      onPhotoEditDraftChanged;

  @override
  State<AttachmentMediaViewer> createState() => _AttachmentMediaViewerState();
}

class _AttachmentMediaViewerState extends State<AttachmentMediaViewer> {
  late final PageController _pageController;
  late final Map<String, String> _editedPaths;
  late final Map<String, int> _editedDurations;
  late final Map<String, AttachmentVideoEditDraft> _videoEditDrafts;
  late final Map<String, AttachmentPhotoEditDraft> _photoEditDrafts;
  final Map<String, Future<File?>> _fileCache = <String, Future<File?>>{};
  final Map<String, Future<Uint8List?>> _selectionThumbnailCache =
      <String, Future<Uint8List?>>{};

  int _index = 0;
  int _videoGeneration = 0;
  VideoPlayerController? _videoPlayer;
  bool _videoPreparing = false;
  bool _videoEditMode = false;
  bool _photoEditMode = false;
  bool _filmstripPreparing = false;
  bool _rangeEndPending = false;
  bool _isExporting = false;
  bool _lastIsPlaying = false;
  int _lastUiPositionMilliseconds = -1000;
  String? _filmstripError;
  List<String> _filmstripPaths = <String>[];
  int _sourceDurationMilliseconds = 0;
  int _trimStartMilliseconds = 0;
  int _trimEndMilliseconds = 0;
  AttachmentVideoEditDraft? _draftAtEditorOpen;
  bool _swipeDismissDragging = false;
  double _swipeDismissOffset = 0;

  void _onSwipeDismissStart(DragStartDetails details) {
    if (_isExporting) return;
    setState(() {
      _swipeDismissDragging = true;
      _swipeDismissOffset = 0;
    });
  }

  void _onSwipeDismissUpdate(DragUpdateDetails details) {
    if (!_swipeDismissDragging || _isExporting) return;
    final height = MediaQuery.of(context).size.height;
    setState(() {
      _swipeDismissOffset = (_swipeDismissOffset + details.delta.dy)
          .clamp(-height, height)
          .toDouble();
    });
  }

  Future<void> _onSwipeDismissEnd(DragEndDetails details) async {
    if (!_swipeDismissDragging) return;

    final dragDistance = _swipeDismissOffset;
    final velocity = details.velocity.pixelsPerSecond.dy;
    if (!shouldDismissAttachmentSwipe(
      dragDistance: dragDistance,
      velocity: velocity,
    )) {
      setState(() {
        _swipeDismissDragging = false;
        _swipeDismissOffset = 0;
      });
      return;
    }

    final height = MediaQuery.of(context).size.height;
    final direction = dragDistance == 0 ? velocity.sign : dragDistance.sign;
    setState(() {
      _swipeDismissDragging = false;
      _swipeDismissOffset = direction * height;
    });

    await Future<void>.delayed(const Duration(milliseconds: 220));
    if (!mounted) return;

    // Dismissal is cancellation, never an implicit save. Only Done commits
    // the current editor draft back to the gallery selection.
    if (_photoEditMode) _finishPhotoEditor(null);
    if (_videoEditMode) await _finishVideoEditor(save: false);
    if (mounted) Navigator.of(context).pop();
  }

  Widget _buildSwipeDismissSurface(Widget child) {
    final height = MediaQuery.of(context).size.height;
    final fraction = height <= 0
        ? 0.0
        : (_swipeDismissOffset.abs() / height).clamp(0.0, 1.0).toDouble();
    final duration = _swipeDismissDragging
        ? Duration.zero
        : const Duration(milliseconds: 220);

    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedContainer(
          duration: duration,
          color: Colors.black.withOpacity(1 - fraction * .68),
        ),
        AnimatedSlide(
          offset: Offset(0, height <= 0 ? 0 : _swipeDismissOffset / height),
          duration: duration,
          curve: Curves.easeOutCubic,
          child: AnimatedScale(
            scale: 1 - fraction * .06,
            duration: duration,
            curve: Curves.easeOutCubic,
            child: child,
          ),
        ),
      ],
    );
  }

  /// Video surfaces can own vertical dismissal directly. Photo editing passes
  /// the same callbacks only to its non-canvas header/handle region so vertical
  /// Crop and Draw gestures stay with the photo canvas.
  Widget _wrapWithSwipeDismiss(Widget child) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: _onSwipeDismissStart,
      onVerticalDragUpdate: _onSwipeDismissUpdate,
      onVerticalDragEnd: (details) => unawaited(_onSwipeDismissEnd(details)),
      child: _buildSwipeDismissSurface(child),
    );
  }

  AssetEntity get _asset => widget.assets[_index];

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.assets.length - 1).toInt();
    _pageController = PageController(initialPage: _index);
    _editedPaths = Map<String, String>.of(widget.editedFilePaths);
    _editedDurations = Map<String, int>.of(widget.editedDurationsSeconds);
    _videoEditDrafts =
        Map<String, AttachmentVideoEditDraft>.of(widget.videoEditDrafts);
    _photoEditDrafts =
        Map<String, AttachmentPhotoEditDraft>.of(widget.photoEditDrafts);
    unawaited(_prepareCurrentVideo());
    if (_asset.type == AssetType.image) {
      unawaited(_editCurrentPhoto());
    }
  }

  @override
  void dispose() {
    _videoGeneration++;
    _pageController.dispose();
    final player = _videoPlayer;
    if (player != null) {
      player.removeListener(_onVideoPlayerChanged);
      unawaited(player.dispose());
    }
    unawaited(AttachmentVideoEditorService.deleteFiles(_filmstripPaths));
    super.dispose();
  }

  Future<File?> _fileFor(AssetEntity asset) {
    return _fileCache.putIfAbsent(asset.id, () async {
      final editedPath = _editedPaths[asset.id];
      if (editedPath != null) {
        final editedFile = File(editedPath);
        return await editedFile.exists() ? editedFile : null;
      }
      return asset.loadFile(isOrigin: true);
    });
  }

  Future<void> _prepareCurrentVideo() async {
    final generation = ++_videoGeneration;
    final previous = _videoPlayer;
    _videoPlayer = null;
    if (previous != null) {
      previous.removeListener(_onVideoPlayerChanged);
      try {
        await previous.pause();
        await previous.dispose();
      } catch (_) {}
    }

    if (!mounted) return;
    if (_asset.type != AssetType.video) {
      setState(() {
        _videoPreparing = false;
        _lastIsPlaying = false;
      });
      return;
    }

    setState(() {
      _videoPreparing = true;
      _lastIsPlaying = false;
    });
    try {
      final file = await _fileFor(_asset);
      if (file == null || !await file.exists()) {
        if (mounted && generation == _videoGeneration) {
          setState(() => _videoPreparing = false);
        }
        return;
      }

      final player = VideoPlayerController.file(file);
      _videoPlayer = player;
      await player.initialize();
      if (!mounted || generation != _videoGeneration) {
        await player.dispose();
        return;
      }
      await player.setLooping(false);
      await player.setVolume(1);
      player.addListener(_onVideoPlayerChanged);
      if (!mounted || generation != _videoGeneration) return;
      setState(() {
        _videoPreparing = false;
        _lastIsPlaying = false;
      });
      // Opening a video from the gallery enters its trim workspace directly.
      unawaited(_openVideoEditor());
    } catch (error) {
      debugPrint('Attachment video preview failed: $error');
      if (mounted && generation == _videoGeneration) {
        setState(() => _videoPreparing = false);
      }
    }
  }

  void _onVideoPlayerChanged() {
    final player = _videoPlayer;
    if (!mounted || player == null || !player.value.isInitialized) return;

    if (_videoEditMode &&
        player.value.isPlaying &&
        !_rangeEndPending &&
        player.value.position.inMilliseconds >= _trimEndMilliseconds) {
      _rangeEndPending = true;
      unawaited(_stopPreviewAtTrimEnd(player));
      return;
    }

    final isPlaying = player.value.isPlaying;
    final position = player.value.position.inMilliseconds;
    final playbackStateChanged = isPlaying != _lastIsPlaying;
    final playheadMoved = (position - _lastUiPositionMilliseconds).abs() >= 140;
    if (playbackStateChanged || (_videoEditMode && playheadMoved)) {
      _lastIsPlaying = isPlaying;
      _lastUiPositionMilliseconds = position;
      setState(() {});
    }
  }

  Future<void> _stopPreviewAtTrimEnd(VideoPlayerController player) async {
    try {
      await player.pause();
      await player.seekTo(Duration(milliseconds: _trimStartMilliseconds));
    } catch (error) {
      debugPrint('Could not reset video preview to trim start: $error');
    } finally {
      _rangeEndPending = false;
      if (mounted && identical(player, _videoPlayer)) {
        setState(() => _lastIsPlaying = false);
      }
    }
  }

  Future<void> _toggleVideoPlayback() async {
    final player = _videoPlayer;
    if (player == null || !player.value.isInitialized || _videoPreparing) {
      return;
    }

    try {
      if (player.value.isPlaying) {
        await player.pause();
      } else {
        if (_videoEditMode) {
          final position = player.value.position.inMilliseconds;
          if (position < _trimStartMilliseconds ||
              position >= _trimEndMilliseconds) {
            await player.seekTo(
              Duration(milliseconds: _trimStartMilliseconds),
            );
          }
          await player.setLooping(false);
        } else {
          await player.setLooping(true);
        }
        await player.play();
      }
    } catch (error) {
      debugPrint('Attachment video playback command failed: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Video playback is unavailable.')),
        );
      }
    }
  }

  void _handlePageChanged(int index) {
    if (index == _index) return;
    final previousAssetId = _asset.id;
    final previousFrames = List<String>.of(_filmstripPaths);
    _filmstripPaths = <String>[];
    if (_videoEditMode) {
      final previousDraft = _draftAtEditorOpen;
      if (previousDraft == null) {
        _videoEditDrafts.remove(previousAssetId);
      } else {
        _videoEditDrafts[previousAssetId] = previousDraft;
      }
    }
    setState(() {
      _index = index;
      _videoEditMode = false;
      _filmstripPreparing = false;
      _filmstripError = null;
      _draftAtEditorOpen = null;
      _rangeEndPending = false;
    });
    if (previousFrames.isNotEmpty) {
      unawaited(AttachmentVideoEditorService.deleteFiles(previousFrames));
    }
    unawaited(_prepareCurrentVideo());
    if (widget.assets[index].type == AssetType.image) {
      unawaited(_editCurrentPhoto());
    }
  }

  Future<void> _clearFilmstrip() async {
    final oldPaths = List<String>.of(_filmstripPaths);
    _filmstripPaths = <String>[];
    if (oldPaths.isNotEmpty) {
      await AttachmentVideoEditorService.deleteFiles(oldPaths);
    }
  }

  Future<void> _openVideoEditor() async {
    final asset = _asset;
    final player = _videoPlayer;
    final generation = _videoGeneration;
    if (asset.type != AssetType.video ||
        player == null ||
        !player.value.isInitialized ||
        _videoEditMode) {
      return;
    }

    final duration = player.value.duration.inMilliseconds;
    if (duration < 1000) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This video is too short to trim.')),
      );
      return;
    }

    final existingDraft = _videoEditDrafts[asset.id];
    _draftAtEditorOpen = existingDraft;
    _sourceDurationMilliseconds = duration;
    _trimStartMilliseconds =
        (existingDraft?.startMilliseconds ?? 0).clamp(0, duration).toInt();
    _trimEndMilliseconds =
        (existingDraft?.endMilliseconds ?? duration)
            .clamp(_trimStartMilliseconds, duration)
            .toInt();

    try {
      await player.pause();
      await player.setLooping(false);
      await player.seekTo(Duration(milliseconds: _trimStartMilliseconds));
    } catch (error) {
      debugPrint('Could not prepare shared video player for edit mode: $error');
      return;
    }

    if (!mounted ||
        generation != _videoGeneration ||
        _asset.id != asset.id ||
        !identical(player, _videoPlayer)) {
      return;
    }
    setState(() {
      _videoEditMode = true;
      _filmstripPreparing = true;
      _filmstripError = null;
      _lastIsPlaying = false;
    });

    try {
      final source = await _fileFor(asset);
      if (source == null || !await source.exists()) {
        throw StateError('The selected video file is unavailable.');
      }
      final frames = await AttachmentVideoEditorService.extractFilmstripFrames(
        inputPath: source.path,
        durationMilliseconds: duration,
        count: 18,
      );
      if (!mounted ||
          generation != _videoGeneration ||
          !_videoEditMode ||
          _asset.id != asset.id ||
          !identical(player, _videoPlayer)) {
        await AttachmentVideoEditorService.deleteFiles(frames);
        return;
      }
      setState(() {
        _filmstripPaths = frames;
        _filmstripPreparing = false;
      });
    } catch (error) {
      debugPrint('Gallery video filmstrip preparation failed: $error');
      if (mounted &&
          generation == _videoGeneration &&
          _videoEditMode &&
          _asset.id == asset.id &&
          identical(player, _videoPlayer)) {
        setState(() {
          _filmstripPreparing = false;
          _filmstripError = 'Could not load video frames. You can still trim.';
        });
      }
    }
  }

  Future<void> _finishVideoEditor({required bool save}) async {
    final player = _videoPlayer;
    final asset = _asset;
    if (!_videoEditMode || _isExporting) return;

    if (save) {
      final draft = AttachmentVideoEditDraft(
        startMilliseconds: _trimStartMilliseconds,
        endMilliseconds: _trimEndMilliseconds,
        sourceDurationMilliseconds: _sourceDurationMilliseconds,
      );
      if (!draft.isValid) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Select at least one second of video.')),
        );
        return;
      }
      _videoEditDrafts[asset.id] = draft;
      widget.onVideoEditDraftChanged(asset, draft);
    } else {
      final previous = _draftAtEditorOpen;
      if (previous == null) {
        _videoEditDrafts.remove(asset.id);
      } else {
        _videoEditDrafts[asset.id] = previous;
      }
    }

    setState(() {
      _videoEditMode = false;
      _filmstripPreparing = false;
      _filmstripError = null;
    });
    await _clearFilmstrip();

    if (player != null && player.value.isInitialized) {
      try {
        await player.pause();
        await player.setLooping(true);
        final draft = _videoEditDrafts[asset.id];
        await player.seekTo(
          Duration(milliseconds: draft?.startMilliseconds ?? 0),
        );
      } catch (error) {
        debugPrint('Could not restore video viewer after edit: $error');
      }
    }
    if (mounted) {
      setState(() {
        _lastIsPlaying = false;
        _draftAtEditorOpen = null;
      });
    }
  }

  void _onTrimRangeChanged(int startMilliseconds, int endMilliseconds) {
    if (!_videoEditMode) return;
    final minimum = math.min(1000, _sourceDurationMilliseconds);
    var start = startMilliseconds
        .clamp(0, _sourceDurationMilliseconds - minimum)
        .toInt();
    var end = endMilliseconds
        .clamp(start + minimum, _sourceDurationMilliseconds)
        .toInt();
    if (end - start < minimum) {
      start = math.max(0, end - minimum).toInt();
    }
    if (start == _trimStartMilliseconds && end == _trimEndMilliseconds) {
      return;
    }
    setState(() {
      _trimStartMilliseconds = start;
      _trimEndMilliseconds = end;
    });
  }

  Future<void> _onTrimDragFinished() async {
    final player = _videoPlayer;
    if (player == null || !player.value.isInitialized) return;
    try {
      await player.pause();
      await player.seekTo(Duration(milliseconds: _trimStartMilliseconds));
    } catch (error) {
      debugPrint('Could not seek video preview after trim drag: $error');
    }
    if (mounted) setState(() => _lastIsPlaying = false);
  }

  Future<void> _editCurrentPhoto() async {
    final asset = _asset;
    if ((asset.mimeType ?? '').toLowerCase() == 'image/gif') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Animated GIF editing is not supported yet.'),
        ),
      );
      return;
    }
    final source = await _fileFor(asset);
    if (!mounted || source == null || !await source.exists()) return;
    setState(() => _photoEditMode = true);
  }

  void _finishPhotoEditor(AttachmentPhotoEditDraft? draft) {
    final asset = _asset;
    if (draft != null) {
      _photoEditDrafts[asset.id] = draft;
      widget.onPhotoEditDraftChanged(asset, draft);
    }
    if (mounted) setState(() => _photoEditMode = false);
  }

  Future<Uint8List?> _selectionThumbnailFor(AssetEntity asset) {
    return _selectionThumbnailCache.putIfAbsent(
      asset.id,
      () => asset.thumbnailDataWithSize(
        const ThumbnailSize.square(160),
        quality: 82,
      ),
    );
  }

  void _toggleSelectionFromViewer(AssetEntity asset) {
    final wasSelected = widget.selectionOrder(asset) != null;
    widget.onToggleSelection(asset);
    if (wasSelected) {
      _editedPaths.remove(asset.id);
      _editedDurations.remove(asset.id);
      _videoEditDrafts.remove(asset.id);
      _photoEditDrafts.remove(asset.id);
      _fileCache.remove(asset.id);
      _selectionThumbnailCache.remove(asset.id);
    }
    if (mounted) setState(() {});
  }

  Future<void> _openSelectedAsset(AssetEntity asset) async {
    final nextIndex = widget.assets.indexWhere((item) => item.id == asset.id);
    if (nextIndex < 0 || nextIndex == _index) return;
    if (_photoEditMode) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Finish editing this photo before switching media.'),
        ),
      );
      return;
    }
    _handlePageChanged(nextIndex);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pageController.hasClients) {
        _pageController.jumpToPage(nextIndex);
      }
    });
  }

  Widget _buildSelectedMediaStrip({
    bool allowOpen = true,
    bool allowRemove = true,
  }) {
    final selected = widget.selectedAssets();
    if (selected.isEmpty) return const SizedBox.shrink();

    return Container(
      height: 78,
      color: const Color(0xFF171B22),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              selected.length.toString(),
              style: const TextStyle(
                color: Palette.accent,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Expanded(
            child: ReorderableListView.builder(
              scrollDirection: Axis.horizontal,
              buildDefaultDragHandles: false,
              padding: const EdgeInsets.only(right: 10),
              itemCount: selected.length,
              onReorder: (oldIndex, newIndex) {
                widget.onReorderSelection(oldIndex, newIndex);
                if (mounted) setState(() {});
              },
              itemBuilder: (context, index) {
                final selectedAsset = selected[index];
                final isCurrent = selectedAsset.id == _asset.id;
                return ReorderableDelayedDragStartListener(
                  key: ValueKey<String>('viewer-selection-${selectedAsset.id}'),
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 7),
                    child: SizedBox(
                      width: 56,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(
                            child: GestureDetector(
                              onTap: allowOpen
                                  ? () => unawaited(_openSelectedAsset(selectedAsset))
                                  : null,
                              child: Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(7),
                                  border: Border.all(
                                    color: isCurrent
                                        ? Palette.accent
                                        : Colors.white24,
                                    width: isCurrent ? 2 : 1,
                                  ),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: FutureBuilder<Uint8List?>(
                                    future: _selectionThumbnailFor(selectedAsset),
                                    builder: (context, snapshot) {
                                      final bytes = snapshot.data;
                                      return bytes == null
                                          ? const ColoredBox(color: Color(0xFF292D35))
                                          : Image.memory(
                                              bytes,
                                              fit: BoxFit.cover,
                                              gaplessPlayback: true,
                                              cacheWidth: 160,
                                              cacheHeight: 160,
                                            );
                                    },
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 2,
                            top: 2,
                            child: Container(
                              width: 18,
                              height: 18,
                              alignment: Alignment.center,
                              decoration: const BoxDecoration(
                                color: Palette.accent,
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                (index + 1).toString(),
                                style: const TextStyle(
                                  color: Palette.background,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                          if (allowRemove)
                            Positioned(
                              right: -4,
                              top: -4,
                              child: Material(
                                color: const Color(0xFF343943),
                                shape: const CircleBorder(),
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: () => _toggleSelectionFromViewer(selectedAsset),
                                  child: const SizedBox(
                                    width: 19,
                                    height: 19,
                                    child: Icon(Icons.close_rounded,
                                        color: Colors.white, size: 13),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEditorSelectionAccessory(AssetEntity asset) {
    final order = widget.selectionOrder(asset);
    final selectedCount = widget.selectedAssets().length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          color: const Color(0xFF171B22),
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
          child: Row(
            children: [
              Text(
                '$selectedCount selected',
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: order == null
                    ? () => _toggleSelectionFromViewer(asset)
                    : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(
                    color: order == null ? Colors.white38 : Palette.accent,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                ),
                icon: Icon(
                  order == null ? Icons.circle_outlined : Icons.check_circle_rounded,
                  size: 17,
                  color: order == null ? Colors.white70 : Palette.accent,
                ),
                label: Text(order == null ? 'Select' : 'Selected $order'),
              ),
            ],
          ),
        ),
        _buildSelectedMediaStrip(allowOpen: false, allowRemove: false),
      ],
    );
  }

  Widget _buildThumbnailFallback(AssetEntity asset) {
    return FutureBuilder<Uint8List?>(
      future: asset.thumbnailDataWithSize(
        const ThumbnailSize.square(900),
        quality: 90,
      ),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null) {
          return const Center(
            child: CircularProgressIndicator(
              color: Palette.accent,
              strokeWidth: 2,
            ),
          );
        }
        return Image.memory(bytes, fit: BoxFit.contain);
      },
    );
  }

  Widget _buildVideoSurface() {
    final player = _videoPlayer;
    if (player == null || !player.value.isInitialized) {
      return Stack(
        alignment: Alignment.center,
        children: [
          _buildThumbnailFallback(_asset),
          if (_videoPreparing)
            const CircularProgressIndicator(
              color: Palette.accent,
              strokeWidth: 2,
            ),
        ],
      );
    }

    return GestureDetector(
      onTap: _toggleVideoPlayback,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Center(
            child: AspectRatio(
              aspectRatio:
                  player.value.aspectRatio > 0 ? player.value.aspectRatio : 1,
              child: VideoPlayer(player),
            ),
          ),
          if (!player.value.isPlaying)
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(.34),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.play_arrow_rounded,
                color: Colors.white,
                size: 42,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCurrentMedia() {
    if (_asset.type == AssetType.video) return _buildVideoSurface();

    final photoDraft = _photoEditDrafts[_asset.id];
    return FutureBuilder<File?>(
      future: _fileFor(_asset),
      builder: (context, snapshot) {
        final file = snapshot.data;
        if (file == null) return _buildThumbnailFallback(_asset);
        if (photoDraft != null && photoDraft.hasEdits) {
          return AttachmentPhotoDraftPreview(
            filePath: file.path,
            draft: photoDraft,
          );
        }
        return Image.file(
          file,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => _buildThumbnailFallback(_asset),
        );
      },
    );
  }

  String _timeLabel(int milliseconds) {
    final seconds = math.max(0, milliseconds ~/ 1000).toInt();
    final minutes = seconds ~/ 60;
    return minutes.toString().padLeft(2, '0') +
        ':' +
        (seconds % 60).toString().padLeft(2, '0');
  }

  Widget _buildViewerHeader() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Close preview',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded, color: Colors.white),
          ),
          const Spacer(),
          Text(
            _index.toString() + ' / ' + widget.assets.length.toString(),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Spacer(),
          if (_editedPaths.containsKey(_asset.id) ||
              _videoEditDrafts.containsKey(_asset.id) ||
              _photoEditDrafts.containsKey(_asset.id))
            const Padding(
              padding: EdgeInsets.only(right: 6),
              child: Icon(Icons.edit_rounded, color: Palette.accent, size: 17),
            ),
        ],
      ),
    );
  }

  Widget _buildEditorHeader() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Center(
          child: Container(
            width: 36,
            height: 4,
            margin: const EdgeInsets.only(top: 7, bottom: 3),
            decoration: BoxDecoration(
              color: Colors.white38,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 3, 10, 3),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Discard trim changes',
                onPressed: () => unawaited(_finishVideoEditor(save: false)),
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
              ),
              const Expanded(
                child: Text(
                  'Trim video',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => unawaited(_finishVideoEditor(save: true)),
                child: const Text(
                  'Done',
                  style: TextStyle(
                    color: Palette.accent,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildVideoEditorPanel() {
    final selectedDuration = _trimEndMilliseconds - _trimStartMilliseconds;
    final player = _videoPlayer;
    final position =
        player?.value.position.inMilliseconds ?? _trimStartMilliseconds;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 18),
      decoration: const BoxDecoration(
        color: Color(0xFF17191E),
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                _timeLabel(_trimStartMilliseconds),
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const Spacer(),
              Text(
                'Selected ' + _timeLabel(selectedDuration),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const Spacer(),
              Text(
                _timeLabel(_trimEndMilliseconds),
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_filmstripPreparing)
            Container(
              height: 68,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFF292D35),
                borderRadius: BorderRadius.circular(7),
              ),
              child: const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Palette.accent,
                ),
              ),
            )
          else if (_filmstripPaths.isNotEmpty)
            AttachmentVideoFilmstrip(
              framePaths: _filmstripPaths,
              durationMilliseconds: _sourceDurationMilliseconds,
              startMilliseconds: _trimStartMilliseconds,
              endMilliseconds: _trimEndMilliseconds,
              playheadMilliseconds: position,
              onRangeChanged: _onTrimRangeChanged,
              onDragEnd: _onTrimDragFinished,
            )
          else
            AttachmentVideoFilmstrip(
              framePaths: _filmstripPaths,
              durationMilliseconds: _sourceDurationMilliseconds,
              startMilliseconds: _trimStartMilliseconds,
              endMilliseconds: _trimEndMilliseconds,
              playheadMilliseconds: position,
              onRangeChanged: _onTrimRangeChanged,
              onDragEnd: _onTrimDragFinished,
            ),
          if (_filmstripError != null && _filmstripPaths.isEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () async {
                  final asset = _asset;
                  final file = await _fileFor(asset);
                  if (!mounted || file == null) return;
                  setState(() {
                    _filmstripPreparing = true;
                    _filmstripError = null;
                  });
                  try {
                    final frames =
                        await AttachmentVideoEditorService.extractFilmstripFrames(
                      inputPath: file.path,
                      durationMilliseconds: _sourceDurationMilliseconds,
                      count: 18,
                    );
                    if (!mounted || !_videoEditMode) {
                      await AttachmentVideoEditorService.deleteFiles(frames);
                      return;
                    }
                    setState(() {
                      _filmstripPaths = frames;
                      _filmstripPreparing = false;
                    });
                  } catch (error) {
                    if (mounted) {
                      setState(() {
                        _filmstripPreparing = false;
                        _filmstripError = 'Could not load video frames.';
                      });
                    }
                  }
                },
                child: const Text('Retry'),
              ),
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                Icons.content_cut_rounded,
                color: Palette.accent,
                size: 18,
              ),
              const SizedBox(width: 7),
              const Text(
                'TRIM',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.1,
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: _lastIsPlaying ? 'Pause preview' : 'Play preview',
                onPressed: _toggleVideoPlayback,
                icon: Icon(
                  _lastIsPlaying
                      ? Icons.pause_circle_filled_rounded
                      : Icons.play_circle_fill_rounded,
                  color: Colors.white,
                  size: 30,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                _timeLabel(position
                  .clamp(_trimStartMilliseconds, _trimEndMilliseconds)
                  .toInt()),
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _isExporting
                      ? null
                      : () => unawaited(_finishVideoEditor(save: false)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white24),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: _isExporting
                      ? null
                      : () => unawaited(_finishVideoEditor(save: true)),
                  style: FilledButton.styleFrom(
                    backgroundColor: Palette.accent,
                    foregroundColor: Palette.background,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: const Text(
                    'Done',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildViewerFooter(AssetEntity asset, int? order) {
    final selected = order != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: () => _toggleSelectionFromViewer(asset),
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.white,
            side: BorderSide(
              color: selected ? Palette.accent : Colors.white54,
            ),
            padding: const EdgeInsets.symmetric(vertical: 12),
          ),
          icon: Icon(
            selected ? Icons.check_circle_rounded : Icons.circle_outlined,
            color: selected ? Palette.accent : Colors.white,
          ),
          label: Text(selected ? 'Selected $order' : 'Select'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final asset = _asset;
    if (_photoEditMode) {
      final source = _fileFor(asset);
      return _buildSwipeDismissSurface(
        WillPopScope(
          onWillPop: () async {
            _finishPhotoEditor(null);
            return false;
          },
          child: Material(
            color: const Color(0xFF101216),
            child: SafeArea(
              child: FutureBuilder<File?>(
                future: source,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(
                      child: CircularProgressIndicator(color: Palette.accent),
                    );
                  }
                  final file = snapshot.data;
                  if (file == null) {
                    return const Center(
                      child: Text(
                        'Could not open this photo.',
                        style: TextStyle(color: Colors.white70),
                      ),
                    );
                  }
                  return AttachmentPhotoEditor(
                    embedded: true,
                    filePath: file.path,
                    initialDraft:
                        _photoEditDrafts[asset.id] ?? AttachmentPhotoEditDraft.empty,
                    selectionAccessory: _buildEditorSelectionAccessory(asset),
                    onCancel: () => _finishPhotoEditor(null),
                    onDone: _finishPhotoEditor,
                    onSwipeDismissStart: _onSwipeDismissStart,
                    onSwipeDismissUpdate: _onSwipeDismissUpdate,
                    onSwipeDismissEnd: (details) =>
                        unawaited(_onSwipeDismissEnd(details)),
                  );
                },
              ),
            ),
          ),
        ),
      );
    }
    final order = widget.selectionOrder(asset);

    return _wrapWithSwipeDismiss(
      WillPopScope(
        onWillPop: () async {
          if (_videoEditMode) {
            await _finishVideoEditor(save: false);
            return false;
          }
          return true;
        },
        child: Material(
          color: Colors.black,
          child: SafeArea(
            child: Column(
              children: [
                if (_videoEditMode) _buildEditorHeader() else _buildViewerHeader(),
                Expanded(
                  child: PageView.builder(
                    controller: _pageController,
                    physics: const PageScrollPhysics(),
                    itemCount: widget.assets.length,
                    onPageChanged: _handlePageChanged,
                    itemBuilder: (context, index) {
                      if (index != _index) {
                        return _buildThumbnailFallback(widget.assets[index]);
                      }
                      return _buildCurrentMedia();
                    },
                  ),
                ),
                if (_videoEditMode)
                  _buildVideoEditorPanel()
                else
                  _buildViewerFooter(asset, order),
                _buildSelectedMediaStrip(allowRemove: !_videoEditMode),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Telegram-style filmstrip with independent start/end handles. It does not
/// instantiate a player or export a file; it only changes the local edit draft.
class AttachmentVideoFilmstrip extends StatefulWidget {
  const AttachmentVideoFilmstrip({
    super.key,
    required this.framePaths,
    required this.durationMilliseconds,
    required this.startMilliseconds,
    required this.endMilliseconds,
    required this.playheadMilliseconds,
    required this.onRangeChanged,
    required this.onDragEnd,
  });

  final List<String> framePaths;
  final int durationMilliseconds;
  final int startMilliseconds;
  final int endMilliseconds;
  final int playheadMilliseconds;
  final void Function(int startMilliseconds, int endMilliseconds)
      onRangeChanged;
  final VoidCallback onDragEnd;

  @override
  State<AttachmentVideoFilmstrip> createState() =>
      _AttachmentVideoFilmstripState();
}

enum _FilmstripHandle { start, end }

class _AttachmentVideoFilmstripState
    extends State<AttachmentVideoFilmstrip> {
  _FilmstripHandle? _activeHandle;
  double _dragGrabOffset = 0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final duration =
            math.max(1, widget.durationMilliseconds).toDouble();
        final startX = (widget.startMilliseconds / duration * width)
            .clamp(0.0, width)
            .toDouble();
        final endX = (widget.endMilliseconds / duration * width)
            .clamp(0.0, width)
            .toDouble();
        final playheadX = (widget.playheadMilliseconds / duration * width)
            .clamp(0.0, width)
            .toDouble();
        const handleWidth = 28.0;
        final minimumGap = math.min(1000, widget.durationMilliseconds);

        return SizedBox(
          height: 68,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (details) {
              final touchX = details.localPosition.dx;
              final leftDistance = (touchX - startX).abs();
              final rightDistance = (touchX - endX).abs();
              final selectedHandle = leftDistance <= rightDistance
                  ? _FilmstripHandle.start
                  : _FilmstripHandle.end;
              setState(() {
                _activeHandle = selectedHandle;
                final handleCenter =
                    selectedHandle == _FilmstripHandle.start ? startX : endX;
                _dragGrabOffset = touchX - handleCenter;
              });
            },
            onHorizontalDragUpdate: (details) {
              final handle = _activeHandle;
              final handleCenter = details.localPosition.dx - _dragGrabOffset;
              final ratio = handleCenter / math.max(1.0, width);
              final nextMilliseconds =
                  (ratio.clamp(0.0, 1.0) * duration).round();
              if (handle == _FilmstripHandle.start) {
                final nextStart = nextMilliseconds
                    .clamp(
                      0,
                      math.max(
                        0,
                        widget.endMilliseconds - minimumGap,
                      ),
                    )
                    .toInt();
                widget.onRangeChanged(nextStart, widget.endMilliseconds);
              } else if (handle == _FilmstripHandle.end) {
                final nextEnd = nextMilliseconds
                    .clamp(
                      math.min(
                        widget.durationMilliseconds,
                        widget.startMilliseconds + minimumGap,
                      ),
                      widget.durationMilliseconds,
                    )
                    .toInt();
                widget.onRangeChanged(widget.startMilliseconds, nextEnd);
              }
            },
            onHorizontalDragEnd: (_) {
              setState(() => _activeHandle = null);
              widget.onDragEnd();
            },
            onHorizontalDragCancel: () {
              setState(() => _activeHandle = null);
              widget.onDragEnd();
            },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: widget.framePaths.isEmpty
                        ? const ColoredBox(color: Color(0xFF333943))
                        : Row(
                            children: [
                              for (final framePath in widget.framePaths)
                                Expanded(
                                  child: Image.file(
                                    File(framePath),
                                    fit: BoxFit.cover,
                                    gaplessPlayback: true,
                                    errorBuilder: (_, __, ___) =>
                                        const ColoredBox(color: Color(0xFF333943)),
                                  ),
                                ),
                            ],
                          ),
                  ),
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: startX,
                    child: IgnorePointer(
                      child: ColoredBox(
                        color: Colors.black.withOpacity(.62),
                      ),
                    ),
                  ),
                  Positioned(
                    left: endX,
                    right: 0,
                    top: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      child: ColoredBox(
                        color: Colors.black.withOpacity(.62),
                      ),
                    ),
                  ),
                  Positioned(
                    left: startX,
                    top: 0,
                    width: math.max(0.0, endX - startX).toDouble(),
                    height: 68,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border(
                            top: BorderSide(color: Palette.accent, width: 2),
                            bottom: BorderSide(color: Palette.accent, width: 2),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (widget.playheadMilliseconds >= widget.startMilliseconds &&
                      widget.playheadMilliseconds <= widget.endMilliseconds)
                    Positioned(
                      left: (playheadX - 1)
                          .clamp(0.0, width - 2)
                          .toDouble(),
                      top: 2,
                      bottom: 2,
                      child: IgnorePointer(
                        child: Container(
                          width: 2,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(2),
                            boxShadow: const [
                              BoxShadow(color: Colors.black45, blurRadius: 2),
                            ],
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: (startX - handleWidth / 2)
                        .clamp(0.0, width - handleWidth)
                        .toDouble(),
                    top: 0,
                    bottom: 0,
                    width: handleWidth,
                    child: IgnorePointer(
                      child: _buildTrimHandle(isStart: true),
                    ),
                  ),
                  Positioned(
                    left: (endX - handleWidth / 2)
                        .clamp(0.0, width - handleWidth)
                        .toDouble(),
                    top: 0,
                    bottom: 0,
                    width: handleWidth,
                    child: IgnorePointer(
                      child: _buildTrimHandle(isStart: false),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTrimHandle({required bool isStart}) {
    return Align(
      alignment: isStart ? Alignment.centerLeft : Alignment.centerRight,
      child: Container(
        width: 5,
        height: 68,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.horizontal(
            left: isStart ? const Radius.circular(5) : Radius.zero,
            right: isStart ? Radius.zero : const Radius.circular(5),
          ),
          boxShadow: const [
            BoxShadow(color: Colors.black38, blurRadius: 2),
          ],
        ),
      ),
    );
  }
}
