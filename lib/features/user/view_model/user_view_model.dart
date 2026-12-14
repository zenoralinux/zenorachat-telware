// ignore_for_file: avoid_manual_providers_as_generated_provider_dependency
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:telware_cross_platform/core/mock/constants_mock.dart';
import 'package:telware_cross_platform/core/mock/user_mock.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/providers/token_provider.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/features/auth/repository/auth_local_repository.dart';
import 'package:telware_cross_platform/features/auth/repository/auth_remote_repository.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/user/view_model/user_state.dart';
import 'package:telware_cross_platform/features/user/repository/user_remote_repository.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_profile_repository.dart';

part 'user_view_model.g.dart';

@Riverpod(keepAlive: true)
class UserViewModel extends _$UserViewModel {
  @override
  UserState build() {
    return UserState.init;
  }

  Future<void> init() async {
    final sessionId = ref.read(tokenProvider);

    if (sessionId == null) {
      state = UserState.unauthorized;
      return;
    }

    final response =
        await ref.read(authRemoteRepositoryProvider).getMe(sessionId);

    response.fold(
      (appError) {
        state = UserState.fail(appError.error);
      },
      (user) {
        ref.read(authLocalRepositoryProvider).setUser(user);
        ref.read(userProvider.notifier).update((_) => user);
        state = UserState.authorized;
      },
    );
  }

  Future<List<UserModel>> fetchUsers() async {
    state = UserState.loading;

    if (USE_MOCK_DATA) {
      state = UserState.success('Users fetched successfully');
      return mockUsers;
    }

    final response = await ref.read(userRemoteRepositoryProvider).fetchUsers();

    return response.fold(
      (appError) {
        state = UserState.fail(appError.error);
        return [];
      },
      (users) {
        state = UserState.success('Users fetched successfully');
        return users;
      },
    );
  }

  Future<void> updatePhoneNumber(String newPhoneNumber) async {
    state = UserState.loading;

    if (USE_MOCK_DATA) {
      // Simulate a successful update with mock data
      final updatedUser = mockUsers[0].copyWith(phone: newPhoneNumber);
      ref
          .read(authLocalRepositoryProvider)
          .setUser(updatedUser); // Persist the change
      ref.read(userProvider.notifier).update((_) => updatedUser);
      state = UserState.success('Phone number updated successfully');
      return;
    }

    final response = await ref
        .read(userRemoteRepositoryProvider)
        .changeNumber(newPhoneNumber: newPhoneNumber);

    response.fold(
      (appError) {
        state = UserState.fail(appError.error);
      },
      (_) {
        // Update the user locally after successful update
        final user = ref.read(userProvider);
        if (user != null) {
          final updatedUser =
              user.copyWith(phone: newPhoneNumber); // Create a new User object
          ref
              .read(authLocalRepositoryProvider)
              .setUser(updatedUser); // Persist the change
          ref
              .read(userProvider.notifier)
              .update((_) => updatedUser); // Update the state
        }
        state = UserState.success('Phone number updated successfully');
      },
    );
  }

  Future<void> _persistZenoraProfile(UserModel updatedUser) async {
    await ref.read(authLocalRepositoryProvider).setUser(updatedUser);
    ref.read(userProvider.notifier).update((_) => updatedUser);
  }

  Future<void> updateBio(String newBio) async {
    state = UserState.loading;
    if (USE_MOCK_DATA) {
      final current = ref.read(userProvider) ?? mockUsers[0];
      await _persistZenoraProfile(current.copyWith(bio: newBio));
      state = UserState.success('Bio updated successfully');
      return;
    }

    try {
      await ZenoraProfileRepository.instance.updateOwnProfile(bio: newBio);
      final current = ref.read(userProvider);
      if (current != null) {
        await _persistZenoraProfile(current.copyWith(bio: newBio));
      }
      state = UserState.success('Bio updated successfully');
    } catch (error) {
      state = UserState.fail(error.toString());
    }
  }

