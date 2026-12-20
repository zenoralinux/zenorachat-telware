import 'package:flutter/foundation.dart';

enum ZenoraActiveMediaKind { voice, music, videoNote }

/// Identifies the single media type currently owning playback focus.
/// Player widgets subscribe to this notifier instead of creating parallel
/// playback state of their own.
class ZenoraMediaPlaybackFocus {
  ZenoraMediaPlaybackFocus._();

  static final ValueNotifier<ZenoraActiveMediaKind?> activeKind =
      ValueNotifier<ZenoraActiveMediaKind?>(null);

  static void activate(ZenoraActiveMediaKind kind) {
    activeKind.value = kind;
  }

  static void clear(ZenoraActiveMediaKind kind) {
    if (activeKind.value == kind) activeKind.value = null;
  }
}
