import 'package:flutter/foundation.dart';

/// Lightweight in-process invalidation signal for a room's cached reaction
/// policy. It keeps an already-open conversation in sync after a management
/// sheet saves new reaction permissions.
class ZenoraReactionPolicyRefresh {
  ZenoraReactionPolicyRefresh._();

  static final ValueNotifier<int> revision = ValueNotifier<int>(0);
  static String? changedRoomId;

  static void notifyRoomChanged(int roomId) {
    if (roomId <= 0) return;
    changedRoomId = roomId.toString();
    revision.value++;
  }
}
