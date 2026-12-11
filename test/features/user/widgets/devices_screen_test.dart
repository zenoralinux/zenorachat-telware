import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/user/model/zenora_security_models.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_security_repository.dart';
import 'package:telware_cross_platform/features/user/view_model/devices_view_model.dart';

class FakeSecurityRepository extends ZenoraSecurityRepository {
  List<ActiveSession> sessions = <ActiveSession>[];
  int fetchCount = 0;
  int revokedOthers = 0;

  @override
  Future<List<ActiveSession>> fetchActiveSessions() async {
    fetchCount++;
    return sessions;
  }

  @override
  Future<bool> revokeSession(int sessionId) async => false;

  @override
  Future<int> revokeOtherSessions() async => revokedOthers;
}

void main() {
  group('DevicesViewModel', () {
    test('loads the server-provided active session fields', () async {
      final repository = FakeSecurityRepository()
        ..sessions = [
          ActiveSession.fromMap({
            'id': 42,
            'is_current': 1,
            'device_name': 'Android · ZenoraChat',
            'platform': 'Android',
            'browser': 'ZenoraChat Android',
            'ip_address': '203.0.113.10',
            'created_at': '2026-12-11 10:00:00',
            'last_active_at': '2026-12-11 10:15:00',
          }),
        ];
      final viewModel = DevicesViewModel(repository: repository);
      await viewModel.fetchSessions();

      expect(repository.fetchCount, 1);
      expect(viewModel.state.asData!.value.single.id, 42);
      expect(viewModel.state.asData!.value.single.isCurrent, isTrue);
      expect(viewModel.state.asData!.value.single.ipAddress, '203.0.113.10');
    });

    test('revoke of another session refreshes the session list', () async {
      final repository = FakeSecurityRepository()
        ..sessions = [
          ActiveSession.fromMap({
            'id': 9,
            'is_current': false,
            'platform': 'Windows',
          }),
        ];
      final viewModel = DevicesViewModel(repository: repository);
      await viewModel.fetchSessions();
      expect(await viewModel.revokeSession(9), isFalse);
      expect(repository.fetchCount, 2);
    });

    test('terminate other sessions reports count and refreshes list', () async {
      final repository = FakeSecurityRepository()
        ..revokedOthers = 3;
      final viewModel = DevicesViewModel(repository: repository);
      expect(await viewModel.revokeOtherSessions(), 3);
      expect(repository.fetchCount, 1);
    });
  });
}
