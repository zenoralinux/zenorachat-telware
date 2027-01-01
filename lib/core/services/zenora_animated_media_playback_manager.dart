import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

/// Tracks playback ownership for renderers that are actually visible.
///
/// Visibility is the admission policy: an offscreen widget releases its lease,
/// while every visible widget may animate. There is no global decoder or
/// image-animation count limit. Priority/preemption arguments stay source
/// compatible with existing renderers but no longer cap or queue playback.
class _MediaLeasePool {
  final Set<Object> _active = <Object>{};

  int get activeCount => _active.length;
  int get waitingCount => 0;

  Future<bool> acquire(Object owner) {
    _active.add(owner);
    return Future<bool>.value(true);
  }

  /// Acquisitions are granted immediately, so there are no pending requests.
  /// Active owners release explicitly after leaving the viewport.
  void cancel(Object owner) {}

  void release(Object owner) {
    _active.remove(owner);
  }

  bool isActive(Object owner) => _active.contains(owner);
}

class ZenoraAnimatedMediaPlaybackManager {
  ZenoraAnimatedMediaPlaybackManager({
    int maxVideoDecoders = 1,
    int maxImageAnimations = 3,
  });

  static final ZenoraAnimatedMediaPlaybackManager instance =
      ZenoraAnimatedMediaPlaybackManager();

  final _MediaLeasePool _video = _MediaLeasePool();
  final _MediaLeasePool _images = _MediaLeasePool();

  int get activeVideoDecoderCount => _video.activeCount;
  int get waitingVideoDecoderCount => _video.waitingCount;
  int get activeImageAnimationCount => _images.activeCount;
  int get waitingImageAnimationCount => _images.waitingCount;

  Future<bool> acquireVideoDecoder(
    Object owner, {
    int priority = 0,
    VoidCallback? onPreempt,
  }) =>
      _video.acquire(owner);

  void cancelVideoDecoder(Object owner) => _video.cancel(owner);
  void releaseVideoDecoder(Object owner) => _video.release(owner);
  bool ownsVideoDecoder(Object owner) => _video.isActive(owner);

  Future<bool> acquireImageAnimation(
    Object owner, {
    int priority = 0,
    VoidCallback? onPreempt,
  }) =>
      _images.acquire(owner);

  void cancelImageAnimation(Object owner) => _images.cancel(owner);
  void releaseImageAnimation(Object owner) => _images.release(owner);
  bool ownsImageAnimation(Object owner) => _images.isActive(owner);
}

typedef ZenoraScheduledMediaDownload = Future<String?> Function();

class _StickerDownloadTask {
  _StickerDownloadTask({
    required this.key,
    required this.download,
    required bool Function() shouldStart,
  }) : conditions = <bool Function()>[shouldStart];

  final String key;
  final ZenoraScheduledMediaDownload download;
  final List<bool Function()> conditions;
  final Completer<String?> completer = Completer<String?>();
}

/// A small bounded queue for sticker files that use the legacy authenticated
/// sticker cache. It complements the existing protected-media transfer
/// manager without changing API contracts or starting downloads for offscreen
/// list items that are still waiting in the queue.
class ZenoraMediaDownloadScheduler {
  ZenoraMediaDownloadScheduler._();

  static final ZenoraMediaDownloadScheduler instance =
      ZenoraMediaDownloadScheduler._();

  static const int _maxConcurrent = 2;
  final Queue<_StickerDownloadTask> _queue = Queue<_StickerDownloadTask>();
  final Map<String, _StickerDownloadTask> _tasks =
      <String, _StickerDownloadTask>{};
  int _active = 0;

  int get activeCount => _active;
  int get pendingCount => _queue.length;

  Future<String?> scheduleStickerDownload({
    required String cacheKey,
    required ZenoraScheduledMediaDownload download,
    required bool Function() shouldStart,
  }) {
    final key = cacheKey.trim();
    if (key.isEmpty) return Future<String?>.value(null);

    final existing = _tasks[key];
    if (existing != null) {
      existing.conditions.add(shouldStart);
      return existing.completer.future;
    }

    final task = _StickerDownloadTask(
      key: key,
      download: download,
      shouldStart: shouldStart,
    );
    _tasks[key] = task;
    _queue.add(task);
    _drain();
    return task.completer.future;
  }

  void _drain() {
    while (_active < _maxConcurrent && _queue.isNotEmpty) {
      final task = _queue.removeFirst();
      if (task.completer.isCompleted) continue;
      final needed = task.conditions.any((condition) {
        try {
          return condition();
        } catch (_) {
          return false;
        }
      });
      if (!needed) {
        task.completer.complete(null);
        _tasks.remove(task.key);
        continue;
      }
      _active++;
      unawaited(_run(task));
    }
  }

  Future<void> _run(_StickerDownloadTask task) async {
    try {
      final path = await task.download();
      if (!task.completer.isCompleted) task.completer.complete(path);
    } catch (error, stackTrace) {
      if (!task.completer.isCompleted) {
        task.completer.completeError(error, stackTrace);
      }
    } finally {
      _active = (_active - 1).clamp(0, _maxConcurrent).toInt();
      if (identical(_tasks[task.key], task)) _tasks.remove(task.key);
      _drain();
    }
  }
}
