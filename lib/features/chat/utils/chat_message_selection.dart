import 'package:telware_cross_platform/core/models/message_model.dart';

/// Shared identity and lifecycle rules for chat message Action Mode.
///
/// Server IDs are preferred when reconciling refreshed messages, while local
/// IDs keep optimistic messages selectable before the server assigns an ID.
class ChatMessageSelection {
  const ChatMessageSelection._();

  static bool _hasIdentity(MessageModel message) =>
      message.localId.trim().isNotEmpty ||
      (message.id ?? '').trim().isNotEmpty;

  static bool _sameIdentity(MessageModel left, MessageModel right) {
    final leftLocalId = left.localId.trim();
    final rightLocalId = right.localId.trim();
    if (leftLocalId.isNotEmpty &&
        rightLocalId.isNotEmpty &&
        leftLocalId == rightLocalId) {
      return true;
    }

    final leftServerId = (left.id ?? '').trim();
    final rightServerId = (right.id ?? '').trim();
    return leftServerId.isNotEmpty &&
        rightServerId.isNotEmpty &&
        leftServerId == rightServerId;
  }

  static bool contains(
    Iterable<MessageModel> selected,
    MessageModel message,
  ) {
    if (!_hasIdentity(message)) return false;
    return selected.any((entry) => _sameIdentity(entry, message));
  }

  /// Toggles a message without depending on its position in the rendered list.
  /// The returned list is a fresh value so callers can update state atomically.
  static List<MessageModel> toggle(
    Iterable<MessageModel> current,
    MessageModel message,
  ) {
    final next = List<MessageModel>.of(current);
    if (!_hasIdentity(message)) return next;

    final existingIndex =
        next.indexWhere((entry) => _sameIdentity(entry, message));
    if (existingIndex >= 0) {
      next.removeAt(existingIndex);
    } else {
      next.add(message);
    }
    return next;
  }

  /// Replaces selected objects with their newest room snapshots, preserving
  /// selection order and dropping messages that disappeared from the room.
  ///
  /// Matching by server ID as well as local ID handles immutable model copies
  /// where the server identity is now available or a local alias has changed.
  static List<MessageModel> reconcile(
    Iterable<MessageModel> selected,
    Iterable<MessageModel> latestMessages,
  ) {
    final latest = latestMessages.toList(growable: false);
    final reconciled = <MessageModel>[];

    for (final previous in selected) {
      if (!_hasIdentity(previous)) continue;
      MessageModel? replacement;
      for (final candidate in latest) {
        if (_sameIdentity(previous, candidate)) {
          replacement = candidate;
          break;
        }
      }
      if (replacement != null && !contains(reconciled, replacement)) {
        reconciled.add(replacement);
      }
    }
    return reconciled;
  }
}
