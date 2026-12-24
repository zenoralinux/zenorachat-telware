/// Shared rules for deciding which rendered media pixels are still previews.
class ZenoraMediaPreviewPolicy {
  const ZenoraMediaPreviewPolicy._();

  // Match the corresponding ZenoraChat Web treatments.
  static const double photoBlurSigma = 14;
  static const double albumPhotoBlurSigma = 1.2;
  static const double motionBlurSigma = 1.4;
  static const double motionSaturation = 0.86;
  static const double photoScale = 1.08;
  static const double albumPhotoScale = 1.035;
  static const double motionScale = 1.03;

  /// A preview is blurred only while preview pixels are what the widget paints.
  static bool shouldBlur({
    required bool isPreview,
    required bool fullMediaVisible,
  }) {
    return isPreview && !fullMediaVisible;
  }

  /// Avoid treating an empty optional preview URL as a valid preview.
  ///
  /// Call sites pass the URL of the image/poster they actually render, not
  /// only the preferred preview field from the API payload.
  static bool shouldBlurImage({
    required String? previewUrl,
    required bool fullMediaVisible,
  }) {
    return shouldBlur(
      isPreview: (previewUrl ?? '').trim().isNotEmpty,
      fullMediaVisible: fullMediaVisible,
    );
  }
}