  Future<bool> updateUserInfo(
    String firstName,
    String lastName,
    String newBio,
  ) async {
    state = UserState.loading;
    final displayName = ('$firstName $lastName').trim();

    if (USE_MOCK_DATA) {
      final current = ref.read(userProvider) ?? mockUsers[0];
      await _persistZenoraProfile(current.copyWith(
        screenFirstName: firstName,
        screenLastName: lastName,
        bio: newBio,
      ));
      state = UserState.success('Profile updated successfully');
      return true;
    }

    try {
      await ZenoraProfileRepository.instance.updateOwnProfile(
        displayName: displayName,
        bio: newBio,
      );
      final current = ref.read(userProvider);
      if (current != null) {
        await _persistZenoraProfile(current.copyWith(
          screenFirstName: firstName,
          screenLastName: lastName,
          bio: newBio,
        ));
      }
      state = UserState.success('Profile updated successfully');
      return true;
    } catch (error) {
      state = UserState.fail(error.toString());
      return false;
    }
  }

  /// Refreshes the signed-in profile from Zenora and updates both local
  /// persistence and Riverpod state. Used when Profile Info is opened so the
  /// editor never starts from stale Telware/Hive data.
  Future<UserModel?> refreshOwnProfile(int userId) async {
    if (userId <= 0) return null;
    final refreshed =
        await ZenoraProfileRepository.instance.refreshCurrentUser(userId);
    if (refreshed != null) await _persistZenoraProfile(refreshed);
    return refreshed;
  }

  Future<List<Map<String, dynamic>>> fetchAvailablePersonalChannels() {
    return ZenoraProfileRepository.instance.fetchAvailablePersonalChannels();
  }

  Future<bool> updatePersonalChannel(int roomId) async {
    state = UserState.loading;
    try {
      await ZenoraProfileRepository.instance.updatePersonalChannel(roomId);
      state = UserState.success(
        roomId == 0
            ? 'Personal channel removed from profile'
            : 'Personal channel connected to profile',
      );
      return true;
    } catch (error) {
      state = UserState.fail(error.toString());
      return false;
    }
  }

  Future<void> updateEmail({required String newEmail}) async {
    state = UserState.loading;

    if (USE_MOCK_DATA) {
      // Simulate a successful update with mock data
      final updatedUser = mockUsers[0].copyWith(email: newEmail);
      ref.read(authLocalRepositoryProvider).setUser(updatedUser);
      ref.read(userProvider.notifier).update((_) => updatedUser);
      state = UserState.success('Email updated successfully');
      return;
    }

    final response = await ref.read(userRemoteRepositoryProvider).updateEmail(
          newEmail: newEmail,
        );

    response.fold(
      (appError) {
        state = UserState.fail(appError.error);
      },
      (_) {
        // Update the user locally after successful update
        final user = ref.read(userProvider);
        if (user != null) {
          final updatedUser = user.copyWith(email: newEmail);
          ref.read(authLocalRepositoryProvider).setUser(updatedUser);
          ref.read(userProvider.notifier).update((_) => updatedUser);
        }
        state = UserState.success('Email updated successfully');
      },
    );
  }

  Future<void> changeUsername(String newUsername) async {
    state = UserState.loading;
    final normalizedUsername =
        newUsername.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();
    if (USE_MOCK_DATA) {
      final current = ref.read(userProvider) ?? mockUsers[0];
      await _persistZenoraProfile(
        current.copyWith(publicUsername: normalizedUsername),
      );
      state = UserState.success('Username updated successfully');
      return;
    }

    try {
      final result = await ZenoraProfileRepository.instance.updateOwnProfile(
        publicUsername: normalizedUsername,
      );
      final savedUsername =
          (result['chat_id'] ?? normalizedUsername).toString().trim();
      final current = ref.read(userProvider);
      if (current != null) {
        await _persistZenoraProfile(
          current.copyWith(publicUsername: savedUsername),
        );
      }
      state = UserState.success('Username updated successfully');
    } catch (error) {
      state = UserState.fail(error.toString());
    }
  }

  Future<bool> checkUsernameUniqueness(String username) async {
    if (USE_MOCK_DATA) {
      final current = ref.read(userProvider);
      return username.trim().isEmpty ||
          username.trim() == (current?.publicUsername ?? '') ||
          username != "mock.user";
    }

    try {
      return await ZenoraProfileRepository.instance
          .isPublicUsernameAvailable(username);
    } catch (error) {
      state = UserState.fail(error.toString());
      return false;
    }
  }

