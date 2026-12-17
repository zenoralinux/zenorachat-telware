import 'dart:collection';

import 'package:telware_cross_platform/core/models/message_model.dart';
import 'message_identity.dart';

/// Stable, room-scoped identity for selection. localId is preferred by
/// messageIdentityKey so a pending message keeps its selection when the server
/// assigns its canonical message ID.
String messageSelectionKey(String roomId, MessageModel message) {
  final room = roomId.trim();
  final identity = messageIdentityKey(message);
  if (room.isEmpty || identity.isEmpty) return '';
  return 'room:$room|$identity';
}

/// One owner for message-selection state. The ordered set makes toolbar
/// operations deterministic while the UI still resolves messages in canonical
/// chat-history order.
class MessageSelectionState {
  MessageSelectionState({this.maxSelection = 50})
      : assert(maxSelection > 0);

  final int maxSelection;
  final LinkedHashSet<String> _keys = LinkedHashSet<String>();

  bool get isActive => _keys.isNotEmpty;
  int get length => _keys.length;
  Set<String> get keys => Set<String>.unmodifiable(_keys);
  bool contains(String key) => key.isNotEmpty && _keys.contains(key);

  /// Toggles a key. Returns false only when the key is empty or the selection
  /// limit prevents adding a new item. Existing selections can always toggle
  /// off, including when the set is at its limit.
  bool toggle(String key) {
    if (key.isEmpty) return false;
    if (_keys.remove(key)) return true;
    if (_keys.length >= maxSelection) return false;
    _keys.add(key);
    return true;
  }

  void clear() => _keys.clear();

  void removeAll(Iterable<String> keys) => _keys.removeAll(keys);
}
