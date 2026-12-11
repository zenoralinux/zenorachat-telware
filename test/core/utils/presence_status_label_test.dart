import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/utils/presence_status_label.dart';

void main() {
  group('presenceStatusLabel', () {
    final now = DateTime(2026, 12, 11, 15, 0);

    test('online state takes priority over an old timestamp', () {
      expect(
        presenceStatusLabel(
          isOnline: true,
          lastSeenAt: DateTime(2026, 12, 1),
          now: now,
        ),
        'online',
      );
    });

    test('does not expose a timestamp when none is available', () {
      expect(
        presenceStatusLabel(isOnline: false, lastSeenAt: null, now: now),
        'offline',
      );
    });

    test('shows the time for a same-day last seen value', () {
      expect(
        presenceStatusLabel(
          isOnline: false,
          lastSeenAt: DateTime(2026, 12, 11, 13, 30),
          now: now,
        ),
        'last seen at 1:30 PM',
      );
    });

    test('shows a date for older last seen values', () {
      expect(
        presenceStatusLabel(
          isOnline: false,
          lastSeenAt: DateTime(2026, 12, 1, 13, 30),
          now: now,
        ),
        'last seen on Dec 1, 2026',
      );
    });

    test('hides timestamps that are unexpectedly in the future', () {
      expect(
        presenceStatusLabel(
          isOnline: false,
          lastSeenAt: DateTime(2026, 12, 11, 15, 1),
          now: now,
        ),
        'offline',
      );
    });
  });
}
