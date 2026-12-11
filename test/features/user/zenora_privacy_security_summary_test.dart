import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_security_repository.dart';

void main() {
  group('ZenoraPrivacySecuritySummary', () {
    test('parses server-authoritative counts', () {
      final summary = ZenoraPrivacySecuritySummary.fromMap({
        'blocked_users_count': 4,
        'active_sessions_enabled': true,
        'active_sessions_count': 2,
      });

      expect(summary.blockedUsersCount, 4);
      expect(summary.activeSessionsEnabled, isTrue);
      expect(summary.activeSessionsCount, 2);
    });

    test('does not present a disabled sessions feature as zero devices', () {
      final summary = ZenoraPrivacySecuritySummary.fromMap({
        'blocked_users_count': 0,
        'active_sessions_enabled': false,
        'active_sessions_count': null,
      });

      expect(summary.blockedUsersCount, 0);
      expect(summary.activeSessionsEnabled, isFalse);
      expect(summary.activeSessionsCount, isNull);
    });

    test('handles a missing session count as unavailable, not zero', () {
      final summary = ZenoraPrivacySecuritySummary.fromMap({
        'blocked_users_count': 1,
        'active_sessions_enabled': true,
      });

      expect(summary.blockedUsersCount, 1);
      expect(summary.activeSessionsCount, isNull);
    });
  });

  test('repository construction does not initialize the live API singleton', () {
    expect(() => ZenoraSecurityRepository(), returnsNormally);
  });
}
