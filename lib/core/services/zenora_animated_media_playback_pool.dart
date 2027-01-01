import 'dart:async';

/// Shared limit for animated WebM media across sticker and GIF surfaces.
///
/// A single process-wide pool prevents each picker or chat row from creating
/// its own unbounded collection of native video decoders.
class ZenoraAnimatedMediaPlaybackPool {
  ZenoraAnimatedMediaPlaybackPool._();

  static const int maxConcurrentPlayers = 2;

  static final Set<Object> _active = <Object>{};
  static final List<_PlaybackWaiter> _waiting = <_PlaybackWaiter>[];

  static int get activeCount => _active.length;
  static int get waitingCount => _waiting.length;

  static Future<bool> acquire(Object owner) {
    if (_active.contains(owner)) return Future<bool>.value(true);
    if (_active.length < maxConcurrentPlayers) {
      _active.add(owner);
      return Future<bool>.value(true);
    }

    final completer = Completer<bool>();
    _waiting.add(_PlaybackWaiter(owner, completer));
    return completer.future;
  }

  /// Cancels a pending reservation. Active players must be released separately.
  static void cancel(Object owner) {
    final index = _waiting.indexWhere((waiter) => identical(waiter.owner, owner));
    if (index < 0) return;
    final waiter = _waiting.removeAt(index);
    if (!waiter.completer.isCompleted) waiter.completer.complete(false);
  }

  static void release(Object owner) {
    if (!_active.remove(owner)) return;

    while (_active.length < maxConcurrentPlayers && _waiting.isNotEmpty) {
      final waiter = _waiting.removeAt(0);
      if (waiter.completer.isCompleted) continue;
      _active.add(waiter.owner);
      waiter.completer.complete(true);
    }
  }
}

class _PlaybackWaiter {
  const _PlaybackWaiter(this.owner, this.completer);

  final Object owner;
  final Completer<bool> completer;
}
