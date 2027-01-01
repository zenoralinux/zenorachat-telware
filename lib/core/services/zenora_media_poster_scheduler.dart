import 'dart:async';
import 'dart:collection';

typedef ZenoraPosterGenerator = Future<String?> Function();

class _ZenoraPosterTask {
  _ZenoraPosterTask({
    required this.key,
    required this.generate,
    required bool Function() shouldStart,
  }) : conditions = <bool Function()>[shouldStart];

  final String key;
  final ZenoraPosterGenerator generate;
  final List<bool Function()> conditions;
  final Completer<String?> completer = Completer<String?>();
}

/// Serializes native video-frame extraction. VideoThumbnail uses platform
/// decoders independently from FVP, so it must have its own strict budget.
class ZenoraMediaPosterScheduler {
  ZenoraMediaPosterScheduler({int maxConcurrent = 1})
      : _maxConcurrent = maxConcurrent < 1 ? 1 : maxConcurrent;

  static final ZenoraMediaPosterScheduler instance =
      ZenoraMediaPosterScheduler();

  final int _maxConcurrent;
  final Queue<_ZenoraPosterTask> _queue = Queue<_ZenoraPosterTask>();
  final Map<String, _ZenoraPosterTask> _tasks = <String, _ZenoraPosterTask>{};
  int _active = 0;

  int get activeCount => _active;
  int get pendingCount => _queue.length;

  Future<String?> schedulePoster({
    required String cacheKey,
    required ZenoraPosterGenerator generate,
    required bool Function() shouldStart,
  }) {
    final key = cacheKey.trim();
    if (key.isEmpty) return Future<String?>.value(null);
    final existing = _tasks[key];
    if (existing != null) {
      existing.conditions.add(shouldStart);
      return existing.completer.future;
    }
    final task = _ZenoraPosterTask(
      key: key,
      generate: generate,
      shouldStart: shouldStart,
    );
    _tasks[key] = task;
    _queue.add(task);
    _drain();
    return task.completer.future;
  }

  bool _isStillNeeded(_ZenoraPosterTask task) {
    for (final condition in task.conditions) {
      try {
        if (condition()) return true;
      } catch (_) {
        // A disposed widget is no longer an interested owner.
      }
    }
    return false;
  }

  void _drain() {
    while (_active < _maxConcurrent && _queue.isNotEmpty) {
      final task = _queue.removeFirst();
      if (task.completer.isCompleted) continue;
      if (!_isStillNeeded(task)) {
        task.completer.complete(null);
        _tasks.remove(task.key);
        continue;
      }
      _active++;
      unawaited(_run(task));
    }
  }

  Future<void> _run(_ZenoraPosterTask task) async {
    try {
      final path = await task.generate();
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
