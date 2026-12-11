import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/user/model/zenora_security_models.dart';

void main() {
  group('Zenora security models', () {
    test('maps blocked-users fields returned by Zenora', () {
      final user = ZenoraSecurityUser.fromMap({
        'id': 123,
        'username': 'milad',
        'display_name': 'Milad Ali',
        'chat_id': 'milad_public',
        'avatar_path': 'avatar.jpg',
        'is_verified': 1,
        'blocked_at': '2026-12-11 11:00:00',
      });
      expect(user.id, 123);
      expect(user.title, 'Milad Ali');
      expect(user.handle, '@milad_public');
      expect(user.isVerified, isTrue);
      expect(user.blockedAt, '2026-12-11 11:00:00');
    });

    test('maps contacts using the actual Zenora user_id', () {
      final user = ZenoraSecurityUser.fromMap({
        'user_id': 77,
        'username': 'alice',
        'display_name': 'Alice',
        'chat_id': 'alice',
      }, idField: 'user_id');
      expect(user.id, 77);
      expect(user.handle, '@alice');
    });

    test('maps complete active-session fields', () {
      final session = ActiveSession.fromMap({
        'id': 55,
        'is_current': 1,
        'device_name': 'Android · ZenoraChat',
        'browser': 'ZenoraChat Android',
        'platform': 'Android 15',
        'ip_address': '203.0.113.5',
        'created_at': '2026-12-11 10:00:00',
        'last_active_at': '2026-12-11 10:20:00',
      });
      expect(session.id, 55);
      expect(session.isCurrent, isTrue);
      expect(session.platform, 'Android 15');
      expect(session.browser, 'ZenoraChat Android');
      expect(session.ipAddress, '203.0.113.5');
      expect(session.createdAt, '2026-12-11 10:00:00');
      expect(session.lastActiveAt, '2026-12-11 10:20:00');
    });
  });
}