  Future<bool> updateProfilePicture(File image) async {
    try {
      await ZenoraProfileRepository.instance.uploadProfilePhoto(image);
      final current = ref.read(userProvider);
      final userId = int.tryParse(current?.id ?? '') ?? 0;
      if (userId > 0) {
        final refreshed = await ZenoraProfileRepository.instance
            .refreshCurrentUser(userId);
        if (refreshed != null) await _persistZenoraProfile(refreshed);
      }
      return true;
    } catch (error) {
      state = UserState.fail(error.toString());
      return false;
    }
  }

  Future<bool> deleteProfilePicture() async {
    try {
      final current = ref.read(userProvider);
      final userId = int.tryParse(current?.id ?? '') ?? 0;
      if (userId <= 0) return false;
      final photos = await ZenoraProfileRepository.instance
          .fetchProfilePhotos(userId);
      final currentPhotos = photos.where((photo) {
        final value = photo['is_current'];
        return value == true || value == 1 || value == '1';
      }).toList(growable: false);
      final currentPhoto =
          currentPhotos.isEmpty ? null : currentPhotos.first;
      final photoId = int.tryParse((currentPhoto?['id'] ?? '').toString()) ?? 0;
      if (photoId <= 0) return false;
      await ZenoraProfileRepository.instance.deleteProfilePhoto(photoId);
      final refreshed = await ZenoraProfileRepository.instance
          .refreshCurrentUser(userId);
      if (refreshed != null) await _persistZenoraProfile(refreshed);
      return true;
    } catch (error) {
      state = UserState.fail(error.toString());
      return false;
    }
  }

  Future<void> changeLastSeenPrivacy(String newPrivacy) async {
    state = UserState.loading;

    if (USE_MOCK_DATA) {
      // Simulate a successful update with mock data
      final updatedUser = mockUsers[0].copyWith(lastSeenPrivacy: newPrivacy);
      ref.read(authLocalRepositoryProvider).setUser(updatedUser);
      ref.read(userProvider.notifier).update((_) => updatedUser);
      state = UserState.success('Last seen privacy updated successfully');
      return;
    }

    final response = await ref
        .read(userRemoteRepositoryProvider)
        .changeLastSeenPrivacy(privacy: newPrivacy);

    response.fold(
      (appError) {
        state = UserState.fail(appError.error);
      },
      (_) {
        // Update the user locally after successful update
        final user = ref.read(userProvider);
        if (user != null) {
          final updatedUser = user.copyWith(lastSeenPrivacy: newPrivacy);
          ref.read(authLocalRepositoryProvider).setUser(updatedUser);
          ref.read(userProvider.notifier).update((_) => updatedUser);
        }
        state = UserState.success('Last seen privacy updated successfully');
      },
    );
  }

  Future<void> changeProfilePhotoPrivacy(String newPrivacy) async {
    state = UserState.loading;

    if (USE_MOCK_DATA) {
      // Simulate a successful update with mock data
      final updatedUser = mockUsers[0].copyWith(picturePrivacy: newPrivacy);
      ref.read(authLocalRepositoryProvider).setUser(updatedUser);
      ref.read(userProvider.notifier).update((_) => updatedUser);
      state = UserState.success('Profile photo privacy updated successfully');
      return;
    }

    final response = await ref
        .read(userRemoteRepositoryProvider)
        .changeProfilePhotoPrivacy(privacy: newPrivacy);

    response.fold(
      (appError) {
        state = UserState.fail(appError.error);
      },
      (_) {
        // Update the user locally after successful update
        final user = ref.read(userProvider);
        if (user != null) {
          final updatedUser = user.copyWith(picturePrivacy: newPrivacy);
          ref.read(authLocalRepositoryProvider).setUser(updatedUser);
          ref.read(userProvider.notifier).update((_) => updatedUser);
        }
        state = UserState.success('Profile photo privacy updated successfully');
      },
    );
  }

