import 'dart:typed_data';

typedef ZenoraOverlayAvatarLoader = Future<Uint8List?> Function({
  required String userId,
  required String avatarSource,
  required bool isReactionThumbnail,
});
