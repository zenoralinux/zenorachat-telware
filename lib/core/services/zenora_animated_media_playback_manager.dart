import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

class _MediaLease {
  _MediaLease({
    required this.priority,
    required this.sequence,
    this.onPreempt,
  });

  int priority;
  final int sequence;
  final VoidCallback? onPreempt;
  bool preemptRequested = false;
}

class _MediaWaiter {
  _MediaWaiter({
    required this.owner,
    required this.priority,
    required this.sequence,
    this.onPreempt,
  });

  final Object owner;
  int priority;
  final int sequence;
  final VoidCallback? onPreempt;
  final Completer<bool> completer = Completer<bool>();
}

/// A bounded app-wide lease pool. Only initialized renderers own a lease.
/// Waiting renderers must keep a static preview visible, never a loading UI.
class _MediaLeasePool {
  _MediaLeasePool(this.maxActive);

  final int maxActive;
  final Map<Object, _MediaLease> _active = <Object, _MediaLease>{};
  final Map<Object, _MediaWaiter> _waiting = <Object, _MediaWaiter>{};
  int _sequence = 0;

  int get activeCount => _active.length;
  int get waitingCount => _waiting.length;

  Future<bool> acquire(
    Object owner, {
    required int priority,
    VoidCallback? onPreempt,
  }) {
    final active = _active[owner];
    if (active != null) {
      if (priority > active.priority) active.priority = priority;
      return Future<bool>.value(true);
    }

    final pending = _waiting[owner];
    if (pending != null) {
      if (priority > pending.priority) pending.priority = priority;
      _sortWaiters();
      _requestPreemption();
      return pending.completer.future;
    }

    if (_active.length < maxActive && _waiting.isEmpty) {
      _active[owner] = _MediaLease(
        priority: priority,
        sequence: _sequence++,
        onPreempt: onPreempt,
      );
      return Future<bool>.value(true);
    }

    final waiter = _MediaWaiter(
      owner: owner,
      priority: priority,
      sequence: _sequence++,
      onPreempt: onPreempt,
    );
    _waiting[owner] = waiter;
    _sortWaiters();
    _requestPreemption();
    return waiter.completer.future;
  }

  void cancel(Object owner) {
    final waiter = _waiting.remove(owner);
    if (waiter != null && !waiter.completer.isCompleted) {
      waiter.completer.complete(false);
    }
    _sortWaiters();
  }

  void release(Object owner) {
    cancel(owner);
    if (_active.remove(owner) == null) return;
    _drain();
  }

  bool isActive(Object owner) => _active.containsKey(owner);

  void _sortWaiters() {
    final ordered = _waiting.values.toList(growable: false)
      ..sort((a, b) {
        final byPriority = b.priority.compareTo(a.priority);
        return byPriority != 0 ? byPriority : a.sequence.compareTo(b.sequence);
      });
    _waiting
      ..clear()
      ..addEntries(ordered.map((item) => MapEntry(item.owner, item)));
  }

  void _drain() {
    _sortWaiters();
    while (_active.length < maxActive && _waiting.isNotEmpty) {
      final waiter = _waiting.values.first;
      _waiting.remove(waiter.owner);
      if (waiter.completer.isCompleted) continue;
      _active[waiter.owner] = _MediaLease(
        priority: waiter.priority,
        sequence: waiter.sequence,
        onPreempt: waiter.onPreempt,
      );
      waiter.completer.complete(true);
    }
    _requestPreemption();
  }

  void _requestPreemption() {
    if (_active.length < maxActive || _waiting.isEmpty) return;
    _sortWaiters();
    final highest = _waiting.values.first;
    final candidates = _active.entries
        .where((entry) =>
            entry.value.priority < highest.priority &&
            entry.value.onPreempt != null &&
            !entry.value.preemptRequested)
        .toList(growable: false)
      ..sort((a, b) => a.value.priority.compareTo(b.value.priority));

    if (candidates.isEmpty) return;
    final victim = candidates.first;
    victim.value.preemptRequested = true;
    scheduleMicrotask(() {
      if (!_waiting.containsKey(highest.owner) ||
          !identical(_active[victim.key], victim.value)) {
        return;
      }
      try {
        victim.value.onPreempt?.call();
      } catch (error) {
        debugPrint('Zenora media preemption callback failed: $error');
      }
    });
  }
}

/// Shares a bounded number of animation/decoder slots across the app.
/// Chat renderers use priority 100 and picker previews use priority 20, so
/// visible conversation content can reclaim capacity from a picker.
class ZenoraAnimatedMediaPlaybackManager {
  ZenoraAnimatedMediaPlaybackManager({
    int maxVideoDecoders = 2,
    int maxImageAnimations = 4,
  })  : _video = _MediaLeasePool(maxVideoDecoders),
        _images = _MediaLeasePool(maxImageAnimations);

  static final ZenoraAnimatedMediaPlaybackManager instance =
      ZenoraAnimatedMediaPlaybackManager();

  final _MediaLeasePool _video;
  final _MediaLeasePool _images;

  int get activeVideoDecoderCount => _video.activeCount;
  int get waitingVideoDecoderCount => _video.waitingCount;
  int get activeImageAnimationCount => _images.activeCount;
  int get waitingImageAnimationCount => _images.waitingCount;

  Future<bool> acquireVideoDecoder(
    Object owner, {
    int priority = 0,
    VoidCallback? onPreempt,
  }) =>
      _video.acquire(owner, priority: priority, onPreempt: onPreempt);

  void cancelVideoDecoder(Object owner) => _video.cancel(owner);
  void releaseVideoDecoder(Object owner) => _video.release(owner);
  bool ownsVideoDecoder(Object owner) => _video.isActive(owner);

  Future<bool> acquireImageAnimation(
    Object owner, {
    int priority = 0,
    VoidCallback? onPreempt,
  }) =>
      _images.acquire(owner, priority: priority, onPreempt: onPreempt);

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
