import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:telware_cross_platform/features/user/model/zenora_security_models.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_security_repository.dart';

class DevicesViewModel
    extends StateNotifier<AsyncValue<List<ActiveSession>>> {
  DevicesViewModel({ZenoraSecurityRepository? repository})
      : _repository = repository ?? ZenoraSecurityRepository.instance,
        super(const AsyncValue.loading());

  final ZenoraSecurityRepository _repository;

  Future<void> fetchSessions() async {
    state = const AsyncValue.loading();
    try {
      state = AsyncValue.data(await _repository.fetchActiveSessions());
    } catch (error, stackTrace) {
      state = AsyncValue.error(error, stackTrace);
    }
  }

  Future<bool> revokeSession(int sessionId) async {
    final currentRevoked = await _repository.revokeSession(sessionId);
    if (!currentRevoked) await fetchSessions();
    return currentRevoked;
  }

  Future<int> revokeOtherSessions() async {
    final count = await _repository.revokeOtherSessions();
    await fetchSessions();
    return count;
  }

  Future<int> revokeAllSessions() => _repository.revokeAllSessions();
}

final devicesViewModelProvider = StateNotifierProvider<
    DevicesViewModel, AsyncValue<List<ActiveSession>>>((ref) {
  return DevicesViewModel();
});
