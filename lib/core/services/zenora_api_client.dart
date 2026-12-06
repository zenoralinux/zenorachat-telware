import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:path_provider/path_provider.dart';

/// Session-aware HTTP client for the ZenoraChat PHP API.
///
/// The current ZenoraChat API authenticates with PHP cookies and CSRF rather
/// than the legacy Telware X-Session-Token contract. Cookies are persisted in
/// Hive so a successful login survives process death and app restarts.
class ZenoraApiClient {
  ZenoraApiClient._() {
    dio = Dio(
      BaseOptions(
        baseUrl: apiBaseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
        sendTimeout: const Duration(seconds: 30),
        followRedirects: true,
        headers: const {'Accept': 'application/json'},
      ),
    );
    dio.interceptors.add(_ZenoraCookieInterceptor(this));
  }

  static final ZenoraApiClient instance = ZenoraApiClient._();

  static const String _defaultWebBaseUrl =
      'https://miladalizadw.ir/telegram/';
  static const String _defaultApiBaseUrl =
      'https://miladalizadw.ir/telegram/api/';

  late final Dio dio;
  Map<String, String> _cookies = <String, String>{};
  bool _cookiesLoaded = false;

  Box<String> get _sessionBox => Hive.box<String>('zenora-session');

  String get webBaseUrl {
    final configured = dotenv.env['ZENORA_WEB_URL'] ?? _defaultWebBaseUrl;
    return configured.endsWith('/') ? configured : '$configured/';
  }

  String get apiBaseUrl {
    final configured = dotenv.env['ZENORA_API_URL'] ?? _defaultApiBaseUrl;
    return configured.endsWith('/') ? configured : '$configured/';
  }

  String get sessionToken =>
      _cookies['PHPSESSID'] ?? _cookies['zenorachat_auth'] ?? '';

  bool get hasAuthenticatedCookie =>
      (_cookies['zenorachat_auth'] ?? '').isNotEmpty;

