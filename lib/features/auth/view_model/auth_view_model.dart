// ignore_for_file: avoid_manual_providers_as_generated_provider_dependency
import 'dart:async';
import 'dart:io';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:telware_cross_platform/core/constants/server_constants.dart';
import 'package:telware_cross_platform/core/mock/constants_mock.dart';
import 'package:telware_cross_platform/core/mock/token_mock.dart';
import 'package:telware_cross_platform/core/mock/user_mock.dart';
import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/models/signup_result.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/providers/token_provider.dart';
import 'package:telware_cross_platform/core/providers/user_provider.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_auto_download_coordinator.dart';
import 'package:telware_cross_platform/features/auth/repository/auth_local_repository.dart';
import 'package:telware_cross_platform/features/auth/repository/auth_remote_repository.dart';
import 'package:telware_cross_platform/features/user/repository/zenora_security_repository.dart';
import 'package:telware_cross_platform/features/auth/view_model/auth_state.dart';
import 'package:telware_cross_platform/core/models/app_error.dart';
import 'package:telware_cross_platform/features/chat/view_model/chatting_controller.dart';
import 'package:url_launcher/url_launcher.dart';

part 'auth_view_model.g.dart';

@Riverpod(keepAlive: true)
class AuthViewModel extends _$AuthViewModel {
  @override
  AuthState build() {
    return AuthState.init;
  }

  Future<void> init() async {
    await Future.delayed(const Duration(seconds: 1, microseconds: 50));

    String? token = ref.read(authLocalRepositoryProvider).getToken();
    ref.read(tokenProvider.notifier).update((_) => token);

    if (token == null) {
      // Do not leave an orphaned PHP cookie behind when the app has no
      // corresponding locally persisted authenticated account.
      await ZenoraApiClient.instance.clearSession();
      state = AuthState.unauthenticated;
      return;
    }

    if (USE_MOCK_DATA) {
      final user = mockUsers[0];
      ref.read(userProvider.notifier).update((_) => user);
      state = AuthState.authenticated;
      unawaited(ZenoraAutoDownloadCoordinator.refreshPending());
      return;
    }

    // try getting updated user data
    final response = await ref.read(authRemoteRepositoryProvider).getMe(token);

    response.match((appError) {
      state = AuthState.fail(appError.error);
      if (appError.code == 401) {
        _handleLogOutState();
        return;
      }
      // getting user data from local as remote failed
      final user = ref.read(authLocalRepositoryProvider).getMe();
      ref.read(userProvider.notifier).update((_) => user);
      if (user == null) {
        state = AuthState.unauthenticated;
        return;
      }
      state = AuthState.authenticated;
      unawaited(ZenoraAutoDownloadCoordinator.refreshPending());
    }, (user) {
      ref.read(authLocalRepositoryProvider).setUser(user);
      ref.read(userProvider.notifier).update((_) => user);
      state = AuthState.authenticated;
      unawaited(ZenoraAutoDownloadCoordinator.refreshPending());
    });
  }

  bool isAuthorized() {
    String? token = ref.read(tokenProvider);
    return token != null && token.isNotEmpty;
  }

  Future<SignupResult> createZenoraAccount({
    required String displayName,
    required String username,
    required String password,
  }) async {
    state = AuthState.loading;
    final response = await ref.read(authRemoteRepositoryProvider)
        .registerZenoraAccount(
          displayName: displayName,
          username: username,
          password: password,
        );
    final result = response.match(
      (appError) {
        state = AuthState.fail(appError.error);
        return SignupResult(state: state, error: appError);
      },
      (authResponse) {
        final user = authResponse.user.copyWith(blockedUsers: const []);
        ref.read(authLocalRepositoryProvider).setToken(authResponse.token);
        ref.read(tokenProvider.notifier).update((_) => authResponse.token);
        ref.read(authLocalRepositoryProvider).setUser(user);
        ref.read(userProvider.notifier).update((_) => user);
        state = AuthState.authenticated;
        return SignupResult(state: state);
      },
    );
    if (result.state.type == AuthStateType.authenticated) {
      try {
        await ref.read(chattingControllerProvider).newLoginInit();
      } catch (error) {
        debugPrint('Zenora post-registration chat initialization deferred: $error');
      }
    }
    return result;
  }

  Future<SignupResult> signUp({
    required String email,
    required String phone,
    required String password,
    required String confirmPassword,
    required String reCaptchaResponse,
  }) async {
    state = AuthState.loading;

    // if we are using mock data, we will not send the request to the server
    if (USE_MOCK_DATA) {
      state = AuthState.unverified;
      return SignupResult(state: state);
    }

    final AppError? response = await ref
        .read(authRemoteRepositoryProvider)
        .signUp(
            email: email,
            phone: phone,
            password: password,
            confirmPassword: confirmPassword,
            reCaptchaResponse: reCaptchaResponse);
    if (response != null) {
      state = AuthState.fail(response.error);
    } else {
      state = AuthState
          .unverified; // user is not verified yet, he needs to verify his email
    }
    return SignupResult(state: state, error: response);
  }

