import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/user/model/zenora_security_models.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_security_repository.dart';

class BlockedUsersViewModel
    extends StateNotifier<AsyncValue<List<ZenoraSecurityUser>>> {
  BlockedUsersViewModel({ZenoraSecurityRepository? repository})
      : _repository = repository ?? ZenoraSecurityRepository.instance,
        super(const AsyncValue.loading());

  final ZenoraSecurityRepository _repository;

  Future<void> load() async {
    state = const AsyncValue.loading();
    try {
      state = AsyncValue.data(await _repository.fetchBlockedUsers());
    } catch (error, stackTrace) {
      state = AsyncValue.error(error, stackTrace);
    }
  }

  Future<void> unblockUser(int userId) async {
    if (userId <= 0) throw const ZenoraApiException('INVALID_USER', 422);
    await _repository.setUserBlocked(userId: userId, blocked: false);
    await load();
    if (state.hasError) throw state.error!;
  }
}

final blockedUsersViewModelProvider = StateNotifierProvider<
    BlockedUsersViewModel, AsyncValue<List<ZenoraSecurityUser>>>((ref) {
  return BlockedUsersViewModel();
});
