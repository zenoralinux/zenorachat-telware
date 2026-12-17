/// Central build-time feature switches for optional product modules.
///
/// Stories are intentionally disabled for the current Zenora chat release.
/// Their implementation remains in lib/features/stories and can be restored
/// by changing this single flag and re-enabling the guarded routes/UI.
abstract final class FeatureFlags {
  static const bool storiesEnabled = false;
}