  Future<AuthState> verifyEmail({
    required String email,
    required String code,
  }) async {
    state = AuthState.loading;

    if (USE_MOCK_DATA) {
      state = AuthState.verified;
      ref.read(authLocalRepositoryProvider).setUser(mockUsers[0]);
      ref.read(userProvider.notifier).update((_) => mockUsers[0]);

      ref.read(authLocalRepositoryProvider).setToken(tokenMock);
      ref.read(tokenProvider.notifier).update((_) => tokenMock);
      return state;
    }

    final response = await ref
        .read(authRemoteRepositoryProvider)
        .verifyEmail(email: email, code: code);

    if (response != null) {
      state = AuthState.fail(response.error);
      return state;
    } else {
      state = AuthState.verified;
    }
    return state;
  }

  Future<AuthState> sendConfirmationCode({required String email}) async {
    state = AuthState.loading;

    if (USE_MOCK_DATA) {
      state = AuthState.success('Code sent successfully');
      return state;
    }

    final AppError? response = await ref
        .read(authRemoteRepositoryProvider)
        .sendConfirmationCode(email: email);

    if (response != null) {
      state = AuthState.fail(response.error);
    } else {
      state = AuthState.success('Code sent successfully');
    }
    return state;
  }

  Future<void> login({required String email, required String password}) async {
    state = AuthState.loading;

    if (USE_MOCK_DATA) {
      if (email == mockUsers[0].email && password == userMockPassword) {
        ref.read(authLocalRepositoryProvider).setUser(mockUsers[0]);
        ref.read(userProvider.notifier).update((_) => mockUsers[0]);

        ref.read(authLocalRepositoryProvider).setToken(tokenMock);
        ref.read(tokenProvider.notifier).update((_) => tokenMock);

        await ref.read(chattingControllerProvider).newLoginInit();

        state = AuthState.authenticated;
        return;
      } else if (email == mockUsers[1].email &&
          password == otherUserMockPassword) {
        ref.read(authLocalRepositoryProvider).setUser(mockUsers[1]);
        ref.read(userProvider.notifier).update((_) => mockUsers[1]);

        ref.read(authLocalRepositoryProvider).setToken(tokenMock);
        ref.read(tokenProvider.notifier).update((_) => tokenMock);

        await ref.read(chattingControllerProvider).newLoginInit();

        state = AuthState.authenticated;
        return;
      } else {
        state = AuthState.fail('Invalid email or password');
        return;
      }
    }

    final response = await ref
        .read(authRemoteRepositoryProvider)
        .logIn(email: email, password: password);

    await response.match((appError) async {
      if (appError.code == 403) {
        state = AuthState.unverified;
      } else {
        state = AuthState.fail(appError.error);
      }
    }, (logInResponse) async {
      // Persist the authenticated identity before loading the chat snapshot.
      // A transient initial-sync error must not leave the Login screen stuck
      // in Loading after the PHP cookie session has already been established.
      UserModel user = logInResponse.user;
      ref.read(authLocalRepositoryProvider).setToken(logInResponse.token);
      ref.read(tokenProvider.notifier).update((_) => logInResponse.token);
      // ZenoraChat phase 1 only needs profile identity and the dialog list.
      // Keep the existing blocked-users UI/data slot intact for later phases.
      user = user.copyWith(blockedUsers: const []);
      ref.read(authLocalRepositoryProvider).setUser(user);
      ref.read(userProvider.notifier).update((_) => user);

      try {
        await ref.read(chattingControllerProvider).newLoginInit();
      } catch (error) {
        debugPrint('Zenora post-login chat initialization deferred: $error');
      }
      state = AuthState.authenticated;
    });
  }

  Future<void> forgotPassword(String email) async {
    debugPrint('forgot password start');
    state = AuthState.loading;
    if (USE_MOCK_DATA) {
      await Future.delayed(const Duration(seconds: 1));
      state = AuthState.success('A reset link will be sent to your email');
      return;
    }
    final appError =
        await ref.read(authRemoteRepositoryProvider).forgotPassword(email);
    if (appError != null) {
      state = AuthState.fail(appError.error);
    } else {
      state = AuthState.success('A reset link will be sent to your email');
    }
    debugPrint('forgot password end');
  }

  void googleLogIn() => _launchSocialAuth(GOOGLE_AUTH_URL);

  void githubLogIn() => _launchSocialAuth(GITHUB_AUTH_URL);