  Future<void> changeInvitePermissions(String newPermissions) async {
    state = UserState.loading;

    if (USE_MOCK_DATA) {
      // Simulate a successful update with mock data
      final updatedUser =
          mockUsers[0].copyWith(invitePermissionsPrivacy: newPermissions);
      ref.read(authLocalRepositoryProvider).setUser(updatedUser);
      ref.read(userProvider.notifier).update((_) => updatedUser);
      state = UserState.success('Invite permissions updated successfully');
      return;
    }

    final response = await ref
        .read(userRemoteRepositoryProvider)
        .changeInvitePermissions(permissions: newPermissions);

    response.fold(
      (appError) {
        state = UserState.fail(appError.error);
      },
      (_) {
        // Update the user locally after successful update
        final user = ref.read(userProvider);
        if (user != null) {
          final updatedUser =
              user.copyWith(invitePermissionsPrivacy: newPermissions);
          ref.read(authLocalRepositoryProvider).setUser(updatedUser);
          ref.read(userProvider.notifier).update((_) => updatedUser);
        }
        state = UserState.success('Invite permissions updated successfully');
      },
    );
  }

  Future<void> blockUser({required String userId}) async {
    state = UserState.loading;

    if (USE_MOCK_DATA) {
      state = UserState.success('block user done successfully');
      return;
    }

    final response =
        await ref.read(userRemoteRepositoryProvider).blockUser(userId: userId);

    response.fold(
      (appError) {
        state = UserState.fail(appError.error);
      },
      (_) async {
        UserModel? blockedUser =
            await ref.read(chatsViewModelProvider.notifier).getUser(userId);
        if (blockedUser != null) {
          UserModel user = ref.read(userProvider)!;
          List<UserModel> blockedUsers = user.blockedUsers ?? [];
          blockedUsers.add(blockedUser);
          user = user.copyWith(blockedUsers: blockedUsers);
          ref.read(userProvider.notifier).update((_) => user);
          ref.read(authLocalRepositoryProvider).setUser(user);
        }
        state = UserState.success('block user done successfully');
        return;
      },
    );
  }

  Future<void> unblockUser({required String userId}) async {
    state = UserState.loading;

    if (USE_MOCK_DATA) {
      state = UserState.success('unblock user done successfully');
      return;
    }

    final response = await ref
        .read(userRemoteRepositoryProvider)
        .unblockUser(userId: userId);

    response.fold(
      (appError) {
        state = UserState.fail(appError.error);
      },
      (_) async {
        UserModel user = ref.read(userProvider)!;
        List<UserModel> blockedUsers = user.blockedUsers ?? [];
        blockedUsers.removeWhere((element) => element.id == userId);
        user = user.copyWith(blockedUsers: blockedUsers);
        ref.read(userProvider.notifier).update((_) => user);
        ref.read(authLocalRepositoryProvider).setUser(user);
        state = UserState.success('unblock user done successfully');
        return;
      },
    );
  }

  Future<void> banUser({
    required String userId,
  }) async {
    final sessionID = ref.read(tokenProvider);
    final response = await ref
        .read(userRemoteRepositoryProvider)
        .banUser(sessionID: sessionID!, userID: userId);
    response.fold(
      (appError) {
        state = UserState.fail(appError.error);
      },
      (_) {
        debugPrint('!!! user banned');
      },
    );
  }

  Future<void> activateUser({
    required String userId,
  }) async {
    final sessionID = ref.read(tokenProvider);
    final response = await ref
        .read(userRemoteRepositoryProvider)
        .activateUser(sessionID: sessionID!, userID: userId);

    response.fold(
      (appError) {
        state = UserState.fail(appError.error);
      },
      (_) {
        debugPrint('!!! user activated');
      },
    );
  }

  Future<void> deactivateUser({
    required String userId,
  }) async {
    final sessionID = ref.read(tokenProvider);
    final response = await ref
        .read(userRemoteRepositoryProvider)
        .deactivateUser(sessionID: sessionID!, userID: userId);
    response.fold(
      (appError) {
        state = UserState.fail(appError.error);
      },
      (_) {
        debugPrint('!!! user deactivated');
      },
    );
  }
}
