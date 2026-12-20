import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/services/video_note_trim_service.dart';
import 'package:video_player/video_player.dart';

class AttachmentMediaEditResult {
  const AttachmentMediaEditResult({
    required this.filePath,
    required this.durationSeconds,
  });

  final String filePath;
  final int durationSeconds;
}

class AttachmentMediaViewer extends StatefulWidget {
  const AttachmentMediaViewer({
    super.key,
    required this.assets,
    required this.initialIndex,
    required this.editedFilePaths,
    required this.editedDurationsSeconds,
    required this.selectionOrder,
    required this.onToggleSelection,
    required this.onEdited,
  });

  final List<AssetEntity> assets;
  final int initialIndex;
  final Map<String, String> editedFilePaths;
  final Map<String, int> editedDurationsSeconds;
  final int? Function(AssetEntity asset) selectionOrder;
  final ValueChanged<AssetEntity> onToggleSelection;
  final void Function(AssetEntity asset, String filePath, int durationSeconds)
      onEdited;

  @override
  State<AttachmentMediaViewer> createState() => _AttachmentMediaViewerState();
}

class _AttachmentMediaViewerState extends State<AttachmentMediaViewer> {
  late final PageController _pageController;
  late final Map<String, String> _editedPaths;
  late final Map<String, int> _editedDurations;
  final Map<String, Future<File?>> _fileCache = <String, Future<File?>>{};

  int _index = 0;
  int _videoGeneration = 0;
  VideoPlayerController? _videoPlayer;
  bool _videoPreparing = false;

