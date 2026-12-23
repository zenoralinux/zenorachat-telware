import 'dart:typed_data';
import 'package:fpdart/fpdart.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:dio/dio.dart';
import 'package:telware_cross_platform/core/models/user_model.dart';
import 'package:telware_cross_platform/core/constants/server_constants.dart';
import 'package:telware_cross_platform/core/models/app_error.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:flutter/foundation.dart';
import 'package:telware_cross_platform/features/auth/models/auth_response_model.dart';

part 'auth_remote_repository.g.dart';

@Riverpod(keepAlive: true)
AuthRemoteRepository authRemoteRepository(AuthRemoteRepositoryRef ref) {
  return AuthRemoteRepository(dio: Dio(BASE_OPTIONS));
}

class AuthRemoteRepository {
  final Dio _dio;

  AuthRemoteRepository({
    required Dio dio,
  }) : _dio = dio;

  Future<AppError?> signUp({
    required String email,
    required String phone,
    required String password,
    required String confirmPassword,
    required String reCaptchaResponse,
  }) async {
    try {
      final response = await _dio.post('/auth/signup', data: {
        'email': email,
        'phoneNumber': phone,
        'password': password,
        'passwordConfirm': confirmPassword,
        'reCaptchaResponse': reCaptchaResponse,
      });
      debugPrint(
          '---------------------------Sign Up response: ${response.data}');

      if (response.statusCode! >= 400) {
        final String message = response.data?['message'] ?? 'Unexpected Error';
        return AppError(
          message,
          emailError: response.data?['error']?['errors']?['email']?['message'],
          phoneNumberError: response.data?['error']?['errors']?['phoneNumber']
              ?['message'],
          passwordError: response.data?['error']?['errors']?['password']
              ?['message'],
          confirmPasswordError: response.data?['error']?['errors']
              ?['passwordConfirm']?['message'],
        );
      }
    } on DioException catch (dioException) {
      return handleDioException(dioException);
    } catch (error) {
      debugPrint('Sign Up error:\n${error.toString()}');
      return AppError("Couldn't sign up now. Please, try again later.");
    }
    return null;
  }

  // todo: make sure of what does get from the back-end
  Future<AppError?> verifyEmail(
      {required String email, required String code}) async {
    try {
      final response = await _dio.post('/auth/verify',
          data: {'email': email, 'verificationCode': code});

      if (response.statusCode! >= 400) {
        final String message = response.data?['message'] ?? 'Unexpected Error';
        return AppError(message);
      }
    } on DioException catch (dioException) {
      return handleDioException(dioException);
    } catch (error) {
      debugPrint('Verify Email error:\n${error.toString()}');
      return AppError("Couldn't verify email now. Please, try again later.");
    }
    return null;
  }

  Future<AppError?> sendConfirmationCode({required String email}) async {
    try {
      final response =
          await _dio.post('/auth/send-confirmation', data: {'email': email});

      if (response.statusCode! >= 400) {
        final String message = response.data?['message'] ?? 'Unexpected Error';
        return AppError(message);
      }
    } on DioException catch (dioException) {
      return handleDioException(dioException);
    } catch (error) {
      debugPrint('Resend Confirmation Code error:\n${error.toString()}');
      return AppError("Couldn't request resend now. Please, try again later.");
    }
    return null;
  }

  Future<UserModel> _userFromZenora(Map<String, dynamic> data) async {
    final client = ZenoraApiClient.instance;
    final id = (data['id'] ?? '').toString();
    final username = (data['username'] ?? '').toString();
    final displayName = (data['display_name'] ?? username).toString().trim();
    final nameParts = displayName.split(RegExp(r'\s+'));
    final firstName = nameParts.isEmpty ? username : nameParts.first;
    final lastName = nameParts.length > 1 ? nameParts.skip(1).join(' ') : '';
    final rawAvatar = (data['avatar_path'] ?? '').toString();
    final photo = rawAvatar.isEmpty
        ? null
        : client.avatarThumbnailUrl(rawAvatar);
    Uint8List? photoBytes;
    if (rawAvatar.isNotEmpty) {
      // A transient media/cache failure must not make an otherwise valid
      // account login fail. When the authenticated session store is ready,
      // the protected thumbnail is loaded here and cached for Settings.
      try {
        photoBytes = await client.downloadAvatarBytes(rawAvatar);
      } catch (error) {
        debugPrint('[Zenora auth] profile avatar preload skipped: $error');
      }
    }
    final role = (data['role'] ?? 'user').toString();

    return UserModel(
      username: username,
      publicUsername: (data['chat_id'] ?? '').toString(),
      screenFirstName: firstName.isEmpty ? username : firstName,
      screenLastName: lastName,
      email: '',
      photo: photo,
      photoBytes: photoBytes,
      status: 'online',
      bio: (data['bio'] ?? '').toString(),
      maxFileSize: 0,
      automaticDownloadEnable: false,
      lastSeenPrivacy: '',
      readReceiptsEnablePrivacy: false,
      storiesPrivacy: '',
      picturePrivacy: '',
      invitePermissionsPrivacy: '',
      phone: '',
      id: id,
      isAdmin: role == 'admin' || role == 'admin_viewer',
      accountStatus: 'active',
    );
  }

