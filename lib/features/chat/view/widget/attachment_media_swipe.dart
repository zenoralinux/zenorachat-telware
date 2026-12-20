/// Returns whether a vertical media-viewer drag is intentional enough to dismiss.
bool shouldDismissAttachmentSwipe({
  required double dragDistance,
  required double velocity,
  double distanceThreshold = 140,
  double flingDistanceThreshold = 36,
  double flingVelocityThreshold = 900,
}) {
  final distance = dragDistance.abs();
  return distance >= distanceThreshold ||
      (distance >= flingDistanceThreshold &&
          velocity.abs() >= flingVelocityThreshold);
}