  Future<void> _launchSocialAuth(String authUrl) async {
    if (Platform.isAndroid || Platform.isIOS) {
      authUrl += '?platform=mobile';
    }
    final Uri authUri = Uri.parse(authUrl);
    try {
      if (await canLaunchUrl(authUri)) {
        await launchUrl(authUri);
      } else {
        state = AuthState.fail('Couldn\'t launch authentication page');
      }
    } catch (e) {
      state = AuthState.fail('Couldn\'t launch authentication page');
    }
  }

  Future<void> authorizeOAuth(String secretSessionId) async {
    // get the user data
    final response =
        await ref.read(authRemoteRepositoryProvider).getMe(secretSessionId);

    response.match((appError) {
      state = AuthState.fail(appError.error);
    }, (user) {
      ref.read(authLocalRepositoryProvider).setUser(user);
      ref.read(userProvider.notifier).update((_) => user);

      ref.read(authLocalRepositoryProvider).setToken(secretSessionId);
      ref.read(tokenProvider.notifier).update((_) => secretSessionId);

      state = AuthState.authenticated;
    });
  }

  Future<void> logOut() async {
    state = AuthState.loading;

    if (USE_MOCK_DATA) {
      await ZenoraAutoDownloadCoordinator.pauseForAccountChange();
      await Future.delayed(const Duration(seconds: 1));
      await ref.read(authLocalRepositoryProvider).deleteToken();
      ref.read(tokenProvider.notifier).update((_) => null);

      await ref.read(authLocalRepositoryProvider).deleteUser();
      ref.read(userProvider.notifier).update((_) => null);
      state = AuthState.unauthenticated;
      return;
    }

    try {
      await ZenoraSecurityRepository().revokeCurrentSession();
    } catch (error) {
      debugPrint('Zenora server-side logout warning: $error');
    }
    // Always clear local credentials so the user can sign out even when
    // server-side session management has been disabled by an administrator.
    await _handleLogOutState();
  }

  Future<void> logOutAllOthers() async {
    final appError =
        await ref.read(authRemoteRepositoryProvider).revokeOtherSessions();
    if (appError != null) {
      state = AuthState.fail(appError.error);
    }
  }

  /// Terminate every Zenora session and clear local identity only after
  /// both server-side revocation operations have succeeded.
  Future<bool> terminateAllSessions() async {
    state = AuthState.loading;
    try {
      await ZenoraSecurityRepository().revokeAllSessions();
      await _handleLogOutState();
      return true;
    } catch (error) {
      state = AuthState.fail(error.toString());
      return false;
    }
  }

  /// Clears only local identity/session state after account_delete.php has
  /// already revoked all server-side sessions and logged out the PHP session.
  Future<void> completeAccountDeletion() async {
    await _handleLogOutState();
  }

  Future<void> logOutAll() async {
    state = AuthState.loading;
    final repository = ref.read(authRemoteRepositoryProvider);
    final otherSessionsError = await repository.revokeOtherSessions();
    final currentSessionError = await repository.revokeCurrentSession();
    if (otherSessionsError != null || currentSessionError != null) {
      debugPrint(
        'Zenora revoke-all warning: ${otherSessionsError?.error ?? currentSessionError?.error}',
      );
    }
    await _handleLogOutState();
  }

  Future<void> _handleLogOutState() async {
    await ZenoraAutoDownloadCoordinator.pauseForAccountChange();
    final currentUser = ref.read(userProvider);
    if (currentUser?.id != null && ref.read(tokenProvider) != null) {
      ref.read(chattingControllerProvider).clear();
    }
    await ZenoraApiClient.instance.clearSession();
    await ref.read(authLocalRepositoryProvider).deleteToken();
    ref.read(tokenProvider.notifier).update((_) => null);

    await ref.read(authLocalRepositoryProvider).deleteUser();
    ref.read(userProvider.notifier).update((_) => null);
    state = AuthState.unauthenticated;
  }

  Future<void> getMe() async {
    String? token = ref.read(tokenProvider);

    if (USE_MOCK_DATA) {
      final user = mockUsers[0];
      ref.read(userProvider.notifier).update((_) => user);
      state = AuthState.authenticated;
      return;
    }

    // try getting updated user data
    final response = await ref.read(authRemoteRepositoryProvider).getMe(token!);

    response.match((appError) {
      if (appError.code == 401) {
        _handleLogOutState();
      }
    }, (user) async {
      debugPrint('** getMe is called\nuser supposed to have img');
      debugPrint(user.toString());
      ref.read(authLocalRepositoryProvider).setUser(user);
      ref.read(userProvider.notifier).update((_) => user);
    });
  }

  Future<List<UserModel>> getBlockedUsers() async {
    String? token = ref.read(tokenProvider);
    final response =
        await ref.read(authRemoteRepositoryProvider).getBlockedUsers(token!);

    return response.fold(
      (appError) {
        return [];
      },
      (blockedUsers) {
        return blockedUsers;
      },
    );
  }
}
