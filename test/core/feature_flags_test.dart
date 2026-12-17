import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/feature_flags.dart';

void main() {
  group('FeatureFlags', () {
    test('Stories stay disabled in the current release', () {
      expect(FeatureFlags.storiesEnabled, isFalse);
    });
  });
}
