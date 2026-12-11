import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/features/user/model/model.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_security_repository.dart';
import 'package:telware_cross_platform/features/user/view_model/devices_view_model.dart';

class FakeZenoraSecurityRepository extends ZenoraSecurityRepository {
  @override
  Future<List<ZenoraActiveSession>> fetchActiveSessions() async {
    return const [
      ZenoraActiveSession(
        id: 20,
        isCurrent: true,
        deviceName: 'Android device',
        browser: 'Unknown native client',
        platform: 'Android',
        ipAddress: '192.0.2.10',
        createdAt: '2026-12-11 10:00:00',
        lastActiveAt: '2026-12-11 12:00:00',
      ),
      ZenoraActiveSession(
        id: 21,
        isCurrent: false,
        deviceName: 'Windows device',
        browser: 'Microsoft Edge',
        platform: 'Windows',
        ipAddress: '192.0.2.11',
        createdAt: '2026-12-10 10:00:00',
        lastActiveAt: '2026-12-11 11:00:00',
      ),
    ];
  }
}

void main() {
  group('DevicesViewModel', () {
    test('uses server sessions and separates current from other devices',
        () async {
      final viewModel = DevicesViewModel(
        repository: FakeZenoraSecurityRepository(),
        autoLoad: false,
      );

      await viewModel.fetchSessions();

      final sections = viewModel.state.value;
      expect(sections, isNotNull);
      expect(sections, hasLength(2));
      expect(sections!.first.title, 'Current session');
      expect(sections.first.options.first.sessionId, 20);
      expect(sections.first.options.first.isCurrent, isTrue);
      expect(
        sections.first.options.any(
          (option) => option.action == 'terminate_other_sessions',
        ),
        isTrue,
      );
      expect(sections.last.title, 'Active sessions');
      expect(sections.last.options.single.sessionId, 21);
      expect(sections.last.options.single.isCurrent, isFalse);
      viewModel.dispose();
    });
  });
}
