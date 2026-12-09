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
import 'package:telware_cross_platform/features/auth/view_model/auth_view_model.dart';
import 'package:telware_cross_platform/features/chat/view_model/chats_view_model.dart';
import 'package:telware_cross_platform/features/stories/repository/contacts_remote_repository.dart';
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

  Future<void> updateBio(String newBio) async {
    state = UserState.loading;

    if (USE_MOCK_DATA) {
      // Simulate a successful update with mock data
      final updatedUser = mockUsers[0].copyWith(bio: newBio);
      ref
          .read(authLocalRepositoryProvider)
          .setUser(updatedUser); // Persist the change
      ref.read(userProvider.notifier).update((_) => updatedUser);
      state = UserState.success('Bio updated successfully');
      return;
    }

    final response =
        await ref.read(userRemoteRepositoryProvider).updateBio(newBio: newBio);

    response.fold(
      (appError) {
        state = UserState.fail(appError.error);
      },
      (_) {
        // Update the user locally after successful update
        final user = ref.read(userProvider);
        if (user != null) {
          final updatedUser =
              user.copyWith(bio: newBio); // Create a new User object
          ref
              .read(authLocalRepositoryProvider)
              .setUser(updatedUser); // Persist the change
          ref
              .read(userProvider.notifier)
              .update((_) => updatedUser); // Update the state
        }
        state = UserState.success('Bio updated successfully');
      },
    );
  }

  Future<void> updateUserInfo(
      String firstName, String lastName, String newBio) async {
    state = UserState.loading;

    if (USE_MOCK_DATA) {
      // Simulate a successful update with mock data
      final updatedUser = mockUsers[0].copyWith(
          screenFirstName: firstName, screenLastName: lastName, bio: newBio);
      ref.read(authLocalRepositoryProvider).setUser(updatedUser);
      ref.read(userProvider.notifier).update((_) => updatedUser);
      state = UserState.success('Screen name updated successfully');
      return;
    }

    await ref.read(userRemoteRepositoryProvider).updateScreenName(
          newScreenFirstName: firstName,
          newScreenLastName: lastName,
        );

    final response = await ref.read(userRemoteRepositoryProvider).updateBio(
          newBio: newBio,
        );

    response.fold(
      (appError) {
        state = UserState.fail(appError.error);
      },
      (_) {
        // Update the user locally after successful update
        final user = ref.read(userProvider);
        if (user != null) {
          final updatedUser = user.copyWith(
              screenFirstName: firstName,
              screenLastName: lastName,
              bio: newBio);
          ref.read(authLocalRepositoryProvider).setUser(updatedUser);
          ref.read(userProvider.notifier).update((_) => updatedUser);
        }
        state = UserState.success('Screen name updated successfully');
      },
    );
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

    if (USE_MOCK_DATA) {
      // Simulate a successful update with mock data
      final updatedUser = mockUsers[0].copyWith(username: newUsername);
      ref.read(authLocalRepositoryProvider).setUser(updatedUser);
      ref.read(userProvider.notifier).update((_) => updatedUser);
      state = UserState.success('Username updated successfully');
      return;
    }

    final response = await ref
        .read(userRemoteRepositoryProvider)
        .changeUsername(newUsername: newUsername);

    response.fold(
      (appError) {
        state = UserState.fail(appError.error);
      },
      (_) {
        // Update the user locally after successful update
        final user = ref.read(userProvider);
        if (user != null) {
          final updatedUser = user.copyWith(username: newUsername);
          ref.read(authLocalRepositoryProvider).setUser(updatedUser);
          ref.read(userProvider.notifier).update((_) => updatedUser);
        }
        state = UserState.success('Username updated successfully');
      },
    );
  }

  Future<bool> checkUsernameUniqueness(String username) async {
    state = UserState.loading;

    if (USE_MOCK_DATA) {
      // Simulate a mock check for username uniqueness
      final isUnique = username != "mock.user";
      return isUnique;
    }

    final response = await ref
        .read(userRemoteRepositoryProvider)
        .checkUsernameUniqueness(username: username, sessionId: ref.read(tokenProvider)!);

    return response.fold(
      (appError) {
        state = UserState.fail(appError.error);
        return false;
      },
      (isUnique) {
        return isUnique;
      },
    );
  }

  Future<bool> updateProfilePicture(File storyImage) async {
    try {
      await ref.read(zenoraProfileRepositoryProvider).uploadPhoto(storyImage);
      await ref.read(authViewModelProvider.notifier).getMe();
      return true;
    } catch (error) {
      debugPrint('Zenora profile photo upload failed: $error');
      state = UserState.fail('Could not upload the profile photo.');
      return false;
    }
  }

  Future<bool> deleteProfilePicture() async {
    try {
      final repository = ref.read(zenoraProfileRepositoryProvider);
      final result = await repository.fetchPhotos();
      final photos = result['photos'];
      if (photos is! List || photos.isEmpty) return false;
      Map<String, dynamic>? current;
      for (final value in photos) {
        if (value is! Map) continue;
        final row = Map<String, dynamic>.from(value);
        if (row['is_current'] == true ||
            (row['is_current'] ?? 0).toString() == '1') {
          current = row;
          break;
        }
      }
      current ??= photos.whereType<Map>().isEmpty
          ? null
          : Map<String, dynamic>.from(photos.whereType<Map>().first);
      final photoId = int.tryParse((current?['id'] ?? '').toString()) ?? 0;
      if (photoId <= 0) return false;
      await repository.deletePhoto(photoId);
      await ref.read(authViewModelProvider.notifier).getMe();
      return true;
    } catch (error) {
      debugPrint('Zenora profile photo delete failed: $error');
      state = UserState.fail('Could not delete the profile photo.');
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
