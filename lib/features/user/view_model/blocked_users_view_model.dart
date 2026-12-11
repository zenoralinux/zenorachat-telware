import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_security_repository.dart';

class BlockedUsersViewModel extends StateNotifier<AsyncValue<List<UserModel>>> {
  BlockedUsersViewModel(this._repository)
      : super(const AsyncValue.loading());

  final ZenoraSecurityRepository _repository;

  Future<void> refresh() async {
    state = const AsyncValue.loading();
    try {
      state = AsyncValue.data(await _repository.fetchBlockedUsers());
    } catch (error, stackTrace) {
      state = AsyncValue.error(error, stackTrace);
    }
  }

  Future<void> unblockUser(String userId) async {
    final parsedId = int.tryParse(userId);
    if (parsedId == null || parsedId <= 0) {
      throw ArgumentError.value(userId, 'userId', 'Invalid Zenora user ID');
    }
    await _repository.setUserBlocked(userId: parsedId, blocked: false);
    await refresh();
    if (state.hasError) {
      throw state.error ?? Exception('Could not refresh blocked users');
    }
  }
}

final blockedUsersViewModelProvider = StateNotifierProvider<
    BlockedUsersViewModel, AsyncValue<List<UserModel>>>((ref) {
  return BlockedUsersViewModel(ZenoraSecurityRepository());
});
