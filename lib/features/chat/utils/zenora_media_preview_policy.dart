/// Shared rule for deciding whether the currently-rendered media pixels
/// are still a preview or the full image / animation / video.
class ZenoraMediaPreviewPolicy {
  const ZenoraMediaPreviewPolicy._();

  static bool shouldBlur({
    required bool isPreview,
    required bool fullMediaVisible,
  }) {
    return isPreview && !fullMediaVisible;
  }
}