  Future<void> _ensureCookiesLoaded() async {
    if (_cookiesLoaded) return;
    _cookiesLoaded = true;
    try {
      final raw = _sessionBox.get('cookies');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          _cookies = decoded.map(
            (key, value) => MapEntry(key.toString(), value.toString()),
          );
        }
      }
    } catch (error) {
      debugPrint('Zenora cookie restore failed: $error');
      _cookies = <String, String>{};
    }
  }

  String _cookieHeader() => _cookies.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('; ');

  Future<void> _captureCookies(List<String> setCookieHeaders) async {
    await _ensureCookiesLoaded();
    var changed = false;

    for (final header in setCookieHeaders) {
      final firstPart = header.split(';').first.trim();
      final separator = firstPart.indexOf('=');
      if (separator <= 0) continue;

      final name = firstPart.substring(0, separator).trim();
      final value = firstPart.substring(separator + 1).trim();
      if (name.isEmpty) continue;

      final lowerHeader = header.toLowerCase();
      final shouldDelete = value.isEmpty ||
          lowerHeader.contains('max-age=0') ||
          lowerHeader.contains('max-age= -1');
      if (shouldDelete) {
        changed = _cookies.remove(name) != null || changed;
      } else {
        _cookies[name] = value;
        changed = true;
      }
    }

    if (changed) {
      await _sessionBox.put('cookies', jsonEncode(_cookies));
    }
  }

  Future<void> _saveCsrf(String token) async {
    if (token.isEmpty) return;
    await _sessionBox.put('csrf', token);
  }

  Future<String> _getSavedCsrf() async {
    return _sessionBox.get('csrf') ?? '';
  }

  /// Resolve paths emitted by PHP (web-absolute or API-relative) to absolute
  /// URLs that Flutter image and media widgets can consume.
  String resolvePublicUrl(dynamic rawValue) {
    final raw = (rawValue ?? '').toString().trim();
    if (raw.isEmpty) return '';
    final parsed = Uri.tryParse(raw);
    if (parsed != null && parsed.hasScheme) return raw;

    final webUri = Uri.parse(webBaseUrl);
    if (raw.startsWith('/')) {
      return webUri.origin + raw;
    }
    return webBaseUrl + raw.replaceFirst(RegExp(r'^\./'), '');
  }

  Future<Map<String, dynamic>> login({
    required String username,
    required String password,
  }) async {
    // Challenge creates the PHP session and supplies the CSRF token for the
    // subsequent credential POST. The interceptor stores its Set-Cookie.
    final challengeResponse = await dio.get('mobile_auth_challenge.php');
    final challenge = _asStringMap(challengeResponse.data);
    if (challenge['ok'] != true) {
      throw ZenoraApiException(
        'Could not start a secure login session.',
        challengeResponse.statusCode,
      );
    }

    final csrf = (challenge['csrf'] ?? '').toString();
    if (csrf.isEmpty) {
      throw ZenoraApiException('The server did not return a CSRF token.', 502);
    }
    await _saveCsrf(csrf);

    final loginResponse = await dio.post(
      'mobile_login.php',
      data: FormData.fromMap({
        'username': username.trim(),
        'password': password,
        'csrf': csrf,
      }),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );

    final payload = _asStringMap(loginResponse.data);
    if (payload['ok'] != true || payload['me'] is! Map) {
      final code = loginResponse.statusCode ?? 401;
      final error = (payload['error'] ?? '').toString();
      final message = error == 'INVALID_CREDENTIALS'
          ? 'Invalid username or password.'
          : error == 'CREDENTIALS_REQUIRED'
              ? 'Enter your username and password.'
              : 'ZenoraChat login failed. ($error)';
      throw ZenoraApiException(message, code);
    }

    final refreshedCsrf = (payload['csrf'] ?? '').toString();
    if (refreshedCsrf.isNotEmpty) await _saveCsrf(refreshedCsrf);
    await _ensureCookiesLoaded();
    if (!hasAuthenticatedCookie) {
      throw ZenoraApiException(
        'Login succeeded but the authenticated session cookie was not received.',
        502,
      );
    }
    return payload;
  }

  /// Downloads a protected Zenora asset through the authenticated client.
  /// Cookies are only attached to the configured Zenora origin.
  Future<Uint8List?> downloadProtectedBytes(String url) async {
    final uri = Uri.tryParse(url);
    final apiOrigin = Uri.parse(apiBaseUrl).origin;
    final webOrigin = Uri.parse(webBaseUrl).origin;
    if (uri == null || !uri.hasScheme || uri.origin != apiOrigin || uri.origin != webOrigin) {
      throw const ZenoraApiException('Refusing to send session cookies to an untrusted host.', 400);
    }

    final response = await dio.getUri<List<int>>(
      uri,
      options: Options(responseType: ResponseType.bytes),
    );
    final bytes = response.data;
    if (response.statusCode == null || response.statusCode! < 200 || response.statusCode! >= 300 || bytes == null) {
      return null;
    }
    return Uint8List.fromList(bytes);
  }

  /// Builds the authenticated media endpoint URL from the server's stored upload name.
  String mediaDownloadUrl(dynamic storedName) {
    final name = (storedName ?? '').toString().trim();
    if (name.isEmpty) return '';
    final endpoint = Uri.parse(apiBaseUrl).resolve('media_download.php');
    return endpoint.replace(queryParameters: {'path': name}).toString();
  }

  /// Streams a protected Zenora media file to disk using the persisted PHP cookie.
  Future<Response<dynamic>> downloadProtectedFile({
    required String url,
    required String savePath,
    CancelToken? cancelToken,
    void Function(int received, int total)? onReceiveProgress,
  }) async {
    final uri = Uri.tryParse(url);
    final apiOrigin = Uri.parse(apiBaseUrl).origin;
    final webOrigin = Uri.parse(webBaseUrl).origin;
    if (uri == null ||
        !uri.hasScheme ||
        uri.origin != apiOrigin ||
        uri.origin != webOrigin ||
        uri.path != Uri.parse(apiBaseUrl).resolve('media_download.php').path) {
      throw const ZenoraApiException(
        'Refusing to download media from an untrusted Zenora URL.',
        400,
      );
    }
    return dio.downloadUri(
      uri,
      savePath,
      cancelToken: cancelToken,
      onReceiveProgress: onReceiveProgress,
      deleteOnError: true,
      options: Options(
        followRedirects: false,
        receiveTimeout: const Duration(minutes: 15),
        headers: const {'Accept': 'audio/*,video/*,application/octet-stream'},
        validateStatus: (status) =>
            status != null && status >= 200 && status < 300,
      ),
    );
  }

  /// Returns a previously downloaded protected asset for a stable message key.
  Future<String?> cachedProtectedMediaPath({
    required String url,
    required String cacheKey,
    String? fileName,
  }) async {
    final uri = Uri.tryParse(url);
    final apiOrigin = Uri.parse(apiBaseUrl).origin;
    final webOrigin = Uri.parse(webBaseUrl).origin;
    if (uri == null ||
        !uri.hasScheme ||
        uri.origin != apiOrigin ||
        uri.origin != webOrigin ||
        uri.path != Uri.parse(apiBaseUrl).resolve('media_download.php').path) {
      return null;
    }
    final path = await _protectedMediaCachePath(
      url: url,
      cacheKey: cacheKey,
      fileName: fileName,
    );
    final file = File(path);
    if (!await file.exists() || await file.length() <= 0) return null;
    return path;
  }

  Future<String> _protectedMediaCachePath({
    required String url,
    required String cacheKey,
    String? fileName,
  }) async {
    final uri = Uri.parse(url);
    final safeKey = cacheKey.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    if (safeKey.isEmpty || safeKey == '.' || safeKey == '..') {
      throw const ZenoraApiException('Invalid voice cache key.', 422);
    }

    final rawName = (fileName ?? '').trim().isNotEmpty
        ? fileName!.trim()
        : (uri.queryParameters['path'] ?? '').split('/').last;
    final storedName = (uri.queryParameters['path'] ?? '').split('/').last;

    String? validExtension(String name) {
      final dot = name.lastIndexOf('.');
      if (dot <= 0 || dot >= name.length - 1) return null;
      final candidate = name.substring(dot).toLowerCase();
      final suffix = candidate.substring(1);
      if (suffix.isEmpty || suffix.length > 10) return null;
      if (!RegExp(r'^[a-z0-9]+$').hasMatch(suffix)) return null;
      return candidate;
    }

    final extension = validExtension(rawName) ??
        validExtension(storedName) ??
        '.audio';

    final documents = await getApplicationDocumentsDirectory();
    final cacheDirectory = Directory(documents.path + '/zenora-voice-cache');
    await cacheDirectory.create(recursive: true);
    return cacheDirectory.path + '/' + safeKey + extension;
  }

  /// Downloads protected media to app storage. A cacheKey makes the final path
  /// stable across chat rebuilds and application restarts.
  Future<String> downloadProtectedMedia({
    required String url,
    String? fileName,
    String? cacheKey,
    CancelToken? cancelToken,
    void Function(int received, int total)? onReceiveProgress,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      throw const ZenoraApiException('Invalid media download URL.', 400);
    }

    if (cacheKey != null && cacheKey.trim().isNotEmpty) {
      final savePath = await _protectedMediaCachePath(
        url: url,
        cacheKey: cacheKey,
        fileName: fileName,
      );
      final destination = File(savePath);
      if (await destination.exists() && await destination.length() > 0) {
        return savePath;
      }

      final temporaryPath = savePath + '.part';
      try {
        await downloadProtectedFile(
          url: url,
          savePath: temporaryPath,
          cancelToken: cancelToken,
          onReceiveProgress: onReceiveProgress,
        );
        final temporaryFile = File(temporaryPath);
        if (!await temporaryFile.exists() || await temporaryFile.length() <= 0) {
          throw const ZenoraApiException('The downloaded media file is empty.', 502);
        }
        if (await destination.exists()) await destination.delete();
        await temporaryFile.rename(savePath);
        return savePath;
      } catch (_) {
        final partial = File(temporaryPath);
        if (await partial.exists()) {
          try { await partial.delete(); } catch (_) {}
        }
        rethrow;
      }
    }

    // Backward-compatible random cache path for existing non-voice callers.
    final documents = await getApplicationDocumentsDirectory();
    final cacheDirectory = Directory(documents.path + '/zenora-voice-cache');
    await cacheDirectory.create(recursive: true);
    final rawName = (fileName ?? '').trim().isNotEmpty
        ? fileName!.trim()
        : (uri.queryParameters['path'] ?? '').split('/').last;
    var safeName = rawName.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    if (safeName.isEmpty || safeName == '.' || safeName == '..') {
      safeName = 'voice-message.m4a';
    }
    final dot = safeName.lastIndexOf('.');
    final stem = dot > 0 ? safeName.substring(0, dot) : safeName;
    final extension = dot > 0 ? safeName.substring(dot) : '.audio';
    final nonce = List<String>.generate(
      6,
      (_) => math.Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final savePath = cacheDirectory.path + '/' + stem + '_' + nonce + extension;
    await downloadProtectedFile(
      url: url,
      savePath: savePath,
      cancelToken: cancelToken,
      onReceiveProgress: onReceiveProgress,
    );
    final downloaded = File(savePath);
    if (!await downloaded.exists() || await downloaded.length() <= 0) {
      throw const ZenoraApiException('The downloaded media file is empty.', 502);
    }
    return savePath;
  }

  /// Fetches a bounded full-message page, including media metadata.
  /// The API accepts cursor for older pages and after_id for live updates.
  Future<Map<String, dynamic>> fetchMessages({
    required int roomId,
    int limit = 80,
    int? beforeMessageId,
    int? afterMessageId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    if (beforeMessageId != null && afterMessageId != null) {
      throw const ZenoraApiException('Only one history cursor can be used at a time.', 422);
    }

    final response = await dio.get(
      'messages_fetch.php',
      queryParameters: <String, dynamic>{
        'room_id': roomId,
        'direction': 'older',
        'limit': limit.clamp(1, 200).toInt(),
        if (beforeMessageId != null) 'cursor': beforeMessageId,
        if (afterMessageId != null) 'after_id': afterMessageId,
      },
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['messages'] is! List) {
      final error = (payload['error'] ?? 'MESSAGE_HISTORY_FETCH_FAILED').toString();
      throw ZenoraApiException(error, response.statusCode ?? 502);
    }
    return payload;
  }


  /// Uploads a circular video note through Zenora's authenticated chunk API,
  /// then links the completed upload to a message with the explicit video_note
  /// semantic kind. The video bytes never pass through the legacy Telware API.
  Future<Map<String, dynamic>> sendVideoNote({
    required int roomId,
    required String filePath,
    required String clientMessageId,
    String caption = '',
    int durationSeconds = 0,
    int replyToId = 0,
    String? thumbnailPath,
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    if (roomId <= 0 || filePath.trim().isEmpty) {
      throw const ZenoraApiException('A conversation and video file are required.', 422);
    }

    if (!RegExp(r'^[A-Za-z0-9._:-]{8,64}$').hasMatch(clientMessageId.trim())) {
      throw const ZenoraApiException('A stable Video Note operation ID is required.', 422);
    }

    final file = File(filePath);
    if (!await file.exists()) {
      throw const ZenoraApiException('The video note file no longer exists.', 404);
    }
    final fileSize = await file.length();
    if (fileSize <= 0) {
      throw const ZenoraApiException('The video note file is empty.', 422);
    }

    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }

    final random = math.Random.secure();
    final uploadToken = List<String>.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    var uploadSessionCreated = false;

    Options csrfFormOptions() => Options(
          headers: {'X-CSRF-Token': csrf},
          contentType: Headers.multipartFormDataContentType,
        );

    try {
      final fileName = file.uri.pathSegments.isNotEmpty
          ? file.uri.pathSegments.last
          : 'video-note.mp4';
      final normalizedName = fileName.isEmpty ? 'video-note.mp4' : fileName;
      final lowerName = normalizedName.toLowerCase();
      final fileType = lowerName.endsWith('.webm')
          ? 'video/webm'
          : lowerName.endsWith('.mov')
              ? 'video/quicktime'
              : 'video/mp4';

      final initResponse = await dio.post(
        'upload_chunk.php',
        data: FormData.fromMap(<String, dynamic>{
          'op': 'init',
          'token': uploadToken,
          'room_id': roomId,
          'file_name': normalizedName,
          'file_type': fileType,
          'file_size': fileSize,
          'media_kind': 'video_note',
        }),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final initPayload = _asStringMap(initResponse.data);
      if (initPayload['ok'] != true) {
        throw ZenoraApiException(
          (initPayload['error'] ?? 'VIDEO_NOTE_UPLOAD_INIT_FAILED').toString(),
          initResponse.statusCode ?? 502,
        );
      }
      uploadSessionCreated = true;

      final chunkSize =
          int.tryParse((initPayload['chunk_size'] ?? '').toString()) ?? 0;
      final chunkCount =
          int.tryParse((initPayload['chunk_count'] ?? '').toString()) ?? 0;
      if (chunkSize <= 0 || chunkCount <= 0 || chunkCount > 4096) {
        throw const ZenoraApiException('The server returned an invalid upload plan.', 502);
      }

      var uploadedBytes = 0;
      for (var index = 0; index < chunkCount; index++) {
        if (cancelToken?.isCancelled == true) {
          throw StateError('Video Note upload cancelled.');
        }
        final start = index * chunkSize;
        final chunkLength = math.min(chunkSize, fileSize - start).toInt();
        if (chunkLength <= 0) {
          throw const ZenoraApiException('The server returned an invalid upload chunk.', 502);
        }
        final multipartChunk = await MultipartFile.fromStream(
          () => file.openRead(start, start + chunkLength),
          chunkLength,
          filename: 'video-note-$index.part',
        );
        final chunkResponse = await dio.post(
          'upload_chunk.php',
          data: FormData.fromMap(<String, dynamic>{
            'op': 'chunk',
            'token': uploadToken,
            'chunk_index': index,
            'chunk': multipartChunk,
          }),
          options: csrfFormOptions(),
          cancelToken: cancelToken,
          onSendProgress: (sent, _) {
            final currentChunkBytes = math.min(sent, chunkLength).toInt();
            onUploadProgress?.call(
              (uploadedBytes + currentChunkBytes).clamp(0, fileSize).toInt(),
              fileSize,
            );
          },
        );
        final chunkPayload = _asStringMap(chunkResponse.data);
        if (chunkPayload['ok'] != true ||
            (int.tryParse((chunkPayload['chunk_index'] ?? '-1').toString()) ?? -1) != index) {
          throw ZenoraApiException(
            (chunkPayload['error'] ?? 'VIDEO_NOTE_UPLOAD_CHUNK_FAILED').toString(),
            chunkResponse.statusCode ?? 502,
          );
        }
        uploadedBytes += chunkLength;
        onUploadProgress?.call(uploadedBytes, fileSize);
      }

      final finishResponse = await dio.post(
        'upload_chunk.php',
        data: FormData.fromMap(<String, dynamic>{
          'op': 'finish',
          'token': uploadToken,
        }),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final finishPayload = _asStringMap(finishResponse.data);
      final uploadId =
          int.tryParse((finishPayload['upload_id'] ?? '').toString()) ?? 0;
      if (finishPayload['ok'] != true || uploadId <= 0) {
        throw ZenoraApiException(
          (finishPayload['error'] ?? 'VIDEO_NOTE_UPLOAD_FINISH_FAILED').toString(),
          finishResponse.statusCode ?? 502,
        );
      }

      final sendFields = <String, dynamic>{
        'room_id': roomId,
        'body': caption,
        'upload_id': uploadId,
        'client_message_id': clientMessageId.trim(),
        'media_kind': 'video_note',
        'media_duration': durationSeconds.clamp(0, 86400),
        'reply_to_id': replyToId,
      };
      final thumbnail = (thumbnailPath ?? '').trim();
      if (thumbnail.isNotEmpty) {
        final thumbnailFile = File(thumbnail);
        if (await thumbnailFile.exists() && await thumbnailFile.length() > 0) {
          sendFields['video_note_thumbnail'] =
              await MultipartFile.fromFile(thumbnail);
        }
      }

      final sendResponse = await dio.post(
        'message_send.php',
        data: FormData.fromMap(sendFields),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final sendPayload = _asStringMap(sendResponse.data);
      if (sendPayload['ok'] != true || sendPayload['message'] is! Map) {
        throw ZenoraApiException(
          (sendPayload['error'] ?? 'VIDEO_NOTE_SEND_FAILED').toString(),
          sendResponse.statusCode ?? 502,
        );
      }
      try {
        await dio.post(
          'upload_chunk.php',
          data: FormData.fromMap(<String, dynamic>{
            'op': 'consume',
            'token': uploadToken,
          }),
          options: csrfFormOptions(),
        );
      } catch (_) {
        // A successful message must not be reported as failed because staging
        // metadata cleanup could not be completed.
      }
      return sendPayload;
    } catch (error) {
      // The server only deletes a finished upload when it has no message
      // reference, so this is safe even if the send response was lost in flight.
      if (uploadSessionCreated) {
        try {
          await dio.post(
            'upload_chunk.php',
            data: FormData.fromMap(<String, dynamic>{
              'op': 'cancel',
              'token': uploadToken,
            }),
            options: csrfFormOptions(),
          );
        } catch (_) {
          // Preserve the original upload/send exception.
        }
      }
      rethrow;
    }
  }

  /// Uploads a voice recording in chunks and links it to an idempotent Zenora message.
  /// Reusing clientMessageId protects against duplicate sends after lost ACKs.
  Future<Map<String, dynamic>> sendVoiceMessage({
    required int roomId,
    required String filePath,
    required String clientMessageId,
    String caption = '',
    int durationSeconds = 0,
    int replyToId = 0,
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    if (roomId <= 0 || filePath.trim().isEmpty) {
      throw const ZenoraApiException('A conversation and voice recording are required.', 422);
    }

    if (!RegExp(r'^[A-Za-z0-9._:-]{8,64}$').hasMatch(clientMessageId.trim())) {
      throw const ZenoraApiException('A stable voice message operation ID is required.', 422);
    }

    final file = File(filePath);
    if (!await file.exists()) {
      throw const ZenoraApiException('The voice message file no longer exists.', 404);
    }
    final fileSize = await file.length();
    if (fileSize <= 0) {
      throw const ZenoraApiException('The voice message file is empty.', 422);
    }

    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }

    final random = math.Random.secure();
    final uploadToken = List<String>.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    var uploadSessionCreated = false;

    Options csrfFormOptions() => Options(
          headers: {'X-CSRF-Token': csrf},
          contentType: Headers.multipartFormDataContentType,
        );

    try {
      final fileName = file.uri.pathSegments.isNotEmpty
          ? file.uri.pathSegments.last
          : 'voice-message.mp4';
      final normalizedName = fileName.isEmpty ? 'voice-message.mp4' : fileName;
      final lowerName = normalizedName.toLowerCase();
      final fileType = lowerName.endsWith('.webm')
          ? 'audio/webm'
          : lowerName.endsWith('.ogg') || lowerName.endsWith('.opus')
              ? 'audio/ogg'
              : lowerName.endsWith('.mp3')
                  ? 'audio/mpeg'
                  : lowerName.endsWith('.wav')
                      ? 'audio/wav'
                      : lowerName.endsWith('.aac')
                          ? 'audio/aac'
                          : 'audio/mp4';

      final initResponse = await dio.post(
        'upload_chunk.php',
        data: FormData.fromMap(<String, dynamic>{
          'op': 'init',
          'token': uploadToken,
          'room_id': roomId,
          'file_name': normalizedName,
          'file_type': fileType,
          'file_size': fileSize,
          'media_kind': 'voice',
        }),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final initPayload = _asStringMap(initResponse.data);
      if (initPayload['ok'] != true) {
        throw ZenoraApiException(
          (initPayload['error'] ?? 'VOICE_UPLOAD_INIT_FAILED').toString(),
          initResponse.statusCode ?? 502,
        );
      }
      uploadSessionCreated = true;

      final chunkSize =
          int.tryParse((initPayload['chunk_size'] ?? '').toString()) ?? 0;
      final chunkCount =
          int.tryParse((initPayload['chunk_count'] ?? '').toString()) ?? 0;
      if (chunkSize <= 0 || chunkCount <= 0 || chunkCount > 4096) {
        throw const ZenoraApiException('The server returned an invalid upload plan.', 502);
      }

      var uploadedBytes = 0;
      for (var index = 0; index < chunkCount; index++) {
        if (cancelToken?.isCancelled == true) {
          throw StateError('voice message upload cancelled.');
        }
        final start = index * chunkSize;
        final chunkLength = math.min(chunkSize, fileSize - start).toInt();
        if (chunkLength <= 0) {
          throw const ZenoraApiException('The server returned an invalid upload chunk.', 502);
        }
        final multipartChunk = await MultipartFile.fromStream(
          () => file.openRead(start, start + chunkLength),
          chunkLength,
          filename: 'voice-message-$index.part',
        );
        final chunkResponse = await dio.post(
          'upload_chunk.php',
          data: FormData.fromMap(<String, dynamic>{
            'op': 'chunk',
            'token': uploadToken,
            'chunk_index': index,
            'chunk': multipartChunk,
          }),
          options: csrfFormOptions(),
          cancelToken: cancelToken,
          onSendProgress: (sent, _) {
            final currentChunkBytes = math.min(sent, chunkLength).toInt();
            onUploadProgress?.call(
              (uploadedBytes + currentChunkBytes).clamp(0, fileSize).toInt(),
              fileSize,
            );
          },
        );
        final chunkPayload = _asStringMap(chunkResponse.data);
        if (chunkPayload['ok'] != true ||
            (int.tryParse((chunkPayload['chunk_index'] ?? '-1').toString()) ?? -1) != index) {
          throw ZenoraApiException(
            (chunkPayload['error'] ?? 'VOICE_UPLOAD_CHUNK_FAILED').toString(),
            chunkResponse.statusCode ?? 502,
          );
        }
        uploadedBytes += chunkLength;
        onUploadProgress?.call(uploadedBytes, fileSize);
      }

      final finishResponse = await dio.post(
        'upload_chunk.php',
        data: FormData.fromMap(<String, dynamic>{
          'op': 'finish',
          'token': uploadToken,
        }),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final finishPayload = _asStringMap(finishResponse.data);
      final uploadId =
          int.tryParse((finishPayload['upload_id'] ?? '').toString()) ?? 0;
      if (finishPayload['ok'] != true || uploadId <= 0) {
        throw ZenoraApiException(
          (finishPayload['error'] ?? 'VOICE_UPLOAD_FINISH_FAILED').toString(),
          finishResponse.statusCode ?? 502,
        );
      }

      final sendFields = <String, dynamic>{
        'room_id': roomId,
        'body': caption,
        'upload_id': uploadId,
        'client_message_id': clientMessageId.trim(),
        'media_kind': 'voice',
        'voice_message': '1',
        'media_duration': durationSeconds.clamp(0, 86400),
        'reply_to_id': replyToId,
      };

      final sendResponse = await dio.post(
        'message_send.php',
        data: FormData.fromMap(sendFields),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final sendPayload = _asStringMap(sendResponse.data);
      if (sendPayload['ok'] != true || sendPayload['message'] is! Map) {
        throw ZenoraApiException(
          (sendPayload['error'] ?? 'VOICE_SEND_FAILED').toString(),
          sendResponse.statusCode ?? 502,
        );
      }
      try {
        // On idempotent replay, cancel deletes the newly uploaded orphan but
        // preserves any upload already linked to the persisted message.
        await dio.post(
          'upload_chunk.php',
          data: FormData.fromMap(<String, dynamic>{
            'op': 'cancel',
            'token': uploadToken,
          }),
          options: csrfFormOptions(),
        );
      } catch (_) {
        // A successful send must not be reported as failed because cleanup
        // could not be completed.
      }
      return sendPayload;
    } catch (error) {
      // The server only deletes a finished upload when it has no message
      // reference, so this is safe even if the send response was lost in flight.
      if (uploadSessionCreated) {
        try {
          await dio.post(
            'upload_chunk.php',
            data: FormData.fromMap(<String, dynamic>{
              'op': 'cancel',
              'token': uploadToken,
            }),
            options: csrfFormOptions(),
          );
        } catch (_) {
          // Preserve the original upload/send exception.
        }
      }
      rethrow;
    }
  }

  /// Legacy text-only history helper retained for callers that explicitly need it.
  Future<Map<String, dynamic>> fetchTextMessages({
    required int roomId,
    int limit = 50,
    int? beforeMessageId,
    int? afterMessageId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    if (beforeMessageId != null && afterMessageId != null) {
      throw const ZenoraApiException('Only one history cursor can be used at a time.', 422);
    }

    final response = await dio.get(
      'messages_fetch.php',
      queryParameters: <String, dynamic>{
        'format': 'basic_text',
        'room_id': roomId,
        'limit': limit.clamp(1, 50).toInt(),
        if (beforeMessageId != null) 'before_message_id': beforeMessageId,
        if (afterMessageId != null) 'after_id': afterMessageId,
      },
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['messages'] is! List) {
      final error = (payload['error'] ?? 'TEXT_HISTORY_FETCH_FAILED').toString();
      throw ZenoraApiException(error, response.statusCode ?? 502);
    }
    return payload;
  }

  /// Sends text using the same PHP cookie session and CSRF contract as login.
  Future<Map<String, dynamic>> sendTextMessage({
    required int roomId,
    required String text,
    required String clientMessageId,
    int replyToId = 0,
  }) async {
    if (roomId <= 0 || text.trim().isEmpty) {
      throw const ZenoraApiException('A conversation and non-empty message are required.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException('Your ZenoraChat session needs to be refreshed. Please sign in again.', 401);
    }

    final response = await dio.post(
      'message_send.php',
      data: FormData.fromMap(<String, dynamic>{
        'room_id': roomId,
        'body': text,
        'client_message_id': clientMessageId,
        'reply_to_id': replyToId,
      }),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['message'] is! Map) {
      final error = (payload['error'] ?? 'MESSAGE_SEND_FAILED').toString();
      throw ZenoraApiException(error, response.statusCode ?? 502);
    }
    return payload;
  }

  /// Edits an existing plain-text ZenoraChat message using optimistic-concurrency
  /// and idempotency tokens. The operation ID is retained in the local message
  /// until the server acknowledges the edit.
  Future<Map<String, dynamic>> editTextMessage({
    required int roomId,
    required int messageId,
    required String text,
    required int expectedEditVersion,
    required String operationId,
  }) async {
    if (roomId <= 0 ||
        messageId <= 0 ||
        expectedEditVersion <= 0 ||
        text.trim().isEmpty ||
        operationId.trim().isEmpty) {
      throw const ZenoraApiException(
        'A valid message, version and non-empty body are required.',
        422,
      );
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }

    final response = await dio.post(
      'message_edit.php',
      data: FormData.fromMap(<String, dynamic>{
        'id': messageId,
        'room_id': roomId,
        'body': text,
        'expected_edit_version': expectedEditVersion,
        'operation_id': operationId,
      }),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['message'] is! Map) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_EDIT_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Advances this user's read cursor in the specified conversation.
  Future<Map<String, dynamic>> markRoomRead({
    required int roomId,
    required int lastReadId,
  }) async {
    if (roomId <= 0 || lastReadId < 0) {
      throw const ZenoraApiException('Invalid read cursor.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException('Your ZenoraChat session needs to be refreshed. Please sign in again.', 401);
    }
    final response = await dio.post(
      'room_read.php',
      data: FormData.fromMap({'room_id': roomId, 'last_read_id': lastReadId}),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_READ_UPDATE_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// rooms.php is the canonical snapshot endpoint for DMs, groups, channels
  /// and Saved Messages. It also includes the authenticated user profile.
  Future<Map<String, dynamic>> fetchRooms() async {
    await _ensureCookiesLoaded();
    final response = await dio.get('rooms.php');
    final payload = _asStringMap(response.data);

    // require_login() redirects unauthenticated API requests to the web login
    // page. Treat HTML/non-JSON as an expired session, not as an empty list.
    if (payload.isEmpty || payload['ok'] != true) {
      throw ZenoraApiException(
        'Your ZenoraChat session has expired. Please sign in again.',
        401,
      );
    }
    return payload;
  }

  /// Revokes the authenticated PHP session on the Zenora server.
  /// The current session ID is resolved from the server, never inferred from
  /// the PHPSESSID cookie (which is a different identifier).
  /// Revokes every other active Zenora session for the signed-in account.
  Future<void> revokeOtherSessions() async {
    var csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      final csrfResponse = await dio.get('csrf_token.php');
      final csrfPayload = _asStringMap(csrfResponse.data);
      csrf = (csrfPayload['csrf'] ?? '').toString();
      if (csrfPayload['ok'] != true || csrf.isEmpty) {
        throw ZenoraApiException(
          (csrfPayload['error'] ?? 'CSRF_TOKEN_UNAVAILABLE').toString(),
          csrfResponse.statusCode ?? 401,
        );
      }
      await _saveCsrf(csrf);
    }

    final response = await dio.post(
      'active_sessions_revoke_others.php',
      data: FormData.fromMap(<String, dynamic>{}),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'OTHER_SESSIONS_REVOKE_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
  }

  Future<void> revokeCurrentSession() async {
    var csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      final csrfResponse = await dio.get('csrf_token.php');
      final csrfPayload = _asStringMap(csrfResponse.data);
      csrf = (csrfPayload['csrf'] ?? '').toString();
      if (csrfPayload['ok'] != true || csrf.isEmpty) {
        throw ZenoraApiException(
          (csrfPayload['error'] ?? 'CSRF_TOKEN_UNAVAILABLE').toString(),
          csrfResponse.statusCode ?? 401,
        );
      }
      await _saveCsrf(csrf);
    }

    final sessionsResponse = await dio.get('active_sessions_list.php');
    final sessionsPayload = _asStringMap(sessionsResponse.data);
    if (sessionsPayload['ok'] != true) {
      throw ZenoraApiException(
        (sessionsPayload['error'] ?? 'ACTIVE_SESSIONS_LIST_FAILED').toString(),
        sessionsResponse.statusCode ?? 502,
      );
    }

    final sessionId = int.tryParse(
          (sessionsPayload['current_session_id'] ?? '').toString(),
        ) ??
        0;
    if (sessionId <= 0) {
      throw const ZenoraApiException('CURRENT_SESSION_NOT_FOUND', 401);
    }

    final revokeResponse = await dio.post(
      'active_session_revoke.php',
      data: FormData.fromMap({'session_id': sessionId}),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final revokePayload = _asStringMap(revokeResponse.data);
    if (revokePayload['ok'] != true ||
        revokePayload['current_revoked'] != true) {
      throw ZenoraApiException(
        (revokePayload['error'] ?? 'SESSION_REVOKE_FAILED').toString(),
        revokeResponse.statusCode ?? 502,
      );
    }
  }

  Future<void> clearSession() async {
    _cookies = <String, String>{};
    _cookiesLoaded = true;
    // Unit tests and early startup paths may run before Hive is opened.
    if (Hive.isBoxOpen('zenora-session')) {
      await _sessionBox.delete('cookies');
      await _sessionBox.delete('csrf');
    }
  }

  static Map<String, dynamic> _asStringMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map(
        (key, item) => MapEntry(key.toString(), item),
      );
    }
    return <String, dynamic>{};
  }
}

class ZenoraApiException implements Exception {
  const ZenoraApiException(this.message, [this.statusCode]);

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class _ZenoraCookieInterceptor extends Interceptor {
  _ZenoraCookieInterceptor(this.owner);

  final ZenoraApiClient owner;

  @override
  void onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    await owner._ensureCookiesLoaded();
    final cookie = owner._cookieHeader();
    if (cookie.isNotEmpty) options.headers['Cookie'] = cookie;
    handler.next(options);
  }

  @override
  void onResponse(
    Response response,
    ResponseInterceptorHandler handler,
  ) async {
    await owner._captureCookies(response.headers.map['set-cookie'] ?? const []);
    handler.next(response);
  }

  @override
  void onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final response = err.response;
    if (response != null) {
      await owner._captureCookies(
        response.headers.map['set-cookie'] ?? const [],
      );
    }
    handler.next(err);
  }
}
).hasMatch(extension)) {
      extension = '.audio';
    }
    final documents = await getApplicationDocumentsDirectory();
    final cacheDirectory = Directory(documents.path + '/zenora-voice-cache');
    await cacheDirectory.create(recursive: true);
    return cacheDirectory.path + '/' + safeKey + extension;
  }

  /// Downloads protected media to app storage. A cacheKey makes the final path
  /// stable across chat rebuilds and application restarts.
  Future<String> downloadProtectedMedia({
    required String url,
    String? fileName,
    String? cacheKey,
    CancelToken? cancelToken,
    void Function(int received, int total)? onReceiveProgress,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      throw const ZenoraApiException('Invalid media download URL.', 400);
    }

    if (cacheKey != null && cacheKey.trim().isNotEmpty) {
      final savePath = await _protectedMediaCachePath(
        url: url,
        cacheKey: cacheKey,
        fileName: fileName,
      );
      final destination = File(savePath);
      if (await destination.exists() && await destination.length() > 0) {
        return savePath;
      }

      final temporaryPath = savePath + '.part';
      try {
        await downloadProtectedFile(
          url: url,
          savePath: temporaryPath,
          cancelToken: cancelToken,
          onReceiveProgress: onReceiveProgress,
        );
        final temporaryFile = File(temporaryPath);
        if (!await temporaryFile.exists() || await temporaryFile.length() <= 0) {
          throw const ZenoraApiException('The downloaded media file is empty.', 502);
        }
        if (await destination.exists()) await destination.delete();
        await temporaryFile.rename(savePath);
        return savePath;
      } catch (_) {
        final partial = File(temporaryPath);
        if (await partial.exists()) {
          try { await partial.delete(); } catch (_) {}
        }
        rethrow;
      }
    }

    // Backward-compatible random cache path for existing non-voice callers.
    final documents = await getApplicationDocumentsDirectory();
    final cacheDirectory = Directory(documents.path + '/zenora-voice-cache');
    await cacheDirectory.create(recursive: true);
    final rawName = (fileName ?? '').trim().isNotEmpty
        ? fileName!.trim()
        : (uri.queryParameters['path'] ?? '').split('/').last;
    var safeName = rawName.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    if (safeName.isEmpty || safeName == '.' || safeName == '..') {
      safeName = 'voice-message.m4a';
    }
    final dot = safeName.lastIndexOf('.');
    final stem = dot > 0 ? safeName.substring(0, dot) : safeName;
    final extension = dot > 0 ? safeName.substring(dot) : '.audio';
    final nonce = List<String>.generate(
      6,
      (_) => math.Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final savePath = cacheDirectory.path + '/' + stem + '_' + nonce + extension;
    await downloadProtectedFile(
      url: url,
      savePath: savePath,
      cancelToken: cancelToken,
      onReceiveProgress: onReceiveProgress,
    );
    final downloaded = File(savePath);
    if (!await downloaded.exists() || await downloaded.length() <= 0) {
      throw const ZenoraApiException('The downloaded media file is empty.', 502);
    }
    return savePath;
  }

  /// Fetches a bounded full-message page, including media metadata.
  /// The API accepts cursor for older pages and after_id for live updates.
  Future<Map<String, dynamic>> fetchMessages({
    required int roomId,
    int limit = 80,
    int? beforeMessageId,
    int? afterMessageId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    if (beforeMessageId != null && afterMessageId != null) {
      throw const ZenoraApiException('Only one history cursor can be used at a time.', 422);
    }

    final response = await dio.get(
      'messages_fetch.php',
      queryParameters: <String, dynamic>{
        'room_id': roomId,
        'direction': 'older',
        'limit': limit.clamp(1, 200).toInt(),
        if (beforeMessageId != null) 'cursor': beforeMessageId,
        if (afterMessageId != null) 'after_id': afterMessageId,
      },
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['messages'] is! List) {
      final error = (payload['error'] ?? 'MESSAGE_HISTORY_FETCH_FAILED').toString();
      throw ZenoraApiException(error, response.statusCode ?? 502);
    }
    return payload;
  }


  /// Uploads a circular video note through Zenora's authenticated chunk API,
  /// then links the completed upload to a message with the explicit video_note
  /// semantic kind. The video bytes never pass through the legacy Telware API.
  Future<Map<String, dynamic>> sendVideoNote({
    required int roomId,
    required String filePath,
    required String clientMessageId,
    String caption = '',
    int durationSeconds = 0,
    int replyToId = 0,
    String? thumbnailPath,
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    if (roomId <= 0 || filePath.trim().isEmpty) {
      throw const ZenoraApiException('A conversation and video file are required.', 422);
    }

    if (!RegExp(r'^[A-Za-z0-9._:-]{8,64}$').hasMatch(clientMessageId.trim())) {
      throw const ZenoraApiException('A stable Video Note operation ID is required.', 422);
    }

    final file = File(filePath);
    if (!await file.exists()) {
      throw const ZenoraApiException('The video note file no longer exists.', 404);
    }
    final fileSize = await file.length();
    if (fileSize <= 0) {
      throw const ZenoraApiException('The video note file is empty.', 422);
    }

    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }

    final random = math.Random.secure();
    final uploadToken = List<String>.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    var uploadSessionCreated = false;

    Options csrfFormOptions() => Options(
          headers: {'X-CSRF-Token': csrf},
          contentType: Headers.multipartFormDataContentType,
        );

    try {
      final fileName = file.uri.pathSegments.isNotEmpty
          ? file.uri.pathSegments.last
          : 'video-note.mp4';
      final normalizedName = fileName.isEmpty ? 'video-note.mp4' : fileName;
      final lowerName = normalizedName.toLowerCase();
      final fileType = lowerName.endsWith('.webm')
          ? 'video/webm'
          : lowerName.endsWith('.mov')
              ? 'video/quicktime'
              : 'video/mp4';

      final initResponse = await dio.post(
        'upload_chunk.php',
        data: FormData.fromMap(<String, dynamic>{
          'op': 'init',
          'token': uploadToken,
          'room_id': roomId,
          'file_name': normalizedName,
          'file_type': fileType,
          'file_size': fileSize,
          'media_kind': 'video_note',
        }),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final initPayload = _asStringMap(initResponse.data);
      if (initPayload['ok'] != true) {
        throw ZenoraApiException(
          (initPayload['error'] ?? 'VIDEO_NOTE_UPLOAD_INIT_FAILED').toString(),
          initResponse.statusCode ?? 502,
        );
      }
      uploadSessionCreated = true;

      final chunkSize =
          int.tryParse((initPayload['chunk_size'] ?? '').toString()) ?? 0;
      final chunkCount =
          int.tryParse((initPayload['chunk_count'] ?? '').toString()) ?? 0;
      if (chunkSize <= 0 || chunkCount <= 0 || chunkCount > 4096) {
        throw const ZenoraApiException('The server returned an invalid upload plan.', 502);
      }

      var uploadedBytes = 0;
      for (var index = 0; index < chunkCount; index++) {
        if (cancelToken?.isCancelled == true) {
          throw StateError('Video Note upload cancelled.');
        }
        final start = index * chunkSize;
        final chunkLength = math.min(chunkSize, fileSize - start).toInt();
        if (chunkLength <= 0) {
          throw const ZenoraApiException('The server returned an invalid upload chunk.', 502);
        }
        final multipartChunk = await MultipartFile.fromStream(
          () => file.openRead(start, start + chunkLength),
          chunkLength,
          filename: 'video-note-$index.part',
        );
        final chunkResponse = await dio.post(
          'upload_chunk.php',
          data: FormData.fromMap(<String, dynamic>{
            'op': 'chunk',
            'token': uploadToken,
            'chunk_index': index,
            'chunk': multipartChunk,
          }),
          options: csrfFormOptions(),
          cancelToken: cancelToken,
          onSendProgress: (sent, _) {
            final currentChunkBytes = math.min(sent, chunkLength).toInt();
            onUploadProgress?.call(
              (uploadedBytes + currentChunkBytes).clamp(0, fileSize).toInt(),
              fileSize,
            );
          },
        );
        final chunkPayload = _asStringMap(chunkResponse.data);
        if (chunkPayload['ok'] != true ||
            (int.tryParse((chunkPayload['chunk_index'] ?? '-1').toString()) ?? -1) != index) {
          throw ZenoraApiException(
            (chunkPayload['error'] ?? 'VIDEO_NOTE_UPLOAD_CHUNK_FAILED').toString(),
            chunkResponse.statusCode ?? 502,
          );
        }
        uploadedBytes += chunkLength;
        onUploadProgress?.call(uploadedBytes, fileSize);
      }

      final finishResponse = await dio.post(
        'upload_chunk.php',
        data: FormData.fromMap(<String, dynamic>{
          'op': 'finish',
          'token': uploadToken,
        }),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final finishPayload = _asStringMap(finishResponse.data);
      final uploadId =
          int.tryParse((finishPayload['upload_id'] ?? '').toString()) ?? 0;
      if (finishPayload['ok'] != true || uploadId <= 0) {
        throw ZenoraApiException(
          (finishPayload['error'] ?? 'VIDEO_NOTE_UPLOAD_FINISH_FAILED').toString(),
          finishResponse.statusCode ?? 502,
        );
      }

      final sendFields = <String, dynamic>{
        'room_id': roomId,
        'body': caption,
        'upload_id': uploadId,
        'client_message_id': clientMessageId.trim(),
        'media_kind': 'video_note',
        'media_duration': durationSeconds.clamp(0, 86400),
        'reply_to_id': replyToId,
      };
      final thumbnail = (thumbnailPath ?? '').trim();
      if (thumbnail.isNotEmpty) {
        final thumbnailFile = File(thumbnail);
        if (await thumbnailFile.exists() && await thumbnailFile.length() > 0) {
          sendFields['video_note_thumbnail'] =
              await MultipartFile.fromFile(thumbnail);
        }
      }

      final sendResponse = await dio.post(
        'message_send.php',
        data: FormData.fromMap(sendFields),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final sendPayload = _asStringMap(sendResponse.data);
      if (sendPayload['ok'] != true || sendPayload['message'] is! Map) {
        throw ZenoraApiException(
          (sendPayload['error'] ?? 'VIDEO_NOTE_SEND_FAILED').toString(),
          sendResponse.statusCode ?? 502,
        );
      }
      try {
        await dio.post(
          'upload_chunk.php',
          data: FormData.fromMap(<String, dynamic>{
            'op': 'consume',
            'token': uploadToken,
          }),
          options: csrfFormOptions(),
        );
      } catch (_) {
        // A successful message must not be reported as failed because staging
        // metadata cleanup could not be completed.
      }
      return sendPayload;
    } catch (error) {
      // The server only deletes a finished upload when it has no message
      // reference, so this is safe even if the send response was lost in flight.
      if (uploadSessionCreated) {
        try {
          await dio.post(
            'upload_chunk.php',
            data: FormData.fromMap(<String, dynamic>{
              'op': 'cancel',
              'token': uploadToken,
            }),
            options: csrfFormOptions(),
          );
        } catch (_) {
          // Preserve the original upload/send exception.
        }
      }
      rethrow;
    }
  }

  /// Uploads a voice recording in chunks and links it to an idempotent Zenora message.
  /// Reusing clientMessageId protects against duplicate sends after lost ACKs.
  Future<Map<String, dynamic>> sendVoiceMessage({
    required int roomId,
    required String filePath,
    required String clientMessageId,
    String caption = '',
    int durationSeconds = 0,
    int replyToId = 0,
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    if (roomId <= 0 || filePath.trim().isEmpty) {
      throw const ZenoraApiException('A conversation and voice recording are required.', 422);
    }

    if (!RegExp(r'^[A-Za-z0-9._:-]{8,64}$').hasMatch(clientMessageId.trim())) {
      throw const ZenoraApiException('A stable voice message operation ID is required.', 422);
    }

    final file = File(filePath);
    if (!await file.exists()) {
      throw const ZenoraApiException('The voice message file no longer exists.', 404);
    }
    final fileSize = await file.length();
    if (fileSize <= 0) {
      throw const ZenoraApiException('The voice message file is empty.', 422);
    }

    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }

    final random = math.Random.secure();
    final uploadToken = List<String>.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    var uploadSessionCreated = false;

    Options csrfFormOptions() => Options(
          headers: {'X-CSRF-Token': csrf},
          contentType: Headers.multipartFormDataContentType,
        );

    try {
      final fileName = file.uri.pathSegments.isNotEmpty
          ? file.uri.pathSegments.last
          : 'voice-message.mp4';
      final normalizedName = fileName.isEmpty ? 'voice-message.mp4' : fileName;
      final lowerName = normalizedName.toLowerCase();
      final fileType = lowerName.endsWith('.webm')
          ? 'audio/webm'
          : lowerName.endsWith('.ogg') || lowerName.endsWith('.opus')
              ? 'audio/ogg'
              : lowerName.endsWith('.mp3')
                  ? 'audio/mpeg'
                  : lowerName.endsWith('.wav')
                      ? 'audio/wav'
                      : lowerName.endsWith('.aac')
                          ? 'audio/aac'
                          : 'audio/mp4';

      final initResponse = await dio.post(
        'upload_chunk.php',
        data: FormData.fromMap(<String, dynamic>{
          'op': 'init',
          'token': uploadToken,
          'room_id': roomId,
          'file_name': normalizedName,
          'file_type': fileType,
          'file_size': fileSize,
          'media_kind': 'voice',
        }),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final initPayload = _asStringMap(initResponse.data);
      if (initPayload['ok'] != true) {
        throw ZenoraApiException(
          (initPayload['error'] ?? 'VOICE_UPLOAD_INIT_FAILED').toString(),
          initResponse.statusCode ?? 502,
        );
      }
      uploadSessionCreated = true;

      final chunkSize =
          int.tryParse((initPayload['chunk_size'] ?? '').toString()) ?? 0;
      final chunkCount =
          int.tryParse((initPayload['chunk_count'] ?? '').toString()) ?? 0;
      if (chunkSize <= 0 || chunkCount <= 0 || chunkCount > 4096) {
        throw const ZenoraApiException('The server returned an invalid upload plan.', 502);
      }

      var uploadedBytes = 0;
      for (var index = 0; index < chunkCount; index++) {
        if (cancelToken?.isCancelled == true) {
          throw StateError('voice message upload cancelled.');
        }
        final start = index * chunkSize;
        final chunkLength = math.min(chunkSize, fileSize - start).toInt();
        if (chunkLength <= 0) {
          throw const ZenoraApiException('The server returned an invalid upload chunk.', 502);
        }
        final multipartChunk = await MultipartFile.fromStream(
          () => file.openRead(start, start + chunkLength),
          chunkLength,
          filename: 'voice-message-$index.part',
        );
        final chunkResponse = await dio.post(
          'upload_chunk.php',
          data: FormData.fromMap(<String, dynamic>{
            'op': 'chunk',
            'token': uploadToken,
            'chunk_index': index,
            'chunk': multipartChunk,
          }),
          options: csrfFormOptions(),
          cancelToken: cancelToken,
          onSendProgress: (sent, _) {
            final currentChunkBytes = math.min(sent, chunkLength).toInt();
            onUploadProgress?.call(
              (uploadedBytes + currentChunkBytes).clamp(0, fileSize).toInt(),
              fileSize,
            );
          },
        );
        final chunkPayload = _asStringMap(chunkResponse.data);
        if (chunkPayload['ok'] != true ||
            (int.tryParse((chunkPayload['chunk_index'] ?? '-1').toString()) ?? -1) != index) {
          throw ZenoraApiException(
            (chunkPayload['error'] ?? 'VOICE_UPLOAD_CHUNK_FAILED').toString(),
            chunkResponse.statusCode ?? 502,
          );
        }
        uploadedBytes += chunkLength;
        onUploadProgress?.call(uploadedBytes, fileSize);
      }

      final finishResponse = await dio.post(
        'upload_chunk.php',
        data: FormData.fromMap(<String, dynamic>{
          'op': 'finish',
          'token': uploadToken,
        }),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final finishPayload = _asStringMap(finishResponse.data);
      final uploadId =
          int.tryParse((finishPayload['upload_id'] ?? '').toString()) ?? 0;
      if (finishPayload['ok'] != true || uploadId <= 0) {
        throw ZenoraApiException(
          (finishPayload['error'] ?? 'VOICE_UPLOAD_FINISH_FAILED').toString(),
          finishResponse.statusCode ?? 502,
        );
      }

      final sendFields = <String, dynamic>{
        'room_id': roomId,
        'body': caption,
        'upload_id': uploadId,
        'client_message_id': clientMessageId.trim(),
        'media_kind': 'voice',
        'voice_message': '1',
        'media_duration': durationSeconds.clamp(0, 86400),
        'reply_to_id': replyToId,
      };

      final sendResponse = await dio.post(
        'message_send.php',
        data: FormData.fromMap(sendFields),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final sendPayload = _asStringMap(sendResponse.data);
      if (sendPayload['ok'] != true || sendPayload['message'] is! Map) {
        throw ZenoraApiException(
          (sendPayload['error'] ?? 'VOICE_SEND_FAILED').toString(),
          sendResponse.statusCode ?? 502,
        );
      }
      try {
        // On idempotent replay, cancel deletes the newly uploaded orphan but
        // preserves any upload already linked to the persisted message.
        await dio.post(
          'upload_chunk.php',
          data: FormData.fromMap(<String, dynamic>{
            'op': 'cancel',
            'token': uploadToken,
          }),
          options: csrfFormOptions(),
        );
      } catch (_) {
        // A successful send must not be reported as failed because cleanup
        // could not be completed.
      }
      return sendPayload;
    } catch (error) {
      // The server only deletes a finished upload when it has no message
      // reference, so this is safe even if the send response was lost in flight.
      if (uploadSessionCreated) {
        try {
          await dio.post(
            'upload_chunk.php',
            data: FormData.fromMap(<String, dynamic>{
              'op': 'cancel',
              'token': uploadToken,
            }),
            options: csrfFormOptions(),
          );
        } catch (_) {
          // Preserve the original upload/send exception.
        }
      }
      rethrow;
    }
  }

  /// Legacy text-only history helper retained for callers that explicitly need it.
  Future<Map<String, dynamic>> fetchTextMessages({
    required int roomId,
    int limit = 50,
    int? beforeMessageId,
    int? afterMessageId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    if (beforeMessageId != null && afterMessageId != null) {
      throw const ZenoraApiException('Only one history cursor can be used at a time.', 422);
    }

    final response = await dio.get(
      'messages_fetch.php',
      queryParameters: <String, dynamic>{
        'format': 'basic_text',
        'room_id': roomId,
        'limit': limit.clamp(1, 50).toInt(),
        if (beforeMessageId != null) 'before_message_id': beforeMessageId,
        if (afterMessageId != null) 'after_id': afterMessageId,
      },
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['messages'] is! List) {
      final error = (payload['error'] ?? 'TEXT_HISTORY_FETCH_FAILED').toString();
      throw ZenoraApiException(error, response.statusCode ?? 502);
    }
    return payload;
  }

  /// Sends text using the same PHP cookie session and CSRF contract as login.
  Future<Map<String, dynamic>> sendTextMessage({
    required int roomId,
    required String text,
    required String clientMessageId,
    int replyToId = 0,
  }) async {
    if (roomId <= 0 || text.trim().isEmpty) {
      throw const ZenoraApiException('A conversation and non-empty message are required.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException('Your ZenoraChat session needs to be refreshed. Please sign in again.', 401);
    }

    final response = await dio.post(
      'message_send.php',
      data: FormData.fromMap(<String, dynamic>{
        'room_id': roomId,
        'body': text,
        'client_message_id': clientMessageId,
        'reply_to_id': replyToId,
      }),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['message'] is! Map) {
      final error = (payload['error'] ?? 'MESSAGE_SEND_FAILED').toString();
      throw ZenoraApiException(error, response.statusCode ?? 502);
    }
    return payload;
  }

  /// Edits an existing plain-text ZenoraChat message using optimistic-concurrency
  /// and idempotency tokens. The operation ID is retained in the local message
  /// until the server acknowledges the edit.
  Future<Map<String, dynamic>> editTextMessage({
    required int roomId,
    required int messageId,
    required String text,
    required int expectedEditVersion,
    required String operationId,
  }) async {
    if (roomId <= 0 ||
        messageId <= 0 ||
        expectedEditVersion <= 0 ||
        text.trim().isEmpty ||
        operationId.trim().isEmpty) {
      throw const ZenoraApiException(
        'A valid message, version and non-empty body are required.',
        422,
      );
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }

    final response = await dio.post(
      'message_edit.php',
      data: FormData.fromMap(<String, dynamic>{
        'id': messageId,
        'room_id': roomId,
        'body': text,
        'expected_edit_version': expectedEditVersion,
        'operation_id': operationId,
      }),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['message'] is! Map) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_EDIT_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Advances this user's read cursor in the specified conversation.
  Future<Map<String, dynamic>> markRoomRead({
    required int roomId,
    required int lastReadId,
  }) async {
    if (roomId <= 0 || lastReadId < 0) {
      throw const ZenoraApiException('Invalid read cursor.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException('Your ZenoraChat session needs to be refreshed. Please sign in again.', 401);
    }
    final response = await dio.post(
      'room_read.php',
      data: FormData.fromMap({'room_id': roomId, 'last_read_id': lastReadId}),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_READ_UPDATE_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// rooms.php is the canonical snapshot endpoint for DMs, groups, channels
  /// and Saved Messages. It also includes the authenticated user profile.
  Future<Map<String, dynamic>> fetchRooms() async {
    await _ensureCookiesLoaded();
    final response = await dio.get('rooms.php');
    final payload = _asStringMap(response.data);

    // require_login() redirects unauthenticated API requests to the web login
    // page. Treat HTML/non-JSON as an expired session, not as an empty list.
    if (payload.isEmpty || payload['ok'] != true) {
      throw ZenoraApiException(
        'Your ZenoraChat session has expired. Please sign in again.',
        401,
      );
    }
    return payload;
  }

  /// Revokes the authenticated PHP session on the Zenora server.
  /// The current session ID is resolved from the server, never inferred from
  /// the PHPSESSID cookie (which is a different identifier).
  /// Revokes every other active Zenora session for the signed-in account.
  Future<void> revokeOtherSessions() async {
    var csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      final csrfResponse = await dio.get('csrf_token.php');
      final csrfPayload = _asStringMap(csrfResponse.data);
      csrf = (csrfPayload['csrf'] ?? '').toString();
      if (csrfPayload['ok'] != true || csrf.isEmpty) {
        throw ZenoraApiException(
          (csrfPayload['error'] ?? 'CSRF_TOKEN_UNAVAILABLE').toString(),
          csrfResponse.statusCode ?? 401,
        );
      }
      await _saveCsrf(csrf);
    }

    final response = await dio.post(
      'active_sessions_revoke_others.php',
      data: FormData.fromMap(<String, dynamic>{}),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'OTHER_SESSIONS_REVOKE_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
  }

  Future<void> revokeCurrentSession() async {
    var csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      final csrfResponse = await dio.get('csrf_token.php');
      final csrfPayload = _asStringMap(csrfResponse.data);
      csrf = (csrfPayload['csrf'] ?? '').toString();
      if (csrfPayload['ok'] != true || csrf.isEmpty) {
        throw ZenoraApiException(
          (csrfPayload['error'] ?? 'CSRF_TOKEN_UNAVAILABLE').toString(),
          csrfResponse.statusCode ?? 401,
        );
      }
      await _saveCsrf(csrf);
    }

    final sessionsResponse = await dio.get('active_sessions_list.php');
    final sessionsPayload = _asStringMap(sessionsResponse.data);
    if (sessionsPayload['ok'] != true) {
      throw ZenoraApiException(
        (sessionsPayload['error'] ?? 'ACTIVE_SESSIONS_LIST_FAILED').toString(),
        sessionsResponse.statusCode ?? 502,
      );
    }

    final sessionId = int.tryParse(
          (sessionsPayload['current_session_id'] ?? '').toString(),
        ) ??
        0;
    if (sessionId <= 0) {
      throw const ZenoraApiException('CURRENT_SESSION_NOT_FOUND', 401);
    }

    final revokeResponse = await dio.post(
      'active_session_revoke.php',
      data: FormData.fromMap({'session_id': sessionId}),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final revokePayload = _asStringMap(revokeResponse.data);
    if (revokePayload['ok'] != true ||
        revokePayload['current_revoked'] != true) {
      throw ZenoraApiException(
        (revokePayload['error'] ?? 'SESSION_REVOKE_FAILED').toString(),
        revokeResponse.statusCode ?? 502,
      );
    }
  }

  Future<void> clearSession() async {
    _cookies = <String, String>{};
    _cookiesLoaded = true;
    // Unit tests and early startup paths may run before Hive is opened.
    if (Hive.isBoxOpen('zenora-session')) {
      await _sessionBox.delete('cookies');
      await _sessionBox.delete('csrf');
    }
  }

  static Map<String, dynamic> _asStringMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map(
        (key, item) => MapEntry(key.toString(), item),
      );
    }
    return <String, dynamic>{};
  }
}

class ZenoraApiException implements Exception {
  const ZenoraApiException(this.message, [this.statusCode]);

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class _ZenoraCookieInterceptor extends Interceptor {
  _ZenoraCookieInterceptor(this.owner);

  final ZenoraApiClient owner;

  @override
  void onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    await owner._ensureCookiesLoaded();
    final cookie = owner._cookieHeader();
    if (cookie.isNotEmpty) options.headers['Cookie'] = cookie;
    handler.next(options);
  }

  @override
  void onResponse(
    Response response,
    ResponseInterceptorHandler handler,
  ) async {
    await owner._captureCookies(response.headers.map['set-cookie'] ?? const []);
    handler.next(response);
  }

  @override
  void onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final response = err.response;
    if (response != null) {
      await owner._captureCookies(
        response.headers.map['set-cookie'] ?? const [],
      );
    }
    handler.next(err);
  }
}
).hasMatch(extension)
          ? extension
          : null;
    }

    final storedName = (uri.queryParameters['path'] ?? '').split('/').last;
    final extension = extensionFrom(rawName) ??
        extensionFrom(storedName) ??
        '.audio';
    final documents = await getApplicationDocumentsDirectory();
    final cacheDirectory = Directory(documents.path + '/zenora-voice-cache');
    await cacheDirectory.create(recursive: true);
    return cacheDirectory.path + '/' + safeKey + extension;
  }

  /// Downloads protected media to app storage. A cacheKey makes the final path
  /// stable across chat rebuilds and application restarts.
  Future<String> downloadProtectedMedia({
    required String url,
    String? fileName,
    String? cacheKey,
    CancelToken? cancelToken,
    void Function(int received, int total)? onReceiveProgress,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      throw const ZenoraApiException('Invalid media download URL.', 400);
    }

    if (cacheKey != null && cacheKey.trim().isNotEmpty) {
      final savePath = await _protectedMediaCachePath(
        url: url,
        cacheKey: cacheKey,
        fileName: fileName,
      );
      final destination = File(savePath);
      if (await destination.exists() && await destination.length() > 0) {
        return savePath;
      }

      final temporaryPath = savePath + '.part';
      try {
        await downloadProtectedFile(
          url: url,
          savePath: temporaryPath,
          cancelToken: cancelToken,
          onReceiveProgress: onReceiveProgress,
        );
        final temporaryFile = File(temporaryPath);
        if (!await temporaryFile.exists() || await temporaryFile.length() <= 0) {
          throw const ZenoraApiException('The downloaded media file is empty.', 502);
        }
        if (await destination.exists()) await destination.delete();
        await temporaryFile.rename(savePath);
        return savePath;
      } catch (_) {
        final partial = File(temporaryPath);
        if (await partial.exists()) {
          try { await partial.delete(); } catch (_) {}
        }
        rethrow;
      }
    }

    // Backward-compatible random cache path for existing non-voice callers.
    final documents = await getApplicationDocumentsDirectory();
    final cacheDirectory = Directory(documents.path + '/zenora-voice-cache');
    await cacheDirectory.create(recursive: true);
    final rawName = (fileName ?? '').trim().isNotEmpty
        ? fileName!.trim()
        : (uri.queryParameters['path'] ?? '').split('/').last;
    var safeName = rawName.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    if (safeName.isEmpty || safeName == '.' || safeName == '..') {
      safeName = 'voice-message.m4a';
    }
    final dot = safeName.lastIndexOf('.');
    final stem = dot > 0 ? safeName.substring(0, dot) : safeName;
    final extension = dot > 0 ? safeName.substring(dot) : '.audio';
    final nonce = List<String>.generate(
      6,
      (_) => math.Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final savePath = cacheDirectory.path + '/' + stem + '_' + nonce + extension;
    await downloadProtectedFile(
      url: url,
      savePath: savePath,
      cancelToken: cancelToken,
      onReceiveProgress: onReceiveProgress,
    );
    final downloaded = File(savePath);
    if (!await downloaded.exists() || await downloaded.length() <= 0) {
      throw const ZenoraApiException('The downloaded media file is empty.', 502);
    }
    return savePath;
  }

  /// Fetches a bounded full-message page, including media metadata.
  /// The API accepts cursor for older pages and after_id for live updates.
  Future<Map<String, dynamic>> fetchMessages({
    required int roomId,
    int limit = 80,
    int? beforeMessageId,
    int? afterMessageId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    if (beforeMessageId != null && afterMessageId != null) {
      throw const ZenoraApiException('Only one history cursor can be used at a time.', 422);
    }

    final response = await dio.get(
      'messages_fetch.php',
      queryParameters: <String, dynamic>{
        'room_id': roomId,
        'direction': 'older',
        'limit': limit.clamp(1, 200).toInt(),
        if (beforeMessageId != null) 'cursor': beforeMessageId,
        if (afterMessageId != null) 'after_id': afterMessageId,
      },
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['messages'] is! List) {
      final error = (payload['error'] ?? 'MESSAGE_HISTORY_FETCH_FAILED').toString();
      throw ZenoraApiException(error, response.statusCode ?? 502);
    }
    return payload;
  }


  /// Uploads a circular video note through Zenora's authenticated chunk API,
  /// then links the completed upload to a message with the explicit video_note
  /// semantic kind. The video bytes never pass through the legacy Telware API.
  Future<Map<String, dynamic>> sendVideoNote({
    required int roomId,
    required String filePath,
    required String clientMessageId,
    String caption = '',
    int durationSeconds = 0,
    int replyToId = 0,
    String? thumbnailPath,
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    if (roomId <= 0 || filePath.trim().isEmpty) {
      throw const ZenoraApiException('A conversation and video file are required.', 422);
    }

    if (!RegExp(r'^[A-Za-z0-9._:-]{8,64}$').hasMatch(clientMessageId.trim())) {
      throw const ZenoraApiException('A stable Video Note operation ID is required.', 422);
    }

    final file = File(filePath);
    if (!await file.exists()) {
      throw const ZenoraApiException('The video note file no longer exists.', 404);
    }
    final fileSize = await file.length();
    if (fileSize <= 0) {
      throw const ZenoraApiException('The video note file is empty.', 422);
    }

    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }

    final random = math.Random.secure();
    final uploadToken = List<String>.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    var uploadSessionCreated = false;

    Options csrfFormOptions() => Options(
          headers: {'X-CSRF-Token': csrf},
          contentType: Headers.multipartFormDataContentType,
        );

    try {
      final fileName = file.uri.pathSegments.isNotEmpty
          ? file.uri.pathSegments.last
          : 'video-note.mp4';
      final normalizedName = fileName.isEmpty ? 'video-note.mp4' : fileName;
      final lowerName = normalizedName.toLowerCase();
      final fileType = lowerName.endsWith('.webm')
          ? 'video/webm'
          : lowerName.endsWith('.mov')
              ? 'video/quicktime'
              : 'video/mp4';

      final initResponse = await dio.post(
        'upload_chunk.php',
        data: FormData.fromMap(<String, dynamic>{
          'op': 'init',
          'token': uploadToken,
          'room_id': roomId,
          'file_name': normalizedName,
          'file_type': fileType,
          'file_size': fileSize,
          'media_kind': 'video_note',
        }),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final initPayload = _asStringMap(initResponse.data);
      if (initPayload['ok'] != true) {
        throw ZenoraApiException(
          (initPayload['error'] ?? 'VIDEO_NOTE_UPLOAD_INIT_FAILED').toString(),
          initResponse.statusCode ?? 502,
        );
      }
      uploadSessionCreated = true;

      final chunkSize =
          int.tryParse((initPayload['chunk_size'] ?? '').toString()) ?? 0;
      final chunkCount =
          int.tryParse((initPayload['chunk_count'] ?? '').toString()) ?? 0;
      if (chunkSize <= 0 || chunkCount <= 0 || chunkCount > 4096) {
        throw const ZenoraApiException('The server returned an invalid upload plan.', 502);
      }

      var uploadedBytes = 0;
      for (var index = 0; index < chunkCount; index++) {
        if (cancelToken?.isCancelled == true) {
          throw StateError('Video Note upload cancelled.');
        }
        final start = index * chunkSize;
        final chunkLength = math.min(chunkSize, fileSize - start).toInt();
        if (chunkLength <= 0) {
          throw const ZenoraApiException('The server returned an invalid upload chunk.', 502);
        }
        final multipartChunk = await MultipartFile.fromStream(
          () => file.openRead(start, start + chunkLength),
          chunkLength,
          filename: 'video-note-$index.part',
        );
        final chunkResponse = await dio.post(
          'upload_chunk.php',
          data: FormData.fromMap(<String, dynamic>{
            'op': 'chunk',
            'token': uploadToken,
            'chunk_index': index,
            'chunk': multipartChunk,
          }),
          options: csrfFormOptions(),
          cancelToken: cancelToken,
          onSendProgress: (sent, _) {
            final currentChunkBytes = math.min(sent, chunkLength).toInt();
            onUploadProgress?.call(
              (uploadedBytes + currentChunkBytes).clamp(0, fileSize).toInt(),
              fileSize,
            );
          },
        );
        final chunkPayload = _asStringMap(chunkResponse.data);
        if (chunkPayload['ok'] != true ||
            (int.tryParse((chunkPayload['chunk_index'] ?? '-1').toString()) ?? -1) != index) {
          throw ZenoraApiException(
            (chunkPayload['error'] ?? 'VIDEO_NOTE_UPLOAD_CHUNK_FAILED').toString(),
            chunkResponse.statusCode ?? 502,
          );
        }
        uploadedBytes += chunkLength;
        onUploadProgress?.call(uploadedBytes, fileSize);
      }

      final finishResponse = await dio.post(
        'upload_chunk.php',
        data: FormData.fromMap(<String, dynamic>{
          'op': 'finish',
          'token': uploadToken,
        }),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final finishPayload = _asStringMap(finishResponse.data);
      final uploadId =
          int.tryParse((finishPayload['upload_id'] ?? '').toString()) ?? 0;
      if (finishPayload['ok'] != true || uploadId <= 0) {
        throw ZenoraApiException(
          (finishPayload['error'] ?? 'VIDEO_NOTE_UPLOAD_FINISH_FAILED').toString(),
          finishResponse.statusCode ?? 502,
        );
      }

      final sendFields = <String, dynamic>{
        'room_id': roomId,
        'body': caption,
        'upload_id': uploadId,
        'client_message_id': clientMessageId.trim(),
        'media_kind': 'video_note',
        'media_duration': durationSeconds.clamp(0, 86400),
        'reply_to_id': replyToId,
      };
      final thumbnail = (thumbnailPath ?? '').trim();
      if (thumbnail.isNotEmpty) {
        final thumbnailFile = File(thumbnail);
        if (await thumbnailFile.exists() && await thumbnailFile.length() > 0) {
          sendFields['video_note_thumbnail'] =
              await MultipartFile.fromFile(thumbnail);
        }
      }

      final sendResponse = await dio.post(
        'message_send.php',
        data: FormData.fromMap(sendFields),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final sendPayload = _asStringMap(sendResponse.data);
      if (sendPayload['ok'] != true || sendPayload['message'] is! Map) {
        throw ZenoraApiException(
          (sendPayload['error'] ?? 'VIDEO_NOTE_SEND_FAILED').toString(),
          sendResponse.statusCode ?? 502,
        );
      }
      try {
        await dio.post(
          'upload_chunk.php',
          data: FormData.fromMap(<String, dynamic>{
            'op': 'consume',
            'token': uploadToken,
          }),
          options: csrfFormOptions(),
        );
      } catch (_) {
        // A successful message must not be reported as failed because staging
        // metadata cleanup could not be completed.
      }
      return sendPayload;
    } catch (error) {
      // The server only deletes a finished upload when it has no message
      // reference, so this is safe even if the send response was lost in flight.
      if (uploadSessionCreated) {
        try {
          await dio.post(
            'upload_chunk.php',
            data: FormData.fromMap(<String, dynamic>{
              'op': 'cancel',
              'token': uploadToken,
            }),
            options: csrfFormOptions(),
          );
        } catch (_) {
          // Preserve the original upload/send exception.
        }
      }
      rethrow;
    }
  }

  /// Uploads a voice recording in chunks and links it to an idempotent Zenora message.
  /// Reusing clientMessageId protects against duplicate sends after lost ACKs.
  Future<Map<String, dynamic>> sendVoiceMessage({
    required int roomId,
    required String filePath,
    required String clientMessageId,
    String caption = '',
    int durationSeconds = 0,
    int replyToId = 0,
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    if (roomId <= 0 || filePath.trim().isEmpty) {
      throw const ZenoraApiException('A conversation and voice recording are required.', 422);
    }

    if (!RegExp(r'^[A-Za-z0-9._:-]{8,64}$').hasMatch(clientMessageId.trim())) {
      throw const ZenoraApiException('A stable voice message operation ID is required.', 422);
    }

    final file = File(filePath);
    if (!await file.exists()) {
      throw const ZenoraApiException('The voice message file no longer exists.', 404);
    }
    final fileSize = await file.length();
    if (fileSize <= 0) {
      throw const ZenoraApiException('The voice message file is empty.', 422);
    }

    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }

    final random = math.Random.secure();
    final uploadToken = List<String>.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    var uploadSessionCreated = false;

    Options csrfFormOptions() => Options(
          headers: {'X-CSRF-Token': csrf},
          contentType: Headers.multipartFormDataContentType,
        );

    try {
      final fileName = file.uri.pathSegments.isNotEmpty
          ? file.uri.pathSegments.last
          : 'voice-message.mp4';
      final normalizedName = fileName.isEmpty ? 'voice-message.mp4' : fileName;
      final lowerName = normalizedName.toLowerCase();
      final fileType = lowerName.endsWith('.webm')
          ? 'audio/webm'
          : lowerName.endsWith('.ogg') || lowerName.endsWith('.opus')
              ? 'audio/ogg'
              : lowerName.endsWith('.mp3')
                  ? 'audio/mpeg'
                  : lowerName.endsWith('.wav')
                      ? 'audio/wav'
                      : lowerName.endsWith('.aac')
                          ? 'audio/aac'
                          : 'audio/mp4';

      final initResponse = await dio.post(
        'upload_chunk.php',
        data: FormData.fromMap(<String, dynamic>{
          'op': 'init',
          'token': uploadToken,
          'room_id': roomId,
          'file_name': normalizedName,
          'file_type': fileType,
          'file_size': fileSize,
          'media_kind': 'voice',
        }),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final initPayload = _asStringMap(initResponse.data);
      if (initPayload['ok'] != true) {
        throw ZenoraApiException(
          (initPayload['error'] ?? 'VOICE_UPLOAD_INIT_FAILED').toString(),
          initResponse.statusCode ?? 502,
        );
      }
      uploadSessionCreated = true;

      final chunkSize =
          int.tryParse((initPayload['chunk_size'] ?? '').toString()) ?? 0;
      final chunkCount =
          int.tryParse((initPayload['chunk_count'] ?? '').toString()) ?? 0;
      if (chunkSize <= 0 || chunkCount <= 0 || chunkCount > 4096) {
        throw const ZenoraApiException('The server returned an invalid upload plan.', 502);
      }

      var uploadedBytes = 0;
      for (var index = 0; index < chunkCount; index++) {
        if (cancelToken?.isCancelled == true) {
          throw StateError('voice message upload cancelled.');
        }
        final start = index * chunkSize;
        final chunkLength = math.min(chunkSize, fileSize - start).toInt();
        if (chunkLength <= 0) {
          throw const ZenoraApiException('The server returned an invalid upload chunk.', 502);
        }
        final multipartChunk = await MultipartFile.fromStream(
          () => file.openRead(start, start + chunkLength),
          chunkLength,
          filename: 'voice-message-$index.part',
        );
        final chunkResponse = await dio.post(
          'upload_chunk.php',
          data: FormData.fromMap(<String, dynamic>{
            'op': 'chunk',
            'token': uploadToken,
            'chunk_index': index,
            'chunk': multipartChunk,
          }),
          options: csrfFormOptions(),
          cancelToken: cancelToken,
          onSendProgress: (sent, _) {
            final currentChunkBytes = math.min(sent, chunkLength).toInt();
            onUploadProgress?.call(
              (uploadedBytes + currentChunkBytes).clamp(0, fileSize).toInt(),
              fileSize,
            );
          },
        );
        final chunkPayload = _asStringMap(chunkResponse.data);
        if (chunkPayload['ok'] != true ||
            (int.tryParse((chunkPayload['chunk_index'] ?? '-1').toString()) ?? -1) != index) {
          throw ZenoraApiException(
            (chunkPayload['error'] ?? 'VOICE_UPLOAD_CHUNK_FAILED').toString(),
            chunkResponse.statusCode ?? 502,
          );
        }
        uploadedBytes += chunkLength;
        onUploadProgress?.call(uploadedBytes, fileSize);
      }

      final finishResponse = await dio.post(
        'upload_chunk.php',
        data: FormData.fromMap(<String, dynamic>{
          'op': 'finish',
          'token': uploadToken,
        }),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final finishPayload = _asStringMap(finishResponse.data);
      final uploadId =
          int.tryParse((finishPayload['upload_id'] ?? '').toString()) ?? 0;
      if (finishPayload['ok'] != true || uploadId <= 0) {
        throw ZenoraApiException(
          (finishPayload['error'] ?? 'VOICE_UPLOAD_FINISH_FAILED').toString(),
          finishResponse.statusCode ?? 502,
        );
      }

      final sendFields = <String, dynamic>{
        'room_id': roomId,
        'body': caption,
        'upload_id': uploadId,
        'client_message_id': clientMessageId.trim(),
        'media_kind': 'voice',
        'voice_message': '1',
        'media_duration': durationSeconds.clamp(0, 86400),
        'reply_to_id': replyToId,
      };

      final sendResponse = await dio.post(
        'message_send.php',
        data: FormData.fromMap(sendFields),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final sendPayload = _asStringMap(sendResponse.data);
      if (sendPayload['ok'] != true || sendPayload['message'] is! Map) {
        throw ZenoraApiException(
          (sendPayload['error'] ?? 'VOICE_SEND_FAILED').toString(),
          sendResponse.statusCode ?? 502,
        );
      }
      try {
        // On idempotent replay, cancel deletes the newly uploaded orphan but
        // preserves any upload already linked to the persisted message.
        await dio.post(
          'upload_chunk.php',
          data: FormData.fromMap(<String, dynamic>{
            'op': 'cancel',
            'token': uploadToken,
          }),
          options: csrfFormOptions(),
        );
      } catch (_) {
        // A successful send must not be reported as failed because cleanup
        // could not be completed.
      }
      return sendPayload;
    } catch (error) {
      // The server only deletes a finished upload when it has no message
      // reference, so this is safe even if the send response was lost in flight.
      if (uploadSessionCreated) {
        try {
          await dio.post(
            'upload_chunk.php',
            data: FormData.fromMap(<String, dynamic>{
              'op': 'cancel',
              'token': uploadToken,
            }),
            options: csrfFormOptions(),
          );
        } catch (_) {
          // Preserve the original upload/send exception.
        }
      }
      rethrow;
    }
  }

  /// Legacy text-only history helper retained for callers that explicitly need it.
  Future<Map<String, dynamic>> fetchTextMessages({
    required int roomId,
    int limit = 50,
    int? beforeMessageId,
    int? afterMessageId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    if (beforeMessageId != null && afterMessageId != null) {
      throw const ZenoraApiException('Only one history cursor can be used at a time.', 422);
    }

    final response = await dio.get(
      'messages_fetch.php',
      queryParameters: <String, dynamic>{
        'format': 'basic_text',
        'room_id': roomId,
        'limit': limit.clamp(1, 50).toInt(),
        if (beforeMessageId != null) 'before_message_id': beforeMessageId,
        if (afterMessageId != null) 'after_id': afterMessageId,
      },
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['messages'] is! List) {
      final error = (payload['error'] ?? 'TEXT_HISTORY_FETCH_FAILED').toString();
      throw ZenoraApiException(error, response.statusCode ?? 502);
    }
    return payload;
  }

  /// Sends text using the same PHP cookie session and CSRF contract as login.
  Future<Map<String, dynamic>> sendTextMessage({
    required int roomId,
    required String text,
    required String clientMessageId,
    int replyToId = 0,
  }) async {
    if (roomId <= 0 || text.trim().isEmpty) {
      throw const ZenoraApiException('A conversation and non-empty message are required.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException('Your ZenoraChat session needs to be refreshed. Please sign in again.', 401);
    }

    final response = await dio.post(
      'message_send.php',
      data: FormData.fromMap(<String, dynamic>{
        'room_id': roomId,
        'body': text,
        'client_message_id': clientMessageId,
        'reply_to_id': replyToId,
      }),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['message'] is! Map) {
      final error = (payload['error'] ?? 'MESSAGE_SEND_FAILED').toString();
      throw ZenoraApiException(error, response.statusCode ?? 502);
    }
    return payload;
  }

  /// Edits an existing plain-text ZenoraChat message using optimistic-concurrency
  /// and idempotency tokens. The operation ID is retained in the local message
  /// until the server acknowledges the edit.
  Future<Map<String, dynamic>> editTextMessage({
    required int roomId,
    required int messageId,
    required String text,
    required int expectedEditVersion,
    required String operationId,
  }) async {
    if (roomId <= 0 ||
        messageId <= 0 ||
        expectedEditVersion <= 0 ||
        text.trim().isEmpty ||
        operationId.trim().isEmpty) {
      throw const ZenoraApiException(
        'A valid message, version and non-empty body are required.',
        422,
      );
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }

    final response = await dio.post(
      'message_edit.php',
      data: FormData.fromMap(<String, dynamic>{
        'id': messageId,
        'room_id': roomId,
        'body': text,
        'expected_edit_version': expectedEditVersion,
        'operation_id': operationId,
      }),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['message'] is! Map) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_EDIT_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Advances this user's read cursor in the specified conversation.
  Future<Map<String, dynamic>> markRoomRead({
    required int roomId,
    required int lastReadId,
  }) async {
    if (roomId <= 0 || lastReadId < 0) {
      throw const ZenoraApiException('Invalid read cursor.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException('Your ZenoraChat session needs to be refreshed. Please sign in again.', 401);
    }
    final response = await dio.post(
      'room_read.php',
      data: FormData.fromMap({'room_id': roomId, 'last_read_id': lastReadId}),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_READ_UPDATE_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// rooms.php is the canonical snapshot endpoint for DMs, groups, channels
  /// and Saved Messages. It also includes the authenticated user profile.
  Future<Map<String, dynamic>> fetchRooms() async {
    await _ensureCookiesLoaded();
    final response = await dio.get('rooms.php');
    final payload = _asStringMap(response.data);

    // require_login() redirects unauthenticated API requests to the web login
    // page. Treat HTML/non-JSON as an expired session, not as an empty list.
    if (payload.isEmpty || payload['ok'] != true) {
      throw ZenoraApiException(
        'Your ZenoraChat session has expired. Please sign in again.',
        401,
      );
    }
    return payload;
  }

  /// Revokes the authenticated PHP session on the Zenora server.
  /// The current session ID is resolved from the server, never inferred from
  /// the PHPSESSID cookie (which is a different identifier).
  /// Revokes every other active Zenora session for the signed-in account.
  Future<void> revokeOtherSessions() async {
    var csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      final csrfResponse = await dio.get('csrf_token.php');
      final csrfPayload = _asStringMap(csrfResponse.data);
      csrf = (csrfPayload['csrf'] ?? '').toString();
      if (csrfPayload['ok'] != true || csrf.isEmpty) {
        throw ZenoraApiException(
          (csrfPayload['error'] ?? 'CSRF_TOKEN_UNAVAILABLE').toString(),
          csrfResponse.statusCode ?? 401,
        );
      }
      await _saveCsrf(csrf);
    }

    final response = await dio.post(
      'active_sessions_revoke_others.php',
      data: FormData.fromMap(<String, dynamic>{}),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'OTHER_SESSIONS_REVOKE_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
  }

  Future<void> revokeCurrentSession() async {
    var csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      final csrfResponse = await dio.get('csrf_token.php');
      final csrfPayload = _asStringMap(csrfResponse.data);
      csrf = (csrfPayload['csrf'] ?? '').toString();
      if (csrfPayload['ok'] != true || csrf.isEmpty) {
        throw ZenoraApiException(
          (csrfPayload['error'] ?? 'CSRF_TOKEN_UNAVAILABLE').toString(),
          csrfResponse.statusCode ?? 401,
        );
      }
      await _saveCsrf(csrf);
    }

    final sessionsResponse = await dio.get('active_sessions_list.php');
    final sessionsPayload = _asStringMap(sessionsResponse.data);
    if (sessionsPayload['ok'] != true) {
      throw ZenoraApiException(
        (sessionsPayload['error'] ?? 'ACTIVE_SESSIONS_LIST_FAILED').toString(),
        sessionsResponse.statusCode ?? 502,
      );
    }

    final sessionId = int.tryParse(
          (sessionsPayload['current_session_id'] ?? '').toString(),
        ) ??
        0;
    if (sessionId <= 0) {
      throw const ZenoraApiException('CURRENT_SESSION_NOT_FOUND', 401);
    }

    final revokeResponse = await dio.post(
      'active_session_revoke.php',
      data: FormData.fromMap({'session_id': sessionId}),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final revokePayload = _asStringMap(revokeResponse.data);
    if (revokePayload['ok'] != true ||
        revokePayload['current_revoked'] != true) {
      throw ZenoraApiException(
        (revokePayload['error'] ?? 'SESSION_REVOKE_FAILED').toString(),
        revokeResponse.statusCode ?? 502,
      );
    }
  }

  Future<void> clearSession() async {
    _cookies = <String, String>{};
    _cookiesLoaded = true;
    // Unit tests and early startup paths may run before Hive is opened.
    if (Hive.isBoxOpen('zenora-session')) {
      await _sessionBox.delete('cookies');
      await _sessionBox.delete('csrf');
    }
  }

  static Map<String, dynamic> _asStringMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map(
        (key, item) => MapEntry(key.toString(), item),
      );
    }
    return <String, dynamic>{};
  }
}

class ZenoraApiException implements Exception {
  const ZenoraApiException(this.message, [this.statusCode]);

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class _ZenoraCookieInterceptor extends Interceptor {
  _ZenoraCookieInterceptor(this.owner);

  final ZenoraApiClient owner;

  @override
  void onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    await owner._ensureCookiesLoaded();
    final cookie = owner._cookieHeader();
    if (cookie.isNotEmpty) options.headers['Cookie'] = cookie;
    handler.next(options);
  }

  @override
  void onResponse(
    Response response,
    ResponseInterceptorHandler handler,
  ) async {
    await owner._captureCookies(response.headers.map['set-cookie'] ?? const []);
    handler.next(response);
  }

  @override
  void onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final response = err.response;
    if (response != null) {
      await owner._captureCookies(
        response.headers.map['set-cookie'] ?? const [],
      );
    }
    handler.next(err);
  }
}
).hasMatch(extension)) {
      extension = '.audio';
    }
    final documents = await getApplicationDocumentsDirectory();
    final cacheDirectory = Directory(documents.path + '/zenora-voice-cache');
    await cacheDirectory.create(recursive: true);
    return cacheDirectory.path + '/' + safeKey + extension;
  }

  /// Downloads protected media to app storage. A cacheKey makes the final path
  /// stable across chat rebuilds and application restarts.
  Future<String> downloadProtectedMedia({
    required String url,
    String? fileName,
    String? cacheKey,
    CancelToken? cancelToken,
    void Function(int received, int total)? onReceiveProgress,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) {
      throw const ZenoraApiException('Invalid media download URL.', 400);
    }

    if (cacheKey != null && cacheKey.trim().isNotEmpty) {
      final savePath = await _protectedMediaCachePath(
        url: url,
        cacheKey: cacheKey,
        fileName: fileName,
      );
      final destination = File(savePath);
      if (await destination.exists() && await destination.length() > 0) {
        return savePath;
      }

      final temporaryPath = savePath + '.part';
      try {
        await downloadProtectedFile(
          url: url,
          savePath: temporaryPath,
          cancelToken: cancelToken,
          onReceiveProgress: onReceiveProgress,
        );
        final temporaryFile = File(temporaryPath);
        if (!await temporaryFile.exists() || await temporaryFile.length() <= 0) {
          throw const ZenoraApiException('The downloaded media file is empty.', 502);
        }
        if (await destination.exists()) await destination.delete();
        await temporaryFile.rename(savePath);
        return savePath;
      } catch (_) {
        final partial = File(temporaryPath);
        if (await partial.exists()) {
          try { await partial.delete(); } catch (_) {}
        }
        rethrow;
      }
    }

    // Backward-compatible random cache path for existing non-voice callers.
    final documents = await getApplicationDocumentsDirectory();
    final cacheDirectory = Directory(documents.path + '/zenora-voice-cache');
    await cacheDirectory.create(recursive: true);
    final rawName = (fileName ?? '').trim().isNotEmpty
        ? fileName!.trim()
        : (uri.queryParameters['path'] ?? '').split('/').last;
    var safeName = rawName.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
    if (safeName.isEmpty || safeName == '.' || safeName == '..') {
      safeName = 'voice-message.m4a';
    }
    final dot = safeName.lastIndexOf('.');
    final stem = dot > 0 ? safeName.substring(0, dot) : safeName;
    final extension = dot > 0 ? safeName.substring(dot) : '.audio';
    final nonce = List<String>.generate(
      6,
      (_) => math.Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final savePath = cacheDirectory.path + '/' + stem + '_' + nonce + extension;
    await downloadProtectedFile(
      url: url,
      savePath: savePath,
      cancelToken: cancelToken,
      onReceiveProgress: onReceiveProgress,
    );
    final downloaded = File(savePath);
    if (!await downloaded.exists() || await downloaded.length() <= 0) {
      throw const ZenoraApiException('The downloaded media file is empty.', 502);
    }
    return savePath;
  }

  /// Fetches a bounded full-message page, including media metadata.
  /// The API accepts cursor for older pages and after_id for live updates.
  Future<Map<String, dynamic>> fetchMessages({
    required int roomId,
    int limit = 80,
    int? beforeMessageId,
    int? afterMessageId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    if (beforeMessageId != null && afterMessageId != null) {
      throw const ZenoraApiException('Only one history cursor can be used at a time.', 422);
    }

    final response = await dio.get(
      'messages_fetch.php',
      queryParameters: <String, dynamic>{
        'room_id': roomId,
        'direction': 'older',
        'limit': limit.clamp(1, 200).toInt(),
        if (beforeMessageId != null) 'cursor': beforeMessageId,
        if (afterMessageId != null) 'after_id': afterMessageId,
      },
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['messages'] is! List) {
      final error = (payload['error'] ?? 'MESSAGE_HISTORY_FETCH_FAILED').toString();
      throw ZenoraApiException(error, response.statusCode ?? 502);
    }
    return payload;
  }


  /// Uploads a circular video note through Zenora's authenticated chunk API,
  /// then links the completed upload to a message with the explicit video_note
  /// semantic kind. The video bytes never pass through the legacy Telware API.
  Future<Map<String, dynamic>> sendVideoNote({
    required int roomId,
    required String filePath,
    required String clientMessageId,
    String caption = '',
    int durationSeconds = 0,
    int replyToId = 0,
    String? thumbnailPath,
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    if (roomId <= 0 || filePath.trim().isEmpty) {
      throw const ZenoraApiException('A conversation and video file are required.', 422);
    }

    if (!RegExp(r'^[A-Za-z0-9._:-]{8,64}$').hasMatch(clientMessageId.trim())) {
      throw const ZenoraApiException('A stable Video Note operation ID is required.', 422);
    }

    final file = File(filePath);
    if (!await file.exists()) {
      throw const ZenoraApiException('The video note file no longer exists.', 404);
    }
    final fileSize = await file.length();
    if (fileSize <= 0) {
      throw const ZenoraApiException('The video note file is empty.', 422);
    }

    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }

    final random = math.Random.secure();
    final uploadToken = List<String>.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    var uploadSessionCreated = false;

    Options csrfFormOptions() => Options(
          headers: {'X-CSRF-Token': csrf},
          contentType: Headers.multipartFormDataContentType,
        );

    try {
      final fileName = file.uri.pathSegments.isNotEmpty
          ? file.uri.pathSegments.last
          : 'video-note.mp4';
      final normalizedName = fileName.isEmpty ? 'video-note.mp4' : fileName;
      final lowerName = normalizedName.toLowerCase();
      final fileType = lowerName.endsWith('.webm')
          ? 'video/webm'
          : lowerName.endsWith('.mov')
              ? 'video/quicktime'
              : 'video/mp4';

      final initResponse = await dio.post(
        'upload_chunk.php',
        data: FormData.fromMap(<String, dynamic>{
          'op': 'init',
          'token': uploadToken,
          'room_id': roomId,
          'file_name': normalizedName,
          'file_type': fileType,
          'file_size': fileSize,
          'media_kind': 'video_note',
        }),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final initPayload = _asStringMap(initResponse.data);
      if (initPayload['ok'] != true) {
        throw ZenoraApiException(
          (initPayload['error'] ?? 'VIDEO_NOTE_UPLOAD_INIT_FAILED').toString(),
          initResponse.statusCode ?? 502,
        );
      }
      uploadSessionCreated = true;

      final chunkSize =
          int.tryParse((initPayload['chunk_size'] ?? '').toString()) ?? 0;
      final chunkCount =
          int.tryParse((initPayload['chunk_count'] ?? '').toString()) ?? 0;
      if (chunkSize <= 0 || chunkCount <= 0 || chunkCount > 4096) {
        throw const ZenoraApiException('The server returned an invalid upload plan.', 502);
      }

      var uploadedBytes = 0;
      for (var index = 0; index < chunkCount; index++) {
        if (cancelToken?.isCancelled == true) {
          throw StateError('Video Note upload cancelled.');
        }
        final start = index * chunkSize;
        final chunkLength = math.min(chunkSize, fileSize - start).toInt();
        if (chunkLength <= 0) {
          throw const ZenoraApiException('The server returned an invalid upload chunk.', 502);
        }
        final multipartChunk = await MultipartFile.fromStream(
          () => file.openRead(start, start + chunkLength),
          chunkLength,
          filename: 'video-note-$index.part',
        );
        final chunkResponse = await dio.post(
          'upload_chunk.php',
          data: FormData.fromMap(<String, dynamic>{
            'op': 'chunk',
            'token': uploadToken,
            'chunk_index': index,
            'chunk': multipartChunk,
          }),
          options: csrfFormOptions(),
          cancelToken: cancelToken,
          onSendProgress: (sent, _) {
            final currentChunkBytes = math.min(sent, chunkLength).toInt();
            onUploadProgress?.call(
              (uploadedBytes + currentChunkBytes).clamp(0, fileSize).toInt(),
              fileSize,
            );
          },
        );
        final chunkPayload = _asStringMap(chunkResponse.data);
        if (chunkPayload['ok'] != true ||
            (int.tryParse((chunkPayload['chunk_index'] ?? '-1').toString()) ?? -1) != index) {
          throw ZenoraApiException(
            (chunkPayload['error'] ?? 'VIDEO_NOTE_UPLOAD_CHUNK_FAILED').toString(),
            chunkResponse.statusCode ?? 502,
          );
        }
        uploadedBytes += chunkLength;
        onUploadProgress?.call(uploadedBytes, fileSize);
      }

      final finishResponse = await dio.post(
        'upload_chunk.php',
        data: FormData.fromMap(<String, dynamic>{
          'op': 'finish',
          'token': uploadToken,
        }),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final finishPayload = _asStringMap(finishResponse.data);
      final uploadId =
          int.tryParse((finishPayload['upload_id'] ?? '').toString()) ?? 0;
      if (finishPayload['ok'] != true || uploadId <= 0) {
        throw ZenoraApiException(
          (finishPayload['error'] ?? 'VIDEO_NOTE_UPLOAD_FINISH_FAILED').toString(),
          finishResponse.statusCode ?? 502,
        );
      }

      final sendFields = <String, dynamic>{
        'room_id': roomId,
        'body': caption,
        'upload_id': uploadId,
        'client_message_id': clientMessageId.trim(),
        'media_kind': 'video_note',
        'media_duration': durationSeconds.clamp(0, 86400),
        'reply_to_id': replyToId,
      };
      final thumbnail = (thumbnailPath ?? '').trim();
      if (thumbnail.isNotEmpty) {
        final thumbnailFile = File(thumbnail);
        if (await thumbnailFile.exists() && await thumbnailFile.length() > 0) {
          sendFields['video_note_thumbnail'] =
              await MultipartFile.fromFile(thumbnail);
        }
      }

      final sendResponse = await dio.post(
        'message_send.php',
        data: FormData.fromMap(sendFields),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final sendPayload = _asStringMap(sendResponse.data);
      if (sendPayload['ok'] != true || sendPayload['message'] is! Map) {
        throw ZenoraApiException(
          (sendPayload['error'] ?? 'VIDEO_NOTE_SEND_FAILED').toString(),
          sendResponse.statusCode ?? 502,
        );
      }
      try {
        await dio.post(
          'upload_chunk.php',
          data: FormData.fromMap(<String, dynamic>{
            'op': 'consume',
            'token': uploadToken,
          }),
          options: csrfFormOptions(),
        );
      } catch (_) {
        // A successful message must not be reported as failed because staging
        // metadata cleanup could not be completed.
      }
      return sendPayload;
    } catch (error) {
      // The server only deletes a finished upload when it has no message
      // reference, so this is safe even if the send response was lost in flight.
      if (uploadSessionCreated) {
        try {
          await dio.post(
            'upload_chunk.php',
            data: FormData.fromMap(<String, dynamic>{
              'op': 'cancel',
              'token': uploadToken,
            }),
            options: csrfFormOptions(),
          );
        } catch (_) {
          // Preserve the original upload/send exception.
        }
      }
      rethrow;
    }
  }

  /// Uploads a voice recording in chunks and links it to an idempotent Zenora message.
  /// Reusing clientMessageId protects against duplicate sends after lost ACKs.
  Future<Map<String, dynamic>> sendVoiceMessage({
    required int roomId,
    required String filePath,
    required String clientMessageId,
    String caption = '',
    int durationSeconds = 0,
    int replyToId = 0,
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    if (roomId <= 0 || filePath.trim().isEmpty) {
      throw const ZenoraApiException('A conversation and voice recording are required.', 422);
    }

    if (!RegExp(r'^[A-Za-z0-9._:-]{8,64}$').hasMatch(clientMessageId.trim())) {
      throw const ZenoraApiException('A stable voice message operation ID is required.', 422);
    }

    final file = File(filePath);
    if (!await file.exists()) {
      throw const ZenoraApiException('The voice message file no longer exists.', 404);
    }
    final fileSize = await file.length();
    if (fileSize <= 0) {
      throw const ZenoraApiException('The voice message file is empty.', 422);
    }

    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }

    final random = math.Random.secure();
    final uploadToken = List<String>.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    var uploadSessionCreated = false;

    Options csrfFormOptions() => Options(
          headers: {'X-CSRF-Token': csrf},
          contentType: Headers.multipartFormDataContentType,
        );

    try {
      final fileName = file.uri.pathSegments.isNotEmpty
          ? file.uri.pathSegments.last
          : 'voice-message.mp4';
      final normalizedName = fileName.isEmpty ? 'voice-message.mp4' : fileName;
      final lowerName = normalizedName.toLowerCase();
      final fileType = lowerName.endsWith('.webm')
          ? 'audio/webm'
          : lowerName.endsWith('.ogg') || lowerName.endsWith('.opus')
              ? 'audio/ogg'
              : lowerName.endsWith('.mp3')
                  ? 'audio/mpeg'
                  : lowerName.endsWith('.wav')
                      ? 'audio/wav'
                      : lowerName.endsWith('.aac')
                          ? 'audio/aac'
                          : 'audio/mp4';

      final initResponse = await dio.post(
        'upload_chunk.php',
        data: FormData.fromMap(<String, dynamic>{
          'op': 'init',
          'token': uploadToken,
          'room_id': roomId,
          'file_name': normalizedName,
          'file_type': fileType,
          'file_size': fileSize,
          'media_kind': 'voice',
        }),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final initPayload = _asStringMap(initResponse.data);
      if (initPayload['ok'] != true) {
        throw ZenoraApiException(
          (initPayload['error'] ?? 'VOICE_UPLOAD_INIT_FAILED').toString(),
          initResponse.statusCode ?? 502,
        );
      }
      uploadSessionCreated = true;

      final chunkSize =
          int.tryParse((initPayload['chunk_size'] ?? '').toString()) ?? 0;
      final chunkCount =
          int.tryParse((initPayload['chunk_count'] ?? '').toString()) ?? 0;
      if (chunkSize <= 0 || chunkCount <= 0 || chunkCount > 4096) {
        throw const ZenoraApiException('The server returned an invalid upload plan.', 502);
      }

      var uploadedBytes = 0;
      for (var index = 0; index < chunkCount; index++) {
        if (cancelToken?.isCancelled == true) {
          throw StateError('voice message upload cancelled.');
        }
        final start = index * chunkSize;
        final chunkLength = math.min(chunkSize, fileSize - start).toInt();
        if (chunkLength <= 0) {
          throw const ZenoraApiException('The server returned an invalid upload chunk.', 502);
        }
        final multipartChunk = await MultipartFile.fromStream(
          () => file.openRead(start, start + chunkLength),
          chunkLength,
          filename: 'voice-message-$index.part',
        );
        final chunkResponse = await dio.post(
          'upload_chunk.php',
          data: FormData.fromMap(<String, dynamic>{
            'op': 'chunk',
            'token': uploadToken,
            'chunk_index': index,
            'chunk': multipartChunk,
          }),
          options: csrfFormOptions(),
          cancelToken: cancelToken,
          onSendProgress: (sent, _) {
            final currentChunkBytes = math.min(sent, chunkLength).toInt();
            onUploadProgress?.call(
              (uploadedBytes + currentChunkBytes).clamp(0, fileSize).toInt(),
              fileSize,
            );
          },
        );
        final chunkPayload = _asStringMap(chunkResponse.data);
        if (chunkPayload['ok'] != true ||
            (int.tryParse((chunkPayload['chunk_index'] ?? '-1').toString()) ?? -1) != index) {
          throw ZenoraApiException(
            (chunkPayload['error'] ?? 'VOICE_UPLOAD_CHUNK_FAILED').toString(),
            chunkResponse.statusCode ?? 502,
          );
        }
        uploadedBytes += chunkLength;
        onUploadProgress?.call(uploadedBytes, fileSize);
      }

      final finishResponse = await dio.post(
        'upload_chunk.php',
        data: FormData.fromMap(<String, dynamic>{
          'op': 'finish',
          'token': uploadToken,
        }),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final finishPayload = _asStringMap(finishResponse.data);
      final uploadId =
          int.tryParse((finishPayload['upload_id'] ?? '').toString()) ?? 0;
      if (finishPayload['ok'] != true || uploadId <= 0) {
        throw ZenoraApiException(
          (finishPayload['error'] ?? 'VOICE_UPLOAD_FINISH_FAILED').toString(),
          finishResponse.statusCode ?? 502,
        );
      }

      final sendFields = <String, dynamic>{
        'room_id': roomId,
        'body': caption,
        'upload_id': uploadId,
        'client_message_id': clientMessageId.trim(),
        'media_kind': 'voice',
        'voice_message': '1',
        'media_duration': durationSeconds.clamp(0, 86400),
        'reply_to_id': replyToId,
      };

      final sendResponse = await dio.post(
        'message_send.php',
        data: FormData.fromMap(sendFields),
        options: csrfFormOptions(),
        cancelToken: cancelToken,
      );
      final sendPayload = _asStringMap(sendResponse.data);
      if (sendPayload['ok'] != true || sendPayload['message'] is! Map) {
        throw ZenoraApiException(
          (sendPayload['error'] ?? 'VOICE_SEND_FAILED').toString(),
          sendResponse.statusCode ?? 502,
        );
      }
      try {
        // On idempotent replay, cancel deletes the newly uploaded orphan but
        // preserves any upload already linked to the persisted message.
        await dio.post(
          'upload_chunk.php',
          data: FormData.fromMap(<String, dynamic>{
            'op': 'cancel',
            'token': uploadToken,
          }),
          options: csrfFormOptions(),
        );
      } catch (_) {
        // A successful send must not be reported as failed because cleanup
        // could not be completed.
      }
      return sendPayload;
    } catch (error) {
      // The server only deletes a finished upload when it has no message
      // reference, so this is safe even if the send response was lost in flight.
      if (uploadSessionCreated) {
        try {
          await dio.post(
            'upload_chunk.php',
            data: FormData.fromMap(<String, dynamic>{
              'op': 'cancel',
              'token': uploadToken,
            }),
            options: csrfFormOptions(),
          );
        } catch (_) {
          // Preserve the original upload/send exception.
        }
      }
      rethrow;
    }
  }

  /// Legacy text-only history helper retained for callers that explicitly need it.
  Future<Map<String, dynamic>> fetchTextMessages({
    required int roomId,
    int limit = 50,
    int? beforeMessageId,
    int? afterMessageId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    if (beforeMessageId != null && afterMessageId != null) {
      throw const ZenoraApiException('Only one history cursor can be used at a time.', 422);
    }

    final response = await dio.get(
      'messages_fetch.php',
      queryParameters: <String, dynamic>{
        'format': 'basic_text',
        'room_id': roomId,
        'limit': limit.clamp(1, 50).toInt(),
        if (beforeMessageId != null) 'before_message_id': beforeMessageId,
        if (afterMessageId != null) 'after_id': afterMessageId,
      },
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['messages'] is! List) {
      final error = (payload['error'] ?? 'TEXT_HISTORY_FETCH_FAILED').toString();
      throw ZenoraApiException(error, response.statusCode ?? 502);
    }
    return payload;
  }

  /// Sends text using the same PHP cookie session and CSRF contract as login.
  Future<Map<String, dynamic>> sendTextMessage({
    required int roomId,
    required String text,
    required String clientMessageId,
    int replyToId = 0,
  }) async {
    if (roomId <= 0 || text.trim().isEmpty) {
      throw const ZenoraApiException('A conversation and non-empty message are required.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException('Your ZenoraChat session needs to be refreshed. Please sign in again.', 401);
    }

    final response = await dio.post(
      'message_send.php',
      data: FormData.fromMap(<String, dynamic>{
        'room_id': roomId,
        'body': text,
        'client_message_id': clientMessageId,
        'reply_to_id': replyToId,
      }),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['message'] is! Map) {
      final error = (payload['error'] ?? 'MESSAGE_SEND_FAILED').toString();
      throw ZenoraApiException(error, response.statusCode ?? 502);
    }
    return payload;
  }

  /// Edits an existing plain-text ZenoraChat message using optimistic-concurrency
  /// and idempotency tokens. The operation ID is retained in the local message
  /// until the server acknowledges the edit.
  Future<Map<String, dynamic>> editTextMessage({
    required int roomId,
    required int messageId,
    required String text,
    required int expectedEditVersion,
    required String operationId,
  }) async {
    if (roomId <= 0 ||
        messageId <= 0 ||
        expectedEditVersion <= 0 ||
        text.trim().isEmpty ||
        operationId.trim().isEmpty) {
      throw const ZenoraApiException(
        'A valid message, version and non-empty body are required.',
        422,
      );
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }

    final response = await dio.post(
      'message_edit.php',
      data: FormData.fromMap(<String, dynamic>{
        'id': messageId,
        'room_id': roomId,
        'body': text,
        'expected_edit_version': expectedEditVersion,
        'operation_id': operationId,
      }),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['message'] is! Map) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_EDIT_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Advances this user's read cursor in the specified conversation.
  Future<Map<String, dynamic>> markRoomRead({
    required int roomId,
    required int lastReadId,
  }) async {
    if (roomId <= 0 || lastReadId < 0) {
      throw const ZenoraApiException('Invalid read cursor.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException('Your ZenoraChat session needs to be refreshed. Please sign in again.', 401);
    }
    final response = await dio.post(
      'room_read.php',
      data: FormData.fromMap({'room_id': roomId, 'last_read_id': lastReadId}),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_READ_UPDATE_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// rooms.php is the canonical snapshot endpoint for DMs, groups, channels
  /// and Saved Messages. It also includes the authenticated user profile.
  Future<Map<String, dynamic>> fetchRooms() async {
    await _ensureCookiesLoaded();
    final response = await dio.get('rooms.php');
    final payload = _asStringMap(response.data);

    // require_login() redirects unauthenticated API requests to the web login
    // page. Treat HTML/non-JSON as an expired session, not as an empty list.
    if (payload.isEmpty || payload['ok'] != true) {
      throw ZenoraApiException(
        'Your ZenoraChat session has expired. Please sign in again.',
        401,
      );
    }
    return payload;
  }

  /// Revokes the authenticated PHP session on the Zenora server.
  /// The current session ID is resolved from the server, never inferred from
  /// the PHPSESSID cookie (which is a different identifier).
  /// Revokes every other active Zenora session for the signed-in account.
  Future<void> revokeOtherSessions() async {
    var csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      final csrfResponse = await dio.get('csrf_token.php');
      final csrfPayload = _asStringMap(csrfResponse.data);
      csrf = (csrfPayload['csrf'] ?? '').toString();
      if (csrfPayload['ok'] != true || csrf.isEmpty) {
        throw ZenoraApiException(
          (csrfPayload['error'] ?? 'CSRF_TOKEN_UNAVAILABLE').toString(),
          csrfResponse.statusCode ?? 401,
        );
      }
      await _saveCsrf(csrf);
    }

    final response = await dio.post(
      'active_sessions_revoke_others.php',
      data: FormData.fromMap(<String, dynamic>{}),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'OTHER_SESSIONS_REVOKE_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
  }

  Future<void> revokeCurrentSession() async {
    var csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      final csrfResponse = await dio.get('csrf_token.php');
      final csrfPayload = _asStringMap(csrfResponse.data);
      csrf = (csrfPayload['csrf'] ?? '').toString();
      if (csrfPayload['ok'] != true || csrf.isEmpty) {
        throw ZenoraApiException(
          (csrfPayload['error'] ?? 'CSRF_TOKEN_UNAVAILABLE').toString(),
          csrfResponse.statusCode ?? 401,
        );
      }
      await _saveCsrf(csrf);
    }

    final sessionsResponse = await dio.get('active_sessions_list.php');
    final sessionsPayload = _asStringMap(sessionsResponse.data);
    if (sessionsPayload['ok'] != true) {
      throw ZenoraApiException(
        (sessionsPayload['error'] ?? 'ACTIVE_SESSIONS_LIST_FAILED').toString(),
        sessionsResponse.statusCode ?? 502,
      );
    }

    final sessionId = int.tryParse(
          (sessionsPayload['current_session_id'] ?? '').toString(),
        ) ??
        0;
    if (sessionId <= 0) {
      throw const ZenoraApiException('CURRENT_SESSION_NOT_FOUND', 401);
    }

    final revokeResponse = await dio.post(
      'active_session_revoke.php',
      data: FormData.fromMap({'session_id': sessionId}),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final revokePayload = _asStringMap(revokeResponse.data);
    if (revokePayload['ok'] != true ||
        revokePayload['current_revoked'] != true) {
      throw ZenoraApiException(
        (revokePayload['error'] ?? 'SESSION_REVOKE_FAILED').toString(),
        revokeResponse.statusCode ?? 502,
      );
    }
  }

  Future<void> clearSession() async {
    _cookies = <String, String>{};
    _cookiesLoaded = true;
    // Unit tests and early startup paths may run before Hive is opened.
    if (Hive.isBoxOpen('zenora-session')) {
      await _sessionBox.delete('cookies');
      await _sessionBox.delete('csrf');
    }
  }

  static Map<String, dynamic> _asStringMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map(
        (key, item) => MapEntry(key.toString(), item),
      );
    }
    return <String, dynamic>{};
  }
}

class ZenoraApiException implements Exception {
  const ZenoraApiException(this.message, [this.statusCode]);

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

class _ZenoraCookieInterceptor extends Interceptor {
  _ZenoraCookieInterceptor(this.owner);

  final ZenoraApiClient owner;

  @override
  void onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    await owner._ensureCookiesLoaded();
    final cookie = owner._cookieHeader();
    if (cookie.isNotEmpty) options.headers['Cookie'] = cookie;
    handler.next(options);
  }

  @override
  void onResponse(
    Response response,
    ResponseInterceptorHandler handler,
  ) async {
    await owner._captureCookies(response.headers.map['set-cookie'] ?? const []);
    handler.next(response);
  }

  @override
  void onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final response = err.response;
    if (response != null) {
      await owner._captureCookies(
        response.headers.map['set-cookie'] ?? const [],
      );
    }
    handler.next(err);
  }
}