  Future<Either<AppError, AuthResponseModel>> registerZenoraAccount({
    required String displayName,
    required String username,
    required String password,
  }) async {
    try {
      final client = ZenoraApiClient.instance;
      final payload = await client.register(
        displayName: displayName,
        username: username,
        password: password,
      );
      final me = payload['me'];
      if (me is! Map) {
        return Left(AppError(
          'ZenoraChat did not return the new account profile.',
          code: 502,
        ));
      }
      final token = client.sessionToken;
      if (token.isEmpty || !client.hasAuthenticatedCookie) {
        return Left(AppError(
          'The account was created but the sign-in session could not be saved.',
          code: 502,
        ));
      }
      return Right(AuthResponseModel(
        user: await _userFromZenora(Map<String, dynamic>.from(me)),
        token: token,
      ));
    } on ZenoraApiException catch (error) {
      return Left(AppError(error.message, code: error.statusCode));
    } on DioException catch (error) {
      return Left(AppError(
        'Could not connect to ZenoraChat. Check your internet connection.',
        code: error.response?.statusCode,
      ));
    } catch (error) {
      debugPrint('Zenora registration failed: $error');
      return Left(AppError('Could not create the ZenoraChat account. Please try again.'));
    }
  }

  Future<Either<AppError, UserModel>> getMe(String sessionId) async {
    try {
      final payload = await ZenoraApiClient.instance.fetchRooms();
      final me = payload['me'];
      if (me is! Map) {
        return Left(AppError('ZenoraChat did not return the account profile.', code: 502));
      }
      final user = await _userFromZenora(Map<String, dynamic>.from(me));
      return Right(user);
    } on ZenoraApiException catch (error) {
      if (error.statusCode == 401) {
        await ZenoraApiClient.instance.clearSession();
      }
      return Left(AppError(error.message, code: error.statusCode));
    } on DioException catch (error) {
      final code = error.response?.statusCode;
      if (code == 401) {
        await ZenoraApiClient.instance.clearSession();
      }
      return Left(AppError(
        code == 401
            ? 'Your ZenoraChat session has expired. Please sign in again.'
            : 'Could not connect to ZenoraChat. Check your internet connection.',
        code: code,
      ));
    } catch (error) {
      debugPrint('Zenora getMe error: $error');
      return Left(AppError('Could not load the ZenoraChat account.'));
    }
  }

  Future<Either<AppError, AuthResponseModel>> logIn({
    required String email,
    required String password,
  }) async {
    try {
      final payload = await ZenoraApiClient.instance.login(
        username: email,
        password: password,
      );
      final me = payload['me'];
      if (me is! Map) {
        return Left(AppError('ZenoraChat did not return the account profile.', code: 502));
      }

      final token = ZenoraApiClient.instance.sessionToken;
      if (token.isEmpty) {
        return Left(AppError('The ZenoraChat login session could not be saved.', code: 502));
      }

      return Right(AuthResponseModel(
        user: await _userFromZenora(Map<String, dynamic>.from(me)),
        token: token,
      ));
    } on ZenoraApiException catch (error) {
      return Left(AppError(error.message, code: error.statusCode));
    } on DioException catch (error) {
      final code = error.response?.statusCode;
      final data = error.response?.data;
      final errorCode = data is Map ? (data['error'] ?? '').toString() : '';
      final message = errorCode == 'INVALID_CREDENTIALS'
          ? 'Invalid username or password.'
          : 'Could not sign in to ZenoraChat. Check your connection and try again.';
      return Left(AppError(message, code: code));
    } catch (error) {
      debugPrint('Zenora login error: $error');
      return Left(AppError('Could not sign in to ZenoraChat. Please try again.'));
    }
  }

  Future<AppError?> revokeOtherSessions() async {
    try {
      await ZenoraApiClient.instance.revokeOtherSessions();
      return null;
    } on ZenoraApiException catch (error) {
      return AppError(error.message, code: error.statusCode);
    } on DioException catch (error) {
      final code = error.response?.statusCode;
      final data = error.response?.data;
      final errorCode = data is Map ? (data['error'] ?? '').toString() : '';
      final message = errorCode == 'ACTIVE_SESSIONS_DISABLED'
          ? 'Server-side session management is disabled.'
          : 'Could not revoke other ZenoraChat sessions.';
      return AppError(message, code: code);
    } catch (error) {
      debugPrint('Zenora revoke-other-sessions failed: $error');
      return AppError('Could not revoke other ZenoraChat sessions.');
    }
  }