  AssetEntity get _asset => widget.assets[_index];

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.assets.length - 1).toInt();
    _pageController = PageController(initialPage: _index);
    _editedPaths = Map<String, String>.of(widget.editedFilePaths);
    _editedDurations = Map<String, int>.of(widget.editedDurationsSeconds);
    unawaited(_prepareCurrentVideo());
  }

  @override
  void dispose() {
    _videoGeneration++;
    _pageController.dispose();
    final player = _videoPlayer;
    if (player != null) unawaited(player.dispose());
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
      try {
        await previous.dispose();
      } catch (_) {}
    }

    if (!mounted) return;
    if (_asset.type != AssetType.video) {
      setState(() => _videoPreparing = false);
      return;
    }

    setState(() => _videoPreparing = true);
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
      await player.setLooping(true);
      await player.setVolume(1);
      if (!mounted || generation != _videoGeneration) {
        await player.dispose();
        return;
      }
      await player.play();
      if (!mounted || generation != _videoGeneration) return;
      setState(() => _videoPreparing = false);
    } catch (error) {
      debugPrint('Attachment video preview failed: $error');
      if (mounted && generation == _videoGeneration) {
        setState(() => _videoPreparing = false);
      }
    }
  }

  void _handlePageChanged(int index) {
    if (index == _index) return;
    setState(() => _index = index);
    unawaited(_prepareCurrentVideo());
  }

  Future<void> _editCurrentAsset() async {
    final asset = _asset;
    final source = await _fileFor(asset);
    if (!mounted || source == null || !await source.exists()) return;

    if (asset.type == AssetType.image) {
      if ((asset.mimeType ?? '').toLowerCase() == 'image/gif') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Animated GIF editing is not supported yet.'),
          ),
        );
        return;
      }

      try {
        final cropped = await ImageCropper().cropImage(
          sourcePath: source.path,
          compressFormat: ImageCompressFormat.jpg,
          compressQuality: 94,
          uiSettings: [
            AndroidUiSettings(
              toolbarTitle: 'Edit photo',
              toolbarColor: Palette.secondary,
              toolbarWidgetColor: Palette.primaryText,
              lockAspectRatio: false,
              hideBottomControls: false,
            ),
            IOSUiSettings(title: 'Edit photo'),
          ],
        );
        if (!mounted || cropped == null || cropped.path.isEmpty) return;
        _fileCache.remove(asset.id);
        _editedPaths[asset.id] = cropped.path;
        _editedDurations.remove(asset.id);
        widget.onEdited(asset, cropped.path, 0);
        setState(() {});
      } catch (error) {
        debugPrint('Attachment photo editor failed: $error');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not edit this photo.')),
          );
        }
      }
      return;
    }

    if (asset.type == AssetType.video) {
      await _videoPlayer?.pause();
      if (!mounted) return;
      final edited = await showModalBottomSheet<AttachmentMediaEditResult>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => VideoAttachmentTrimSheet(filePath: source.path),
      );
      if (!mounted) return;
      if (edited != null) {
        _fileCache.remove(asset.id);
        _editedPaths[asset.id] = edited.filePath;
        _editedDurations[asset.id] = edited.durationSeconds;
        widget.onEdited(asset, edited.filePath, edited.durationSeconds);
        setState(() {});
        await _prepareCurrentVideo();
      } else {
        await _videoPlayer?.play();
      }
    }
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

  Widget _buildCurrentMedia() {
    final asset = _asset;
    if (asset.type == AssetType.video) {
      final player = _videoPlayer;
      if (player == null || !player.value.isInitialized) {
        return Stack(
          alignment: Alignment.center,
          children: [
            _buildThumbnailFallback(asset),
            if (_videoPreparing)
              const CircularProgressIndicator(
                color: Palette.accent,
                strokeWidth: 2,
              ),
          ],
        );
      }

      return GestureDetector(
        onTap: () async {
          if (player.value.isPlaying) {
            await player.pause();
          } else {
            await player.play();
          }
          if (mounted) setState(() {});
        },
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
              const Icon(
                Icons.play_circle_fill_rounded,
                color: Colors.white,
                size: 62,
              ),
          ],
        ),
      );
    }

    return FutureBuilder<File?>(
      future: _fileFor(asset),
      builder: (context, snapshot) {
        final file = snapshot.data;
        if (file == null) return _buildThumbnailFallback(asset);
        return Image.file(
          file,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => _buildThumbnailFallback(asset),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final asset = _asset;
    final order = widget.selectionOrder(asset);
    final edited = _editedPaths.containsKey(asset.id);

    return Material(
      color: Colors.black,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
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
                  if (edited)
                    const Padding(
                      padding: EdgeInsets.only(right: 6),
                      child: Icon(Icons.edit_rounded,
                          color: Palette.accent, size: 17),
                    ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pageController,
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
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        final wasSelected =
                            widget.selectionOrder(asset) != null;
                        widget.onToggleSelection(asset);
                        if (wasSelected) {
                          _editedPaths.remove(asset.id);
                          _editedDurations.remove(asset.id);
                          _fileCache.remove(asset.id);
                        }
                        setState(() {});
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                          color:
                              order == null ? Colors.white54 : Palette.accent,
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      icon: Icon(
                        order == null
                            ? Icons.circle_outlined
                            : Icons.check_circle_rounded,
                        color: order == null ? Colors.white : Palette.accent,
                      ),
                      label: Text(
                        order == null ? 'Select' : 'Selected ' + order.toString(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: asset.type == AssetType.image ||
                            asset.type == AssetType.video
                        ? _editCurrentAsset
                        : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: Palette.accent,
                      foregroundColor: Palette.background,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                    ),
                    icon: const Icon(Icons.tune_rounded),
                    label: const Text('Edit'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VideoAttachmentTrimSheet extends StatefulWidget {
  const VideoAttachmentTrimSheet({super.key, required this.filePath});

  final String filePath;

  @override
  State<VideoAttachmentTrimSheet> createState() =>
      _VideoAttachmentTrimSheetState();
}

class _VideoAttachmentTrimSheetState extends State<VideoAttachmentTrimSheet> {
  VideoPlayerController? _player;
  RangeValues _range = const RangeValues(0, 1);
  int _durationMilliseconds = 0;
  bool _isPreparing = true;
  bool _isSaving = false;
  String? _error;

  int get _start => _range.start.round().clamp(0, _durationMilliseconds).toInt();
  int get _end => _range.end.round().clamp(_start, _durationMilliseconds).toInt();

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    final player = VideoPlayerController.file(File(widget.filePath));
    _player = player;
    try {
      await player.initialize();
      if (!mounted) {
        await player.dispose();
        return;
      }
      final duration = player.value.duration.inMilliseconds;
      if (duration < VideoNoteTrimService.minimumTrimMilliseconds) {
        throw StateError('This video is too short to trim.');
      }
      await player.setLooping(true);
      await player.setVolume(1);
      _durationMilliseconds = duration;
      _range = RangeValues(0, duration.toDouble());
      setState(() => _isPreparing = false);
    } catch (error) {
      if (mounted) {
        setState(() {
          _isPreparing = false;
          _error = 'Could not open this video for editing.';
        });
      }
      try {
        await player.dispose();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    final player = _player;
    if (player != null) unawaited(player.dispose());
    super.dispose();
  }

  String _timeLabel(int milliseconds) {
    final seconds = milliseconds ~/ 1000;
    final minutes = seconds ~/ 60;
    return '$minutes:' + (seconds % 60).toString().padLeft(2, '0');
  }

  Future<void> _save() async {
    if (_isSaving ||
        _durationMilliseconds <= 0 ||
        _end - _start < VideoNoteTrimService.minimumTrimMilliseconds) {
      return;
    }
    setState(() => _isSaving = true);
    try {
      final trimmed = await VideoNoteTrimService.trim(
        inputPath: widget.filePath,
        startMilliseconds: _start,
        endMilliseconds: _end,
      );
      if (!mounted) return;
      Navigator.of(context).pop(
        AttachmentMediaEditResult(
          filePath: trimmed.filePath,
          durationSeconds: (trimmed.durationMilliseconds / 1000)
              .round()
              .clamp(1, 3600)
              .toInt(),
        ),
      );
    } catch (error) {
      debugPrint('Attachment video trim failed: $error');
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not export the trimmed video.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    return Container(
      padding: EdgeInsets.fromLTRB(
        18,
        18,
        18,
        MediaQuery.of(context).viewInsets.bottom + 22,
      ),
      decoration: const BoxDecoration(
        color: Palette.secondary,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Trim video',
                    style: TextStyle(
                      color: Palette.primaryText,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  onPressed:
                      _isSaving ? null : () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded,
                      color: Palette.accentText),
                ),
              ],
            ),
            const SizedBox(height: 8),
            AspectRatio(
              aspectRatio: player != null &&
                      player.value.isInitialized &&
                      player.value.aspectRatio > 0
                  ? player.value.aspectRatio
                  : 16 / 9,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: ColoredBox(
                  color: Colors.black,
                  child: _isPreparing
                      ? const Center(
                          child: CircularProgressIndicator(
                            color: Palette.accent,
                            strokeWidth: 2,
                          ),
                        )
                      : _error != null
                          ? Center(
                              child: Text(
                                _error!,
                                style: const TextStyle(color: Colors.white),
                              ),
                            )
                          : player == null
                              ? const SizedBox.shrink()
                              : Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    VideoPlayer(player),
                                    IconButton(
                                      onPressed: () async {
                                        if (player.value.isPlaying) {
                                          await player.pause();
                                        } else {
                                          await player.play();
                                        }
                                        if (mounted) setState(() {});
                                      },
                                      icon: Icon(
                                        player.value.isPlaying
                                            ? Icons.pause_circle_filled_rounded
                                            : Icons.play_circle_fill_rounded,
                                        color: Colors.white,
                                        size: 54,
                                      ),
                                    ),
                                  ],
                                ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            if (_durationMilliseconds > 0) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(_timeLabel(_start),
                      style: const TextStyle(color: Palette.accentText)),
                  Text(_timeLabel(_end),
                      style: const TextStyle(color: Palette.accentText)),
                ],
              ),
              RangeSlider(
                values: _range,
                min: 0,
                max: _durationMilliseconds.toDouble(),
                divisions: (_durationMilliseconds ~/ 500).clamp(2, 1200).toInt(),
                activeColor: Palette.accent,
                inactiveColor: Palette.scrollBar,
                onChanged: _isSaving
                    ? null
                    : (values) {
                        final minimum =
                            VideoNoteTrimService.minimumTrimMilliseconds
                                .toDouble();
                        var start = values.start;
                        var end = values.end;
                        if (end - start < minimum) {
                          if (start != _range.start) {
                            start = end - minimum;
                          } else {
                            end = start + minimum;
                          }
                        }
                        start = start
                            .clamp(0, _durationMilliseconds.toDouble())
                            .toDouble();
                        end = end
                            .clamp(
                              start + minimum,
                              _durationMilliseconds.toDouble(),
                            )
                            .toDouble();
                        setState(() => _range = RangeValues(start, end));
                        unawaited(player?.seekTo(
                          Duration(milliseconds: start.round()),
                        ));
                      },
              ),
            ],
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_error!,
                    style: const TextStyle(color: Colors.redAccent)),
              ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _isPreparing || _isSaving || _error != null
                    ? null
                    : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: Palette.accent,
                  foregroundColor: Palette.background,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
                icon: _isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Palette.background,
                        ),
                      )
                    : const Icon(Icons.check_rounded),
                label: Text(_isSaving ? 'Saving...' : 'Save edit'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
