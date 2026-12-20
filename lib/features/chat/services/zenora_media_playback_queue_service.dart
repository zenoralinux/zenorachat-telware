import 'dart:async';

import 'package:flutter/foundation.dart';

enum ZenoraMediaQueueKind { voice, videoNote }

@immutable
class ZenoraMediaQueueItem {
  const ZenoraMediaQueueItem({
    required this.kind,
    required this.messageKey,
    required this.roomId,
    required this.messageId,
    this.filePath = '',
    this.fileName = '',
    this.downloadUrl = '',
    this.thumbnailUrl = '',
    this.caption = '',
    this.durationSeconds = 0,
  });

  final ZenoraMediaQueueKind kind;
  final String messageKey;
  final String roomId;
  final String messageId;
  final String filePath;
  final String fileName;
  final String downloadUrl;
  final String thumbnailUrl;
  final String caption;
  final int durationSeconds;

  ZenoraMediaQueueItem copyWith({String? filePath}) {
    return ZenoraMediaQueueItem(
      kind: kind,
      messageKey: messageKey,
      roomId: roomId,
      messageId: messageId,
      filePath: filePath ?? this.filePath,
      fileName: fileName,
      downloadUrl: downloadUrl,
      thumbnailUrl: thumbnailUrl,
      caption: caption,
      durationSeconds: durationSeconds,
    );
  }
}

/// One chronological Voice + Video Note queue per conversation. Each media
/// type keeps its native controller, while this service owns cross-type order
/// and advances to the next item when the active media completes.
class ZenoraMediaPlaybackQueueService {
  ZenoraMediaPlaybackQueueService._();

  static final ZenoraMediaPlaybackQueueService instance =
      ZenoraMediaPlaybackQueueService._();

  final Map<String, List<ZenoraMediaQueueItem>> _queuesByRoom =
      <String, List<ZenoraMediaQueueItem>>{};
  final Map<ZenoraMediaQueueKind,
      Future<void> Function(ZenoraMediaQueueItem item)> _handlers =
      <ZenoraMediaQueueKind, Future<void> Function(ZenoraMediaQueueItem item)>{};

  final ValueNotifier<ZenoraMediaQueueItem?> currentItemNotifier =
      ValueNotifier<ZenoraMediaQueueItem?>(null);

  bool _advancing = false;

  void registerHandler(
    ZenoraMediaQueueKind kind,
    Future<void> Function(ZenoraMediaQueueItem item) handler,
  ) {
    _handlers[kind] = handler;
  }

  void updateRoomQueue(
    String roomId,
    Iterable<ZenoraMediaQueueItem> items,
  ) {
    final key = roomId.trim();
    if (key.isEmpty) return;
    final next = List<ZenoraMediaQueueItem>.unmodifiable(
      items.where((item) => item.roomId == key),
    );
    final old = _queuesByRoom[key];
    if (old != null &&
        old.length == next.length &&
        _sameQueue(old, next)) {
      return;
    }
    _queuesByRoom[key] = next;
  }

  bool _sameQueue(
    List<ZenoraMediaQueueItem> left,
    List<ZenoraMediaQueueItem> right,
  ) {
    for (var index = 0; index < left.length; index++) {
      final a = left[index];
      final b = right[index];
      if (a.messageKey != b.messageKey ||
          a.kind != b.kind ||
          a.filePath != b.filePath ||
          a.downloadUrl != b.downloadUrl) {
        return false;
      }
    }
    return true;
  }

  List<ZenoraMediaQueueItem> queueForRoom(String roomId) =>
      _queuesByRoom[roomId.trim()] ?? const <ZenoraMediaQueueItem>[];

  void setActiveByMessageKey(
    String messageKey,
    ZenoraMediaQueueKind kind, {
    String? filePath,
  }) {
    final key = messageKey.trim();
    if (key.isEmpty) return;
    ZenoraMediaQueueItem? item;
    for (final queue in _queuesByRoom.values) {
      for (final candidate in queue) {
        if (candidate.messageKey == key && candidate.kind == kind) {
          item = candidate;
          break;
        }
      }
      if (item != null) break;
    }
    if (item != null && filePath != null && filePath.trim().isNotEmpty) {
      item = item.copyWith(filePath: filePath);
    }
    currentItemNotifier.value = item;
  }

  void setActiveItem(ZenoraMediaQueueItem item) {
    currentItemNotifier.value = item;
  }

  Future<bool> playNextAfterCompletion() async {
    if (_advancing) return false;
    final current = currentItemNotifier.value;
    if (current == null) return false;
    final queue = _queuesByRoom[current.roomId] ??
        const <ZenoraMediaQueueItem>[];
    final currentIndex =
        queue.indexWhere((item) => item.messageKey == current.messageKey);
    if (currentIndex < 0 || currentIndex + 1 >= queue.length) return false;

    _advancing = true;
    try {
      for (var index = currentIndex + 1; index < queue.length; index++) {
        final next = queue[index];
        final handler = _handlers[next.kind];
        if (handler == null) continue;
        currentItemNotifier.value = next;
        try {
          await handler(next);
          return true;
        } catch (error) {
          debugPrint('Zenora media queue skipped ${next.messageKey}: $error');
        }
      }
      return false;
    } finally {
      _advancing = false;
    }
  }

  void clearActive() {
    currentItemNotifier.value = null;
  }
}