  Future<AppError?> revokeCurrentSession() async {
    try {
      await ZenoraApiClient.instance.revokeCurrentSession();
      return null;
    } on ZenoraApiException catch (error) {
      return AppError(error.message, code: error.statusCode);
    } on DioException catch (error) {
      final code = error.response?.statusCode;
      final data = error.response?.data;
      final errorCode = data is Map ? (data['error'] ?? '').toString() : '';
      final message = errorCode == 'ACTIVE_SESSIONS_DISABLED'
          ? 'Server-side session revocation is disabled; the local session will still be cleared.'
          : 'Could not revoke the ZenoraChat session on the server.';
      return AppError(message, code: code);
    } catch (error) {
      debugPrint('Zenora logout failed: $error');
      return AppError('Could not revoke the ZenoraChat session.');
    }
  }

  Future<AppError?> logOut(
      {required String token, required String route}) async {
    try {
      final response = await _dio.post(
        route,
        options: Options(
          headers: {'X-Session-Token': token},
        ),
      );

      if (response.statusCode! >= 300 || response.statusCode! < 200) {
        final message = response.data['message'];
        return AppError(message);
      }
    } on DioException catch (dioException) {
      return handleDioException(dioException);
    } catch (e) {
      debugPrint('Log out error:\n${e.toString()}');
      return AppError('Couldn\'t perform action now. Please, try again later.');
    }
    return null;
  }

  Future<AppError?> forgotPassword(String email) async {
    try {
      debugPrint('email: $email');
      final response =
          await _dio.post('/auth/password/forget', data: {'email': email});

      debugPrint('Forgot Password response: ${response.data ?? 'No data'}');
      if (response.statusCode! >= 300 || response.statusCode! < 200) {
        final String message = response.data?['message'] ?? 'Unexpected Error';
        return AppError(message);
      }
    } on DioException catch (dioException) {
      return handleDioException(dioException);
    } catch (e) {
      debugPrint('Log in error:\n${e.toString()}');
      return AppError('Couldn\'t log in now. Please, try again later.');
    }
    return null;
  }

  Future<Either<AppError, List<UserModel>>> getBlockedUsers(
      String sessionId) async {
    try {
      final response = await _dio.get(
        '/users/block',
        options: Options(
          headers: {'X-Session-Token': sessionId},
        ),
      );

      if (response.statusCode! >= 400) {
        final String message = response.data?['message'] ?? 'Unexpected Error';
        return Left(AppError(message));
      }
      final List<dynamic> users = response.data?['data']['users'] ?? [];
      var blockedUsers = await Future.wait(
          (users).map((user) => UserModel.fromMap(user)).toList());
      return Right(blockedUsers);
    } on DioException catch (dioException) {
      return Left(handleDioException(dioException));
    } catch (error) {
      debugPrint('block user error:\n${error.toString()}');
      return Left(
          AppError("Couldn't block user now. Please, try again later."));
    }
  }

  Future<List<UserModel>> _handleGetBlockedUsers(String sessionId) async {
    final response = await getBlockedUsers(sessionId);
    return response.fold(
      (appError) {
        return [];
      },
      (blockedUsers) {
        return blockedUsers;
      },
    );
  }

  AppError handleDioException(DioException dioException) {
    String? message;
    int? code;
    if (dioException.response != null) {
      code = dioException.response!.statusCode;
      debugPrint('^&^ get me error with status: $code');

      message =
          dioException.response!.data?['message'] ?? 'Unexpected server Error';
      debugPrint(message);

      if ((code ?? 500) >= 500) {
        return AppError('Something went wrong. Please, try again later',
            emailError: dioException.response?.data?['error']?['errors']
                ?['email']?['message'],
            phoneNumberError: dioException.response?.data?['error']?['errors']
                ?['phoneNumber']?['message'],
            passwordError: dioException.response?.data?['error']?['errors']
                ?['password']?['message'],
            confirmPasswordError: dioException.response?.data?['error']
                ?['errors']?['passwordConfirm']?['message'],
            code: code ?? 500);
      }
    } else if (dioException.type == DioExceptionType.connectionTimeout ||
        dioException.type == DioExceptionType.connectionError ||
        dioException.type == DioExceptionType.unknown) {
      message = 'Failed to connect, check your internet connection.';
      debugPrint('Server is not reachable: ${dioException.message}');
    } else {
      message = 'Something wrong happened. Please, try again later.';
      debugPrint(message);
      debugPrint('Unhandled Dio Exception');
    }
    return AppError(
      message ?? 'Unexpected server error.',
      code: code,
      emailError: dioException.response?.data?['error']?['errors']?['email']
          ?['message'],
      phoneNumberError: dioException.response?.data?['error']?['errors']
          ?['phoneNumber']?['message'],
      passwordError: dioException.response?.data?['error']?['errors']
          ?['password']?['message'],
      confirmPasswordError: dioException.response?.data?['error']?['errors']
          ?['passwordConfirm']?['message'],
    );
  }
}
